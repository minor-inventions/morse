//! Morse: hold ⌥Space, talk, let go, and the text lands in the app you're in.
//! Everything runs on this Mac.

mod audio;
mod paste;
mod transcribe;

use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::Instant;

use tauri::menu::{Menu, MenuItem};
use tauri::tray::TrayIconBuilder;
use tauri::{AppHandle, Emitter, Manager, WindowEvent};
use tauri_plugin_global_shortcut::ShortcutState;

const HOTKEY: &str = "alt+space";
const TRAY_ID: &str = "morse";

// Menu bar marks: idle, listening, transcribing.
const MARK_IDLE: &str = "·–";
const MARK_LISTENING: &str = "●";
const MARK_WORKING: &str = "…";

struct Morse {
    recorder: audio::Recorder,
    transcriber: Mutex<Option<Arc<transcribe::Transcriber>>>,
    recording: AtomicBool,
    busy: AtomicBool,
    status: Mutex<String>,
}

fn set_status(app: &AppHandle, status: impl Into<String>) {
    let status = status.into();
    *app.state::<Morse>().status.lock().unwrap() = status.clone();
    let _ = app.emit("status", status);
}

fn set_mark(app: &AppHandle, mark: &str) {
    if let Some(tray) = app.tray_by_id(TRAY_ID) {
        let _ = tray.set_title(Some(mark));
    }
}

#[tauri::command]
fn get_status(state: tauri::State<'_, Morse>) -> String {
    state.status.lock().unwrap().clone()
}

fn data_dir(app: &AppHandle) -> PathBuf {
    app.path()
        .app_data_dir()
        .expect("macOS always has an app data folder")
}

fn vocabulary(app: &AppHandle) -> String {
    std::fs::read_to_string(data_dir(app).join("vocabulary.txt"))
        .unwrap_or_else(|_| transcribe::DEFAULT_VOCABULARY.to_string())
}

fn on_press(app: &AppHandle) {
    let state = app.state::<Morse>();
    if state.transcriber.lock().unwrap().is_none() {
        set_status(app, "Still getting ready. Try again in a moment.");
        return;
    }
    if state.busy.load(Ordering::SeqCst) || state.recording.swap(true, Ordering::SeqCst) {
        return;
    }
    state.recorder.start();
    set_mark(app, MARK_LISTENING);
}

fn on_release(app: &AppHandle) {
    let state = app.state::<Morse>();
    if !state.recording.swap(false, Ordering::SeqCst) {
        return;
    }
    state.busy.store(true, Ordering::SeqCst);
    set_mark(app, MARK_WORKING);

    let app = app.clone();
    thread::spawn(move || {
        let result = transcribe_and_paste(&app);
        app.state::<Morse>().busy.store(false, Ordering::SeqCst);
        set_mark(&app, MARK_IDLE);
        match result {
            Ok(Some(report)) => set_status(&app, report),
            Ok(None) => {}
            Err(e) => {
                show_window(&app);
                set_status(&app, format!("Something went wrong: {e:#}"));
            }
        }
    });
}

fn show_window(app: &AppHandle) {
    if let Some(w) = app.get_webview_window("main") {
        let _ = w.show();
        let _ = w.set_focus();
    }
}

fn transcribe_and_paste(app: &AppHandle) -> anyhow::Result<Option<String>> {
    let state = app.state::<Morse>();
    let audio = state.recorder.stop()?;
    let transcriber = state.transcriber.lock().unwrap().clone();
    let Some(transcriber) = transcriber else { return Ok(None) };

    let level = transcribe::loudness(&audio);
    if level == 0.0 {
        show_window(app);
        return Ok(Some(
            "Morse got no sound from the microphone. Allow it in System Settings → Privacy & Security → Microphone, then quit and reopen Morse.".into(),
        ));
    }
    if level < transcribe::SILENCE {
        return Ok(Some("Didn't hear anything. Hold ⌥Space the whole time you talk.".into()));
    }

    let started = Instant::now();
    let text = transcriber.transcribe(&audio, &vocabulary(app))?;
    if text.is_empty() {
        return Ok(None);
    }
    let took = started.elapsed().as_millis();

    if !paste::accessibility_allowed(false) {
        // Can't press ⌘V for them, but the text is still useful.
        arboard::Clipboard::new()?.set_text(text.clone())?;
        return Ok(Some(format!(
            "Copied, not pasted. Allow Morse in Accessibility settings to paste for you.\n\n{text}"
        )));
    }
    paste::paste(&text)?;
    let seconds = audio.len() as f32 / audio::WHISPER_RATE as f32;
    Ok(Some(format!("{text}\n\n{seconds:.1}s of speech, {took} ms to transcribe")))
}

