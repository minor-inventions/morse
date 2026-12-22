//! The computer's side of pairing, for the phone's own Settings to choose.
use crate::{text, with_room, MorseBytes};
use idevice::remote_pairing::{PairableHost, PairableHostInfo, RpPairingFile, RpPairingSocket};
use std::{
    os::{fd::BorrowedFd, raw::c_char},
    ptr,
    time::Duration,
};

pub struct MorseHost(Option<(RpPairingFile, PairableHostInfo)>);

fn host(name: &str) -> Option<(MorseHost, Vec<u8>, Vec<u8>)> {
    let file = RpPairingFile::generate(name);
    let mut info = PairableHostInfo::generate(name, "Mac17,7");
    // iOS 27's Settings approves a host on the same phone without a code.
    info.allows_pinless_pairing = true;
    // iOS removes pairings that share these together, and every tool made with idevice starts with the same ones.
    info.serial_number = "MORSE0000001".into();
    info.mac = *b"\x02MORSE";
    let service = file.identifier().as_bytes().to_vec();
    let mut records = plist::Dictionary::new();
    for (key, value) in info.mdns_txt_records(file.identifier()) {
        records.insert(key, plist::Value::String(value));
    }
    let mut txt = Vec::new();
    plist::to_writer_xml(&mut txt, &plist::Value::Dictionary(records)).ok()?;
    Some((MorseHost(Some((file, info))), service, txt))
}

fn accept(host: &mut MorseHost, fd: i32) -> Option<Vec<u8>> {
    let (mut file, info) = host.0.take()?;
    let socket = unsafe { BorrowedFd::borrow_raw(fd) }.try_clone_to_owned().ok()?;
    let socket = std::net::TcpStream::from(socket);
    socket.set_nonblocking(true).ok()?;
    let runtime = tokio::runtime::Builder::new_current_thread().enable_all().build().ok()?;
    runtime.block_on(async {
        let stream = tokio::net::TcpStream::from_std(socket).ok()?;
        let mut host = PairableHost::new(RpPairingSocket::new_device(stream), info);
        let pairing = host.accept(&mut file, |_| async {});
        tokio::time::timeout(Duration::from_secs(75), pairing).await.ok()?.ok()
    })?;
    // Without the phone's own key a later connection couldn't tell who answered.
    file.peer_public_key.as_ref()?;
    file.peer_identifier.as_deref().filter(|id| !id.is_empty())?;
    Some(file.to_bytes())
}

/// # Safety
/// `name` is a C string. Both outputs are writable.
#[no_mangle]
pub unsafe extern "C" fn morse_host_new(
    name: *const c_char,
    out_service: *mut MorseBytes,
    out_txt: *mut MorseBytes,
) -> *mut MorseHost {
    let Some(name) = (unsafe { text(name) }) else { return ptr::null_mut() };
    let Some((host, service, txt)) = with_room(|| host(name)) else { return ptr::null_mut() };
    unsafe {
        MorseBytes::give(service, out_service);
        MorseBytes::give(txt, out_txt);
    }
    Box::into_raw(Box::new(host))
}

/// # Safety
/// `host` is live and used by one call at a time. `fd` stays open until return.
#[no_mangle]
pub unsafe extern "C" fn morse_host_accept(host: *mut MorseHost, fd: i32, out: *mut MorseBytes) -> i32 {
    let Some(host) = (unsafe { host.as_mut() }).filter(|_| fd >= 0) else { return 0 };
    let Some(pairing) = with_room(|| accept(host, fd)) else { return 0 };
    unsafe { MorseBytes::give(pairing, out) };
    1
}

/// # Safety
/// `host` came from morse_host_new and is freed once.
#[no_mangle]
pub unsafe extern "C" fn morse_host_free(host: *mut MorseHost) {
    if !host.is_null() {
        drop(unsafe { Box::from_raw(host) });
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use idevice::remote_pairing::{RemotePairingClient, RpPairingSocketProvider};
    use plist::Value;
    use std::{
        net::{TcpListener, TcpStream},
        os::fd::AsRawFd,
        thread,
    };

    fn nest(keys: &[&str], value: Value) -> Value {
        keys.iter().rev().fold(value, |value, key| {
            let mut fields = plist::Dictionary::new();
            fields.insert(key.to_string(), value);
            Value::Dictionary(fields)
        })
    }

    /// What Settings does once the user approves, but with the wrong code. idevice's client leaves out a field every
    /// iPhone sends, so it can't finish with the right one.
    fn settings(phone: TcpStream) -> bool {
        phone.set_nonblocking(true).unwrap();
        tokio::runtime::Builder::new_current_thread().enable_all().build().unwrap().block_on(async {
            let mut socket = RpPairingSocket::new(tokio::net::TcpStream::from_std(phone).unwrap());
            let hello = ["request", "_0", "handshake", "_0", "hostOptions", "attemptPairVerify"];
            socket.send_plain(nest(&hello, Value::Boolean(false)), 0).await.unwrap();
            let morse = socket.recv_plain().await.unwrap();
            let options = ["response", "_1", "handshake", "_0", "deviceOptions", "allowsPinlessPairing"];
            let pinless = options.iter().try_fold(&morse, |at, key| at.as_dictionary()?.get(key));
            assert_eq!(pinless, Some(&Value::Boolean(true)));
            let mut file = RpPairingFile::generate("phone");
            let mut client = RemotePairingClient::new(socket, "phone");
            client.pair(&mut file, || async { "123456".to_string() }).await.is_ok()
        })
    }

    #[test]
    fn keeps_nothing_when_pairing_fails() {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let phone = TcpStream::connect(listener.local_addr().unwrap()).unwrap();
        let morse = listener.accept().unwrap().0;
        let phone = thread::spawn(move || settings(phone));
        assert!(with_room(|| accept(&mut host("Morse")?.0, morse.as_raw_fd())).is_none());
        assert!(!phone.join().unwrap());

        drop(TcpStream::connect(listener.local_addr().unwrap()).unwrap());
        let gone = listener.accept().unwrap().0;
        assert!(accept(&mut host("Morse").unwrap().0, gone.as_raw_fd()).is_none());
    }
}
