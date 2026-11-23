//! Puts text into whatever app is in front: copy it, press ⌘V, then put the
//! old clipboard back. Pressing keys for another app needs macOS
//! Accessibility permission.

use std::thread;
use std::time::Duration;

use anyhow::{anyhow, Result};
use core_foundation::base::TCFType;
use core_foundation::boolean::CFBoolean;
use core_foundation::dictionary::{CFDictionary, CFDictionaryRef};
use core_foundation::string::{CFString, CFStringRef};
use core_graphics::event::{CGEvent, CGEventFlags, CGEventTapLocation, CGKeyCode};
use core_graphics::event_source::{CGEventSource, CGEventSourceStateID};

const KEY_V: CGKeyCode = 9;

pub fn paste(text: &str) -> Result<()> {
    let mut clipboard = arboard::Clipboard::new()?;
    let previous = clipboard.get_text().ok();
    clipboard.set_text(text.to_string())?;
    thread::sleep(Duration::from_millis(40));
    press_cmd_v()?;

    // Give the app time to read the clipboard before restoring it.
    thread::spawn(move || {
        thread::sleep(Duration::from_millis(600));
        if let (Some(old), Ok(mut cb)) = (previous, arboard::Clipboard::new()) {
            let _ = cb.set_text(old);
        }
    });
    Ok(())
}

fn press_cmd_v() -> Result<()> {
    for down in [true, false] {
        let source = CGEventSource::new(CGEventSourceStateID::HIDSystemState)
            .map_err(|_| anyhow!("couldn't create a keyboard event source"))?;
        let event = CGEvent::new_keyboard_event(source, KEY_V, down)
            .map_err(|_| anyhow!("couldn't create a keyboard event"))?;
        event.set_flags(CGEventFlags::CGEventFlagCommand);
        event.post(CGEventTapLocation::HID);
    }
    Ok(())
}

#[link(name = "ApplicationServices", kind = "framework")]
unsafe extern "C" {
    fn AXIsProcessTrustedWithOptions(options: CFDictionaryRef) -> bool;
    static kAXTrustedCheckOptionPrompt: CFStringRef;
}

/// Whether Morse may press keys in other apps. With `prompt`, macOS shows
/// its "allow in Accessibility settings" dialog if it may not.
pub fn accessibility_allowed(prompt: bool) -> bool {
    unsafe {
        let key = CFString::wrap_under_get_rule(kAXTrustedCheckOptionPrompt);
        let value = if prompt { CFBoolean::true_value() } else { CFBoolean::false_value() };
        let options = CFDictionary::from_CFType_pairs(&[(key.as_CFType(), value.as_CFType())]);
        AXIsProcessTrustedWithOptions(options.as_concrete_TypeRef())
    }
}
