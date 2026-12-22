//! Apple's developer image: whether it's there, Apple's signature for this phone, and mounting it.
use crate::{
    data,
    link::{Link, MorsePhone},
    text, with_room, MorseBytes,
};
use idevice::{
    cryptexd::{Cryptex1Assets, CryptexInstallRequest, CryptexdClient, CLIENT_VERSION},
    mobile_image_mounter::ImageMounter,
    provider::RsdProvider,
    tss::{select_cryptex_build_identity, TSSRequest},
    xpc::{Dictionary as XpcDict, XPCObject as Xpc},
    ReadWrite, RemoteXpcClient, RsdService,
};
use plist::{Dictionary, Value};
use sha2::{Digest, Sha384};
use std::{fs, os::raw::c_char, path::Path, time::Duration};
use tokio::time::timeout;

// What the image's services are called once it's running.
const SERVICES: [&str; 3] = [
    "com.apple.coredevice.hid.universalhidservice",
    "com.apple.coredevice.appservice",
    "com.apple.accessibility.axAuditDaemon.remoteAXService",
];
const IMAGE: &str = "com.apple.MobileAsset.DDI";
const COMPONENTS: [(&str, &str); 4] = [
    ("Cryptex1,GenericDmg", "Image.dmg"),
    ("Cryptex1,GenericTrustCache", "Image.dmg.trustcache"),
    ("Cryptex1,CryptexInfoPlist", "Image.dmg.cryptex_info"),
    ("Cryptex1,GenericVolume", "Image.dmg.root_hash"),
];
const READ: Duration = Duration::from_secs(3);

#[derive(Copy, Clone, Debug, PartialEq)]
#[repr(i32)]
enum Status {
    Ready = 1,
    Absent = 2,
    Installed = 3,
    DeveloperModeOff = 4,
}

/// Whether the list has the image. None when the reply isn't clear: only a clear no allows an install.
fn listed(reply: &Value) -> Option<bool> {
    let mut found = false;
    for item in reply.as_dictionary()?.get("remote-cryptex-array")?.as_array()? {
        let id = item.as_dictionary()?.get("remote-cryptex-identifier")?.as_string()?;
        if id.is_empty() || id.trim() != id {
            return None;
        }
        found |= id == IMAGE;
    }
    Some(found)
}

/// The same for images Xcode mounted the older way.
fn mounted(devices: &[Value]) -> Option<bool> {
    let mut found = false;
    for item in devices {
        let device = item.as_dictionary()?;
        let kind = device.get("DiskImageType")?.as_string()?;
        if kind.is_empty() || kind.trim() != kind {
            return None;
        }
        found |= matches!(kind, "Personalized" | "Developer");
        if let Some(path) = device.get("MountPath") {
            found |= matches!(path.as_string()?.trim_end_matches('/'), "/System/Developer" | "/Developer");
        }
    }
    Some(found)
}

type Client = CryptexdClient<Box<dyn ReadWrite>>;

async fn client(link: &mut Link) -> Option<Client> {
    Client::connect_rsd(&mut link.handle, &mut link.handshake).await.ok()
}

async fn has_image(link: &mut Link) -> Option<bool> {
    listed(&client(link).await?.invoke("copy-installed", XpcDict::new()).await.ok()??)
}

async fn status(link: &mut Link) -> Option<Status> {
    if SERVICES.iter().all(|name| link.handshake.services.contains_key(*name)) {
        return Some(Status::Ready);
    }
    if timeout(READ, has_image(link)).await.ok()?? {
        return Some(Status::Installed);
    }
    let mut mounter =
        timeout(READ, ImageMounter::connect_rsd(&mut link.handle, &mut link.handshake)).await.ok()?.ok()?;
    if mounted(&timeout(READ, mounter.copy_devices()).await.ok()?.ok()?)? {
        return Some(Status::Installed);
    }
    match timeout(READ, mounter.query_developer_mode_status()).await.ok()?.ok()? {
        true => Some(Status::Absent),
        false => Some(Status::DeveloperModeOff),
    }
}

