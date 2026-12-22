//! Finds this phone's pairing service through the local VPN and opens a verified link to it.
use crate::{data, with_room, STACK};
use idevice::{
    remote_pairing::{
        connect_tls_psk_tunnel_native, errors::RemotePairingError, RemotePairingClient, RpPairingFile, RpPairingSocket,
    },
    rsd::RsdHandshake,
    tcp::{adapter::Adapter, handle::AdapterHandle},
    IdeviceError,
};
use std::{
    future::Future,
    net::Ipv4Addr,
    ptr,
    time::{Duration, Instant},
};
use tokio::{
    net::{TcpSocket, TcpStream},
    runtime::Runtime,
    task::JoinSet,
    time::timeout,
};

/// The local VPN sends this address back to the phone.
const PHONE: Ipv4Addr = Ipv4Addr::new(10, 7, 0, 1);
/// This phone's address in the VPN, which it only has while the VPN is on.
const OURS: Ipv4Addr = Ipv4Addr::new(10, 7, 0, 2);
/// iOS gives the service the next free port from here up.
const LOWEST: u16 = 49152;
const NAME: &str = "morse";

pub struct Link {
    pub handle: AdapterHandle,
    pub handshake: RsdHandshake,
}

pub struct MorsePhone {
    // Dropped before the runtime it runs on.
    pub link: Link,
    pub runtime: Runtime,
}

#[derive(Debug, PartialEq)]
struct Stop {
    stage: i32,
    rejected: bool,
}

/// A whole open takes well under a second on a phone, so these only bound a service that goes quiet.
async fn step<T, E: Into<IdeviceError>>(
    stage: i32,
    seconds: u64,
    work: impl Future<Output = Result<T, E>>,
) -> Result<T, Stop> {
    let error = match timeout(Duration::from_secs(seconds), work).await {
        Ok(Ok(value)) => return Ok(value),
        Ok(Err(error)) => Some(error.into()),
        Err(_) => None,
    };
    Err(Stop { stage, rejected: error.is_some_and(|error| rejects(&error)) })
}

/// Whether the saved pairing is no use any more: the phone refused it, or now has another identity.
/// Any other answer before the phone proves itself says nothing about the pairing, so it's kept.
fn rejects(error: &IdeviceError) -> bool {
    use RemotePairingError::{PairVerifyFailed, PeerNotVerified};
    matches!(
        error,
        IdeviceError::InvalidHostID
            | IdeviceError::RemotePairing(
                PairVerifyFailed
                    | PeerNotVerified("pair-verify identifier" | "pair-verify signature")
            )
    )
}

/// Dials from the VPN's address, so nothing goes out over Wi-Fi if the VPN has turned off.
async fn dial(ip: Ipv4Addr, port: u16) -> std::io::Result<TcpStream> {
    let socket = TcpSocket::new_v4()?;
    socket.bind((if ip == PHONE { OURS } else { ip }, 0).into())?;
    socket.connect((ip, port).into()).await
}

async fn open(ip: Ipv4Addr, port: u16, pairing: &[u8]) -> Result<Link, Stop> {
    let mut pairing = RpPairingFile::from_bytes(pairing)
        .ok()
        .filter(|p| p.peer_public_key.is_some())
        .ok_or(Stop { stage: 1, rejected: true })?;
    let control = step(2, 3, dial(ip, port)).await?;
    let mut client = RemotePairingClient::new(RpPairingSocket::new(control), NAME);
    // Another listener on this port takes the connection and says nothing.
    step(3, 4, client.attempt_pair_verify()).await?;
    // Verify only. An unknown pairing must fail here, not begin another one.
    step(4, 6, client.validate_pairing(&mut pairing)).await?;
    let follow = step(5, 5, client.create_tcp_listener()).await?;
    let stream = step(5, 3, dial(ip, follow)).await?;
    let tunnel = step(5, 6, connect_tls_psk_tunnel_native(stream, client.encryption_key())).await?;
    let info = tunnel.info.clone();
    let (Ok(ours), Ok(theirs)) = (info.client_address.parse(), info.server_address.parse()) else {
        return Err(Stop { stage: 5, rejected: false });
    };
    let mut adapter = Adapter::new(Box::new(tunnel.into_inner()), ours, theirs);
    adapter.set_mss((info.mtu as usize).saturating_sub(60));
    let mut handle = adapter.to_async_handle();
    let stream = step(6, 6, handle.connect(info.server_rsd_port)).await?;
    let handshake = step(6, 6, RsdHandshake::new(stream)).await?;
    Ok(Link { handle, handshake })
}