fn load_model(app: AppHandle) {
    thread::spawn(move || {
        let dir = data_dir(&app).join("models");
        let progress = |done: u64, total: Option<u64>| {
            let mb = done / 1_000_000;
            let text = match total {
                Some(t) => format!("Downloading the speech model: {mb} of {} MB", t / 1_000_000),
                None => format!("Downloading the speech model: {mb} MB"),
            };
            set_status(&app, text);
        };
        let loaded = transcribe::ensure_model(&dir, progress).and_then(|path| {
            set_status(&app, "Loading the speech model…");
            transcribe::Transcriber::load(&path)
        });
        match loaded {
            Ok(t) => {
                *app.state::<Morse>().transcriber.lock().unwrap() = Some(Arc::new(t));
                set_mark(&app, MARK_IDLE);
                set_status(&app, "Ready. Hold ⌥Space, talk, let go.");
            }
            Err(e) => set_status(&app, format!("Couldn't load the speech model: {e:#}")),
        }
    });
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    // Keep whisper.cpp's debug output out of the terminal.
    whisper_rs::install_logging_hooks();

    let shortcuts = tauri_plugin_global_shortcut::Builder::new()
        .with_shortcuts([HOTKEY])
        .expect("hotkey is valid")
        .with_handler(|app, _shortcut, event| match event.state {
            ShortcutState::Pressed => on_press(app),
            ShortcutState::Released => on_release(app),
        })
        .build();

    tauri::Builder::default()
        .plugin(shortcuts)
        .manage(Morse {
            recorder: audio::Recorder::new(),
            transcriber: Mutex::new(None),
            recording: AtomicBool::new(false),
            busy: AtomicBool::new(false),
            status: Mutex::new("Starting…".into()),
        })
        .invoke_handler(tauri::generate_handler![get_status])
        .setup(|app| {
            // Menu bar app: no Dock icon.
            #[cfg(target_os = "macos")]
            app.set_activation_policy(tauri::ActivationPolicy::Accessory);

            let open = MenuItem::with_id(app, "open", "Open Morse", true, None::<&str>)?;
            let quit = MenuItem::with_id(app, "quit", "Quit Morse", true, None::<&str>)?;
            let menu = Menu::with_items(app, &[&open, &quit])?;
            TrayIconBuilder::with_id(TRAY_ID)
                .title(MARK_WORKING)
                .tooltip("Morse")
                .menu(&menu)
                .on_menu_event(|app, event| match event.id.as_ref() {
                    "open" => show_window(app),
                    "quit" => app.exit(0),
                    _ => {}
                })
                .build(app)?;

            // Ask once for Accessibility so we can paste into other apps.
            paste::accessibility_allowed(true);
            load_model(app.handle().clone());
            Ok(())
        })
        .on_window_event(|window, event| {
            // Closing the window hides it; Morse keeps running in the menu bar.
            if let WindowEvent::CloseRequested { api, .. } = event {
                api.prevent_close();
                let _ = window.hide();
            }
        })
        .build(tauri::generate_context!())
        .expect("error while starting Morse")
        .run(|app, event| {
            // Free the model before the process exits; whisper.cpp's Metal
            // code aborts if it's still loaded at exit.
            if let tauri::RunEvent::Exit = event {
                app.state::<Morse>().transcriber.lock().unwrap().take();
            }
        });
}
