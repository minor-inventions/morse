//! Pairs an iPhone with itself and mounts Apple's developer image, with no Mac.
//! Adapted from Mobile Dive (MIT, licenses/mobile-dive.txt). Uses idevice (MIT, licenses/idevice.txt).
mod image;
mod link;
mod pair;

use std::{ffi::CStr, os::raw::c_char, ptr, slice};

/// The tunnel's network stack needs more room than a caller's own thread has. A panic is a failure.
fn with_room<T: Send>(work: impl FnOnce() -> Option<T> + Send) -> Option<T> {
    std::thread::scope(|scope| {
        std::thread::Builder::new()
            .stack_size(STACK)
            .spawn_scoped(scope, work)
            .ok()?
            .join()
            .ok()
            .flatten()
    })
}
const STACK: usize = 8 << 20;

#[repr(C)]
pub struct MorseBytes {
    bytes: *mut u8,
    count: usize,
}

impl MorseBytes {
    /// # Safety
    /// `out` is writable.
    unsafe fn give(data: Vec<u8>, out: *mut MorseBytes) {
        let data = data.into_boxed_slice();
        let count = data.len();
        unsafe { *out = MorseBytes { bytes: Box::into_raw(data) as *mut u8, count } };
    }
}

/// # Safety
/// `value` came from this library and is freed once. Wiped first: it can hold a pairing.
#[no_mangle]
pub unsafe extern "C" fn morse_bytes_free(value: MorseBytes) {
    if value.bytes.is_null() {
        return;
    }
    let mut data = unsafe { Box::from_raw(ptr::slice_from_raw_parts_mut(value.bytes, value.count)) };
    for byte in data.iter_mut() {
        unsafe { ptr::write_volatile(byte, 0) };
    }
}

/// # Safety
/// `text` is null or a C string.
unsafe fn text<'a>(text: *const c_char) -> Option<&'a str> {
    if text.is_null() {
        return None;
    }
    unsafe { CStr::from_ptr(text) }.to_str().ok()
}

/// # Safety
/// `bytes` is null or `count` readable bytes.
unsafe fn data<'a>(bytes: *const u8, count: usize) -> Option<&'a [u8]> {
    (!bytes.is_null() && count > 0).then(|| unsafe { slice::from_raw_parts(bytes, count) })
}