async fn answers(ip: Ipv4Addr, port: u16) -> Option<u16> {
    let stream = timeout(Duration::from_millis(1200), dial(ip, port)).await.ok()?.ok()?;
    let mut client = RemotePairingClient::new(RpPairingSocket::new(stream), NAME);
    timeout(Duration::from_millis(2500), client.attempt_pair_verify()).await.ok()?.ok()?;
    Some(port)
}

/// Greets the phone's own high ports, lowest first, until one answers as the pairing service.
async fn find(ip: Ipv4Addr, mut ports: impl Iterator<Item = u16>, limit: Duration) -> Option<u16> {
    let end = Instant::now() + limit;
    let mut asking = JoinSet::new();
    loop {
        while asking.len() < 32 {
            let Some(port) = ports.next() else { break };
            asking.spawn(answers(ip, port));
        }
        let left = end.saturating_duration_since(Instant::now());
        match timeout(left, asking.join_next()).await.ok()?? {
            Ok(Some(port)) => return Some(port),
            _ => continue,
        }
    }
}

/// # Safety
/// `pairing` is `count` readable bytes. The outputs are writable.
#[no_mangle]
pub unsafe extern "C" fn morse_phone_open(
    port: u16,
    pairing: *const u8,
    count: usize,
    out_stage: *mut i32,
    out_rejected: *mut i32,
) -> *mut MorsePhone {
    let result = unsafe { data(pairing, count) }.and_then(|pairing| {
        let runtime = tokio::runtime::Builder::new_multi_thread()
            .worker_threads(1)
            .thread_stack_size(STACK)
            .enable_all()
            .build()
            .ok()?;
        let link = with_room(|| Some(runtime.block_on(open(PHONE, port, pairing))))?;
        Some(link.map(|link| MorsePhone { link, runtime }))
    });
    let (phone, stop) = match result {
        Some(Ok(phone)) => (Box::into_raw(Box::new(phone)), Stop { stage: 0, rejected: false }),
        Some(Err(stop)) => (ptr::null_mut(), stop),
        None => (ptr::null_mut(), Stop { stage: 1, rejected: false }),
    };
    unsafe {
        *out_stage = stop.stage;
        *out_rejected = stop.rejected as i32;
    }
    phone
}

/// # Safety
/// `phone` came from morse_phone_open and is closed once, with no call under way.
#[no_mangle]
pub unsafe extern "C" fn morse_phone_close(phone: *mut MorsePhone) {
    if !phone.is_null() {
        let MorsePhone { link, runtime } = *unsafe { Box::from_raw(phone) };
        let inside = runtime.enter();
        drop(link);
        drop(inside);
        runtime.shutdown_timeout(Duration::from_secs(1));
    }
}

#[no_mangle]
pub extern "C" fn morse_phone_find(limit_ms: u32) -> u16 {
    with_room(|| {
        let runtime = tokio::runtime::Builder::new_current_thread().enable_all().build().ok()?;
        runtime.block_on(find(PHONE, LOWEST..=u16::MAX, Duration::from_millis(limit_ms.into())))
    })
    .unwrap_or(0)
}

#[cfg(test)]
mod tests {
    use super::*;
    use tokio::{
        io::{AsyncReadExt, AsyncWriteExt},
        net::TcpListener,
    };

    const HERE: Ipv4Addr = Ipv4Addr::LOCALHOST;

