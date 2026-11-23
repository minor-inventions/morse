//! Speech to text with whisper.cpp, running on this Mac (Metal GPU).

use std::fs::{self, File};
use std::io::{Read, Write};
use std::path::{Path, PathBuf};

use anyhow::{anyhow, Result};
use whisper_rs::{FullParams, SamplingStrategy, WhisperContext, WhisperContextParameters};

use crate::audio::WHISPER_RATE;

pub const MODEL_FILE: &str = "ggml-base.en.bin";
const MODEL_URL: &str =
    "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base.en.bin";

/// Words people say to AI tools that Whisper gets wrong by default. Whisper
/// reads this as "earlier text", which nudges it toward these spellings.
/// Users can replace it with `vocabulary.txt` in the app's data folder.
pub const DEFAULT_VOCABULARY: &str = "Claude Code, Cursor, ChatGPT, Codex, \
TypeScript, JavaScript, React, Next.js, Tailwind, Tauri, Rust, Python, npm, \
git, GitHub, PR, README, API, JSON, CLI, localhost, env, async, refactor.";

/// Downloads the model on first run. Calls `progress(bytes_done, total)`.
pub fn ensure_model(dir: &Path, progress: impl Fn(u64, Option<u64>)) -> Result<PathBuf> {
    let path = dir.join(MODEL_FILE);
    if path.exists() {
        return Ok(path);
    }
    fs::create_dir_all(dir)?;
    let tmp = path.with_extension("part");

    let response = ureq::get(MODEL_URL).call()?;
    let total = response.body().content_length();
    let mut reader = response.into_body().into_reader();
    let mut file = File::create(&tmp)?;
    let mut chunk = vec![0u8; 1 << 16];
    let (mut done, mut reported) = (0u64, 0u64);
    loop {
        let n = reader.read(&mut chunk)?;
        if n == 0 {
            break;
        }
        file.write_all(&chunk[..n])?;
        done += n as u64;
        if done - reported > 2 * 1024 * 1024 {
            progress(done, total);
            reported = done;
        }
    }
    file.sync_all()?;
    if total.is_some_and(|t| t != done) {
        return Err(anyhow!("model download was cut short"));
    }
    fs::rename(&tmp, &path)?;
    Ok(path)
}

/// How loud the clip is (root mean square). A denied microphone gives
/// exact zeros; a quiet room is around 0.001.
pub fn loudness(audio: &[f32]) -> f32 {
    if audio.is_empty() {
        return 0.0;
    }
    (audio.iter().map(|s| s * s).sum::<f32>() / audio.len() as f32).sqrt()
}

/// Below this, there's no speech to transcribe. Whisper turns silence into
/// "You" or "Thank you.", so we never hand it silence.
pub const SILENCE: f32 = 0.002;

pub struct Transcriber {
    ctx: WhisperContext,
}

impl Transcriber {
    pub fn load(model: &Path) -> Result<Self> {
        let path = model.to_str().ok_or_else(|| anyhow!("model path isn't UTF-8"))?;
        let ctx = WhisperContext::new_with_params(path, WhisperContextParameters::default())?;
        Ok(Self { ctx })
    }

    pub fn transcribe(&self, audio: &[f32], vocabulary: &str) -> Result<String> {
        // Under a quarter second is a mis-press, not speech.
        if audio.len() < WHISPER_RATE as usize / 4 {
            return Ok(String::new());
        }
        // Whisper does badly on clips under a second, so pad with silence.
        let min = WHISPER_RATE as usize + WHISPER_RATE as usize / 10;
        let mut padded = audio.to_vec();
        if padded.len() < min {
            padded.resize(min, 0.0);
        }

        let mut params = FullParams::new(SamplingStrategy::Greedy { best_of: 1 });
        params.set_language(Some("en"));
        params.set_print_special(false);
        params.set_print_progress(false);
        params.set_print_realtime(false);
        params.set_print_timestamps(false);
        params.set_no_timestamps(true);
        params.set_suppress_blank(true);
        params.set_initial_prompt(vocabulary);

        let mut state = self.ctx.create_state()?;
        state.full(params, &padded)?;

        let mut text = String::new();
        for segment in state.as_iter() {
            text.push_str(&segment.to_str_lossy()?);
        }
        Ok(clean(&text))
    }
}

/// Drops the markers Whisper emits for silence or noise, like
/// "[BLANK_AUDIO]" or "(wind blowing)", and tidies spacing.
fn clean(raw: &str) -> String {
    let mut out = String::with_capacity(raw.len());
    let mut depth = 0;
    for c in raw.chars() {
        match c {
            '[' | '(' => depth += 1,
            ']' | ')' if depth > 0 => depth -= 1,
            _ if depth == 0 => out.push(c),
            _ => {}
        }
    }
    out.split_whitespace().collect::<Vec<_>>().join(" ")
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Has macOS `say` read a prompt aloud, then transcribes it.
    /// Needs the model downloaded: `cargo test -- --ignored --nocapture`.
    #[test]
    #[ignore]
    fn transcribes_spoken_prompt() {
        let home = std::env::var("HOME").unwrap();
        let model = Path::new(&home)
            .join("Library/Application Support/fyi.savi.morse/models")
            .join(MODEL_FILE);
        let wav = std::env::temp_dir().join("morse-test.wav");
        let said = "Refactor the use effect hook in the React component and open a PR on GitHub.";
        let ok = std::process::Command::new("say")
            .args(["--data-format=LEF32@16000", "-o"])
            .arg(&wav)
            .arg(said)
            .status()
            .unwrap()
            .success();
        assert!(ok);
        let audio: Vec<f32> = hound::WavReader::open(&wav)
            .unwrap()
            .into_samples::<f32>()
            .map(Result::unwrap)
            .collect();

        let t = Transcriber::load(&model).unwrap();
        let started = std::time::Instant::now();
        let text = t.transcribe(&audio, DEFAULT_VOCABULARY).unwrap();
        println!("said:  {said}\nheard: {text}\ntook:  {:?}", started.elapsed());
        let lower = text.to_lowercase();
        assert!(lower.contains("react") && lower.contains("github"), "{text}");
    }

    #[test]
    fn strips_noise_markers() {
        assert_eq!(clean(" [BLANK_AUDIO]"), "");
        assert_eq!(clean(" Fix the bug (keyboard clicking) in  lib.rs"), "Fix the bug in lib.rs");
    }
}