/// The files the app downloaded, checked against the digests Apple's manifest gives for them.
/// The app checks the manifest itself.
fn assets(directory: &Path) -> Option<Cryptex1Assets> {
    let manifest: Dictionary = plist::from_bytes(&fs::read(directory.join("BuildManifest.plist")).ok()?).ok()?;
    let identity = select_cryptex_build_identity(&manifest).ok()?.clone();
    let entries = identity.get("Manifest")?.as_dictionary()?;
    let mut files = Vec::with_capacity(COMPONENTS.len());
    for (key, name) in COMPONENTS {
        let file = fs::read(directory.join(name)).ok()?;
        if &Sha384::digest(&file)[..] != entries.get(key)?.as_dictionary()?.get("Digest")?.as_data()? {
            return None;
        }
        files.push(file);
    }
    let [image, trust, info, hash]: [Vec<u8>; 4] = files.try_into().ok()?;
    let assets = Cryptex1Assets::from_parts(image, trust, info, hash, identity);
    assets.cryptex1_properties().ok()?;
    Some(assets)
}

/// idevice would send this over plain HTTP. The app sends it to Apple over HTTPS instead, with only
/// the fields the image needs.
fn request(identity: &Dictionary, chip: &Dictionary, nonce: &[u8]) -> Option<Vec<u8>> {
    if nonce.is_empty() {
        return None;
    }
    let mut request = TSSRequest::new();
    request.add_cryptex1_tags(identity, chip, nonce).ok()?;
    let mut out = Dictionary::new();
    for key in [
        "@HostPlatformInfo",
        "@VersionInfo",
        "@UUID",
        "@Cryptex1,Ticket",
        "Cryptex1,ChipID",
        "Cryptex1,ProductClass",
        "Cryptex1,Type",
        "Cryptex1,SubType",
        "Cryptex1,UseProductClass",
        "Cryptex1,NonceDomain",
        "Cryptex1,Version",
        "Cryptex1,PreauthorizationVersion",
        "Cryptex1,Nonce",
        "Cryptex1,ProductionMode",
        "Cryptex1,UDID",
        "Cryptex1,UniqueTagList",
    ] {
        out.insert(key.to_string(), request.remove(key)?);
    }
    for (key, value) in identity.get("Manifest")?.as_dictionary()? {
        let personal = value.as_dictionary()?.get("Info").and_then(|info| info.as_dictionary()?.get("Personalize"));
        if key.starts_with("Cryptex1,") && personal.and_then(Value::as_boolean) == Some(true) {
            out.insert(key.clone(), request.remove(key)?);
        }
    }
    let mut body = Vec::new();
    Value::Dictionary(out).to_writer_xml(&mut body).ok()?;
    Some(body)
}

async fn prepare(link: &mut Link, directory: &Path) -> Option<Vec<u8>> {
    let assets = assets(directory)?;
    let chip = client(link).await?.read_personalization_identifiers().await.ok()?;
    let nonce = client(link).await?.cryptex_nonce(assets.nonce_domain().ok()?).await.ok()?;
    request(&assets.build_identity, &chip, &nonce)
}

