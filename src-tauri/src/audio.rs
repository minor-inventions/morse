//! Microphone capture. The mic is only open while the hotkey is held.
//!
//! cpal streams can't move between threads on macOS, so one thread owns the
//! stream and takes Start/Stop commands over a channel.

use std::sync::{mpsc, Arc, Mutex};
use std::thread;

use anyhow::{anyhow, Result};
use cpal::traits::{DeviceTrait, HostTrait, StreamTrait};
use cpal::{FromSample, SampleFormat};

/// Whisper wants 16 kHz mono f32.
pub const WHISPER_RATE: u32 = 16_000;

type Buffer = Arc<Mutex<Vec<f32>>>;

enum Cmd {
    Start,
    Stop(mpsc::Sender<Result<Vec<f32>>>),
}

pub struct Recorder {
    tx: mpsc::Sender<Cmd>,
}

impl Recorder {
    pub fn new() -> Self {
        let (tx, rx) = mpsc::channel::<Cmd>();
        thread::spawn(move || {
            let mut active: Option<(cpal::Stream, Buffer, u32)> = None;
            for cmd in rx {
                match cmd {
                    Cmd::Start => {
                        if active.is_none() {
                            match open_stream() {
                                Ok(a) => active = Some(a),
                                Err(e) => eprintln!("morse: mic: {e:#}"),
                            }
                        }
                    }
                    Cmd::Stop(reply) => {
                        let result = match active.take() {
                            Some((stream, buf, rate)) => {
                                drop(stream);
                                let samples = std::mem::take(&mut *buf.lock().unwrap());
                                Ok(resample(&samples, rate, WHISPER_RATE))
                            }
                            None => Err(anyhow!("the microphone didn't start")),
                        };
                        let _ = reply.send(result);
                    }
                }
            }
        });
        Self { tx }
    }

    pub fn start(&self) {
        let _ = self.tx.send(Cmd::Start);
    }

    /// Stops recording and returns 16 kHz mono samples.
    pub fn stop(&self) -> Result<Vec<f32>> {
        let (tx, rx) = mpsc::channel();
        self.tx.send(Cmd::Stop(tx))?;
        rx.recv()?
    }
}

fn open_stream() -> Result<(cpal::Stream, Buffer, u32)> {
    let device = cpal::default_host()
        .default_input_device()
        .ok_or_else(|| anyhow!("no microphone found"))?;
    let supported = device.default_input_config()?;
    let rate = supported.sample_rate();
    let channels = supported.channels() as usize;
    let config = supported.config();
    let buf: Buffer = Arc::new(Mutex::new(Vec::new()));

    let stream = match supported.sample_format() {
        SampleFormat::F32 => build::<f32>(&device, config, buf.clone(), channels)?,
        SampleFormat::I16 => build::<i16>(&device, config, buf.clone(), channels)?,
        SampleFormat::I32 => build::<i32>(&device, config, buf.clone(), channels)?,
        SampleFormat::U16 => build::<u16>(&device, config, buf.clone(), channels)?,
        other => return Err(anyhow!("unsupported sample format {other}")),
    };
    stream.play()?;
    Ok((stream, buf, rate))
}

fn build<T>(
    device: &cpal::Device,
    config: cpal::StreamConfig,
    buf: Buffer,
    channels: usize,
) -> Result<cpal::Stream>
where
    T: cpal::SizedSample,
    f32: FromSample<T>,
{
    let stream = device.build_input_stream(
        config,
        move |data: &[T], _: &_| {
            let mut out = buf.lock().unwrap();
            // Mix every channel down to mono.
            for frame in data.chunks(channels) {
                let sum: f32 = frame.iter().map(|s| s.to_sample::<f32>()).sum();
                out.push(sum / channels as f32);
            }
        },
        |e| eprintln!("morse: mic stream: {e}"),
        None,
    )?;
    Ok(stream)
}

/// Downsamples by averaging each window of input samples, which doubles as a
/// crude low-pass filter. Good enough for speech.
fn resample(input: &[f32], from: u32, to: u32) -> Vec<f32> {
    if from == to || input.is_empty() {
        return input.to_vec();
    }
    let ratio = from as f64 / to as f64;
    let n = (input.len() as f64 / ratio) as usize;
    (0..n)
        .map(|i| {
            let start = (i as f64 * ratio) as usize;
            let end = (((i + 1) as f64 * ratio) as usize).clamp(start + 1, input.len());
            let window = &input[start..end];
            window.iter().sum::<f32>() / window.len() as f32
        })
        .collect()
}