    fn run<T>(work: impl Future<Output = T>) -> T {
        tokio::runtime::Builder::new_current_thread().enable_all().build().unwrap().block_on(work)
    }

    /// Takes connections. Greets like the pairing service, or stays silent.
    async fn stand_in(greets: bool) -> u16 {
        let listener = TcpListener::bind((HERE, 0)).await.unwrap();
        let port = listener.local_addr().unwrap().port();
        tokio::spawn(async move {
            let mut held = Vec::new();
            while let Ok((mut stream, _)) = listener.accept().await {
                if !greets {
                    held.push(stream);
                    continue;
                }
                tokio::spawn(async move {
                    let mut buffer = [0u8; 2048];
                    let n = stream.read(&mut buffer).await.unwrap();
                    let said = String::from_utf8_lossy(&buffer[11..n]).to_string();
                    assert!(said.contains("attemptPairVerify") && !said.contains("identifier"));
                    let body = br#"{"message":{"plain":{"_0":{"response":{"_1":{"handshake":{"_0":{}}}}}}},"originatedBy":"device","sequenceNumber":0}"#;
                    let mut frame = b"RPPairing".to_vec();
                    frame.extend_from_slice(&(body.len() as u16).to_be_bytes());
                    frame.extend_from_slice(body);
                    stream.write_all(&frame).await.unwrap();
                    let _ = stream.read(&mut buffer).await;
                });
            }
        });
        port
    }

    fn pairing() -> Vec<u8> {
        let mut fields: plist::Dictionary = plist::from_bytes(&RpPairingFile::generate("test").to_bytes()).unwrap();
        let key = fields.get("public_key").unwrap().clone();
        fields.insert("peer_public_key".into(), key);
        let mut out = Vec::new();
        plist::to_writer_xml(&mut out, &fields).unwrap();
        out
    }

    #[test]
    fn finds_the_service_among_silent_and_closed_ports() {
        run(async {
            let silent = stand_in(false).await;
            let service = stand_in(true).await;
            let closed = TcpListener::bind((HERE, 0)).await.unwrap().local_addr().unwrap().port();
            let limit = Duration::from_secs(5);
            assert_eq!(find(HERE, [silent, closed, service].into_iter(), limit).await, Some(service));
            assert_eq!(find(HERE, [closed].into_iter(), limit).await, None);
            assert_eq!(find(HERE, [silent].into_iter(), Duration::from_millis(100)).await, None);
        });
    }

    #[test]
    fn says_where_opening_stopped() {
        run(async {
            let closed = TcpListener::bind((HERE, 0)).await.unwrap().local_addr().unwrap().port();
            let stage = |result: Result<Link, Stop>| result.err().map(|stop| stop.stage);
            assert_eq!(stage(open(HERE, closed, b"not a pairing").await), Some(1));
            assert_eq!(stage(open(HERE, closed, &pairing()).await), Some(2));
            assert_eq!(stage(open(HERE, stand_in(false).await, &pairing()).await), Some(3));
            assert_eq!(stage(open(HERE, stand_in(true).await, &pairing()).await), Some(4));
        });
    }

    #[test]
    fn sends_nothing_without_the_vpn() {
        let error = run(dial(PHONE, LOWEST)).unwrap_err();
        assert_eq!(error.kind(), std::io::ErrorKind::AddrNotAvailable);
    }

    #[test]
    fn keeps_a_pairing_the_phone_did_not_refuse() {
        use RemotePairingError::{PairVerifyFailed, PeerNotVerified};
        for (error, gone) in [
            (PairVerifyFailed, true),
            (PeerNotVerified("pair-verify identifier"), true),
            (PeerNotVerified("pair-verify signature"), true),
            (PeerNotVerified("pair-verify identity"), false),
            (PeerNotVerified("pair-verify answer"), false),
            (PeerNotVerified("refused before proving itself"), false),
        ] {
            assert_eq!(rejects(&error.into()), gone);
        }
    }
}