fn transfers(r: &CryptexInstallRequest) -> [(&'static str, &[u8]); 5] {
    [
        ("image", &r.image),
        ("trustcache", &r.trustcache),
        ("im4m", &r.im4m),
        ("info", &r.info),
        ("volumehash", &r.volumehash),
    ]
}

/// idevice 0.1.68's own install() sends nonce_persistence for both persistence fields.
fn header(r: &CryptexInstallRequest) -> XpcDict {
    let mut args = XpcDict::new();
    args.insert("auth".into(), Xpc::UInt64(r.auth));
    args.insert("client-version".into(), Xpc::UInt64(CLIENT_VERSION));
    args.insert("cryptex1-properties".into(), Xpc::Dictionary(r.cryptex1_properties.clone()));
    args.insert("image-type-index".into(), Xpc::Int64(r.image_type_index));
    args.insert("nonce-persistence".into(), Xpc::UInt64(r.nonce_persistence));
    args.insert("persistence".into(), Xpc::UInt64(r.persistence));
    for (i, (name, bytes)) in transfers(r).into_iter().enumerate() {
        let mut size = XpcDict::new();
        size.insert("s".into(), Xpc::UInt64(bytes.len() as u64));
        args.insert(name.into(), Xpc::FileTransfer { msg_id: i as u64 + 1, data: Box::new(Xpc::Dictionary(size)) });
    }
    let mut request = XpcDict::new();
    request.insert("routine".into(), Xpc::String("install".into()));
    request.insert("argv".into(), Xpc::Dictionary(args));
    request
}

fn succeeded(reply: &Value) -> bool {
    reply.as_dictionary().is_some_and(|reply| {
        !reply.contains_key("cferr") && reply.get("error").and_then(Value::as_signed_integer) == Some(0)
    })
}

async fn install(link: &mut Link, directory: &Path, ticket: &[u8]) -> Option<i32> {
    let a = assets(directory)?;
    let properties = a.cryptex1_properties().ok()?;
    let request =
        CryptexInstallRequest::new(a.image, a.trustcache, ticket.to_vec(), a.info, a.volumehash, properties);
    // Apple's signature took a moment, so look again before writing anything.
    match status(link).await? {
        Status::Absent => {}
        Status::Ready | Status::Installed => return Some(2),
        Status::DeveloperModeOff => return None,
    }
    let port = link.handshake.services.get(Client::rsd_service_name().as_ref())?.port;
    let mut rpc = RemoteXpcClient::new(link.handle.connect_to_service_port(port).await.ok()?).await.ok()?;
    rpc.do_handshake().await.ok()?;
    rpc.send_object(header(&request), true).await.ok()?;
    for (i, (_, file)) in transfers(&request).into_iter().enumerate() {
        rpc.send_file_transfer(i as u64 + 1, file).await.ok()?;
    }
    if !succeeded(&rpc.recv().await.ok()?) {
        return None;
    }
    drop(rpc);
    has_image(link).await?.then_some(1)
}

fn perform<T: Send>(
    phone: &mut MorsePhone,
    seconds: u64,
    work: impl AsyncFnOnce(&mut Link) -> Option<T> + Send,
) -> Option<T> {
    let MorsePhone { link, runtime } = phone;
    with_room(|| runtime.block_on(async { timeout(Duration::from_secs(seconds), work(link)).await.ok()? }))
}

/// # Safety
/// `phone` is null or live, with no other call under way.
#[no_mangle]
pub unsafe extern "C" fn morse_image_status(phone: *mut MorsePhone) -> i32 {
    let Some(phone) = (unsafe { phone.as_mut() }) else { return 0 };
    perform(phone, 12, status).map_or(0, |status| status as i32)
}

/// # Safety
/// As morse_image_status. `directory` is a C string and `out` is writable.
#[no_mangle]
pub unsafe extern "C" fn morse_image_request(
    phone: *mut MorsePhone,
    directory: *const c_char,
    out: *mut MorseBytes,
) -> i32 {
    let (Some(phone), Some(directory)) = (unsafe { phone.as_mut() }, unsafe { text(directory) }) else { return 0 };
    let Some(body) = perform(phone, 20, async |link: &mut Link| prepare(link, Path::new(directory)).await) else {
        return 0;
    };
    unsafe { MorseBytes::give(body, out) };
    1
}

/// # Safety
/// As morse_image_status. `directory` is a C string and `ticket` is `count` readable bytes.
#[no_mangle]
pub unsafe extern "C" fn morse_image_install(
    phone: *mut MorsePhone,
    directory: *const c_char,
    ticket: *const u8,
    count: usize,
) -> i32 {
    let (Some(phone), Some(directory), Some(ticket)) =
        (unsafe { phone.as_mut() }, unsafe { text(directory) }, unsafe { data(ticket, count) })
    else {
        return 0;
    };
    perform(phone, 90, async |link: &mut Link| install(link, Path::new(directory), ticket).await).unwrap_or(0)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn dict(entries: &[(&str, Value)]) -> Dictionary {
        entries.iter().map(|(key, value)| (key.to_string(), value.clone())).collect()
    }
    fn row(key: &str, value: Value) -> Value {
        Value::Dictionary(dict(&[(key, value)]))
    }

    #[test]
    fn only_a_clear_reply_means_no_image() {
        let list = |rows| row("remote-cryptex-array", Value::Array(rows));
        let image = |name: &str| row("remote-cryptex-identifier", name.into());
        assert_eq!(listed(&list(vec![])), Some(false));
        assert_eq!(listed(&list(vec![image("other")])), Some(false));
        assert_eq!(listed(&list(vec![image("other"), image(IMAGE)])), Some(true));
        for unclear in [
            Value::Array(vec![]),
            Value::Dictionary(Dictionary::new()),
            row("remote-cryptex-array", false.into()),
            list(vec![image(" ")]),
            list(vec![image(IMAGE), Value::Boolean(false)]),
            list(vec![row("missing", 42u64.into())]),
        ] {
            assert_eq!(listed(&unclear), None);
        }
    }

    #[test]
    fn sees_what_xcode_mounted() {
        assert_eq!(mounted(&[]), Some(false));
        assert_eq!(mounted(&[row("DiskImageType", "Personalized".into())]), Some(true));
        let path = dict(&[("DiskImageType", "other".into()), ("MountPath", "/System/Developer/".into())]);
        assert_eq!(mounted(&[Value::Dictionary(path)]), Some(true));
        assert_eq!(mounted(&[row("Unknown", "x".into())]), None);
    }

    #[test]
    fn asks_apple_for_the_image_and_nothing_else() {
        let parts = COMPONENTS.map(|(key, _)| {
            let personal = Value::Boolean(key != "Cryptex1,GenericDmg");
            let digest = Value::Data(vec![0x34; 48]);
            (key, Value::Dictionary(dict(&[("Digest", digest), ("Info", row("Personalize", personal))])))
        });
        let identity = dict(&[
            ("Cryptex1,ChipID", "0xABCD".into()),
            ("Cryptex1,ProductClass", "0xFF".into()),
            ("Cryptex1,Type", 2u64.into()),
            ("Cryptex1,SubType", 3u64.into()),
            ("Cryptex1,UseProductClass", true.into()),
            ("Cryptex1,NonceDomain", 4u64.into()),
            ("Cryptex1,Version", "1.0".into()),
            ("Cryptex1,PreauthorizationVersion", "1.0".into()),
            ("Manifest", Value::Dictionary(dict(&parts))),
        ]);
        let chip = dict(&[
            ("img4_chip_cpro", true.into()),
            ("img4_chip_ecid", 2u64.into()),
            ("img4_chip_chip", 3u64.into()),
            ("not-needed", "unrelated".into()),
        ]);
        let body = request(&identity, &chip, &[0x91; 32]).unwrap();
        let sent: Dictionary = plist::from_bytes(&body).unwrap();
        assert_eq!(sent.len(), 19);
        assert_eq!(sent["Cryptex1,Nonce"].as_data().unwrap(), &[0x91; 32]);
        assert!(sent.contains_key("Cryptex1,GenericVolume") && !sent.contains_key("Cryptex1,GenericDmg"));
        assert!(!String::from_utf8(body).unwrap().contains("unrelated"));
        assert!(request(&identity, &chip, &[]).is_none());
        assert!(request(&identity, &Dictionary::new(), &[1; 32]).is_none());
    }

    #[test]
    fn installs_with_apples_two_persistence_values() {
        let part = |n: u8| vec![n; n as usize];
        let request = CryptexInstallRequest::new(part(1), part(2), part(3), part(4), part(5), XpcDict::new());
        let Xpc::Dictionary(args) = &header(&request)["argv"] else { panic!("no arguments") };
        assert_eq!(args["persistence"], Xpc::UInt64(2));
        assert_eq!(args["nonce-persistence"], Xpc::UInt64(1));
        assert!(succeeded(&row("error", 0u64.into())));
        assert!(!succeeded(&row("error", 1u64.into())));
        assert!(!succeeded(&Value::Dictionary(dict(&[("error", 0u64.into()), ("cferr", true.into())]))));
    }

    /// Run with MORSE_IMAGE set to the downloaded files, to check them against Apple's digests.
    #[test]
    #[ignore]
    fn accepts_the_pinned_download() {
        let directory = std::env::var("MORSE_IMAGE").unwrap();
        assert!(assets(Path::new(&directory)).unwrap().nonce_domain().is_ok());
    }
}
