import Accelerate
import Foundation

/// Whisper's log-mel spectrogram, as Hugging Face's `WhisperFeatureExtractor` makes it, for
/// a fixed window: what Smart Turn reads (`SmartTurn`). 16 kHz mono in; 80 mel bands × one
/// frame per 10 ms out, band-major (`[band][frame]`).
///
/// The steps, in its order: keep the last `seconds` (zeros in front when shorter); scale
/// the waveform to zero mean and unit variance (`do_normalize`); a centred STFT (reflect
/// padding, periodic Hann window of 400, hop 160); power; Slaney mel filters (0–8 kHz);
/// log10 with a floor of 1e-10; drop the last frame; clamp to 8 below the peak; (x + 4) / 4.
public struct WhisperFeatures: Sendable {
    public static let sampleRate = 16_000
    public static let bands = 80
    static let fftSize = 400
    static let hop = 160
    static let bins = fftSize / 2 + 1

    /// Samples in the window.
    public let length: Int
    /// Frames out: one per hop.
    public var frames: Int { length / Self.hop }

    private let window: [Float]
    /// DFT as two matrices, `fftSize` × `bins`: cosines and sines, the window folded in.
    private let cosines: [Float]
    private let sines: [Float]
    /// `bins` × `bands`.
    private let filters: [Float]

    public init(seconds: Int = 8) {
        length = seconds * Self.sampleRate
        let n = Self.fftSize
        window = (0..<n).map { 0.5 - 0.5 * Float(cos(2 * Double.pi * Double($0) / Double(n))) }
        var cosines = [Float](repeating: 0, count: n * Self.bins)
        var sines = [Float](repeating: 0, count: n * Self.bins)
        for t in 0..<n {
            for k in 0..<Self.bins {
                let angle = 2 * Double.pi * Double(k * t % n) / Double(n)
                cosines[t * Self.bins + k] = Float(cos(angle)) * window[t]
                sines[t * Self.bins + k] = Float(sin(angle)) * window[t]
            }
        }
        self.cosines = cosines
        self.sines = sines
        filters = Self.melFilters()
    }

    /// The features for `samples`, `bands × frames` floats, band-major.
    public func callAsFunction(_ samples: [Float]) -> [Float] {
        // The last `length` samples, zeros in front when there are fewer.
        var wave = [Float](repeating: 0, count: length)
        let kept = samples.suffix(length)
        wave.replaceSubrange((length - kept.count)..<length, with: kept)
        // Zero mean, unit variance, over the whole window, padding included.
        var mean: Float = 0
        var deviation: Float = 0
        vDSP_normalize(wave, 1, nil, 1, &mean, &deviation, vDSP_Length(length))
        let variance = deviation * deviation
        let scale = 1 / (variance + 1e-7).squareRoot()
        wave = wave.map { ($0 - mean) * scale }

        // Centred frames: reflect-pad half a window each side.
        let half = Self.fftSize / 2
        var padded = [Float](repeating: 0, count: length + 2 * half)
        for i in 0..<half {
            padded[half - 1 - i] = wave[i + 1]
            padded[half + length + i] = wave[length - 2 - i]
        }
        padded.replaceSubrange(half..<(half + length), with: wave)
        let count = 1 + length / Self.hop  // frames before the last is dropped
        var framed = [Float](repeating: 0, count: count * Self.fftSize)
        padded.withUnsafeBufferPointer { source in
            framed.withUnsafeMutableBufferPointer { target in
                for f in 0..<count {
                    (target.baseAddress! + f * Self.fftSize).update(
                        from: source.baseAddress! + f * Self.hop, count: Self.fftSize)
                }
            }
        }
        // Power spectrum: (frames × n) · (n × bins), real and imaginary.
        var real = [Float](repeating: 0, count: count * Self.bins)
        var imaginary = real
        Self.multiply(framed, cosines, into: &real, rows: count, inner: Self.fftSize, columns: Self.bins)
        Self.multiply(framed, sines, into: &imaginary, rows: count, inner: Self.fftSize, columns: Self.bins)
        var power = [Float](repeating: 0, count: count * Self.bins)
        vDSP.multiply(real, real, result: &real)
        vDSP.multiply(imaginary, imaginary, result: &imaginary)
        vDSP.add(real, imaginary, result: &power)
        // Mel: (frames × bins) · (bins × bands).
        var mel = [Float](repeating: 0, count: count * Self.bands)
        Self.multiply(power, filters, into: &mel, rows: count, inner: Self.bins, columns: Self.bands)

        // log10, the last frame dropped, band-major.
        let kept2 = count - 1
        var out = [Float](repeating: 0, count: Self.bands * kept2)
        var peak = -Float.infinity
        for f in 0..<kept2 {
            for b in 0..<Self.bands {
                let value = log10(max(mel[f * Self.bands + b], 1e-10))
                out[b * kept2 + f] = value
                peak = max(peak, value)
            }
        }
        let floor = peak - 8
        return out.map { (max($0, floor) + 4) / 4 }
    }

    /// `c = a · b`, row-major: a is rows × inner, b is inner × columns.
    private static func multiply(
        _ a: [Float], _ b: [Float], into c: inout [Float], rows: Int, inner: Int, columns: Int
    ) {
        a.withUnsafeBufferPointer { a in
            b.withUnsafeBufferPointer { b in
                c.withUnsafeMutableBufferPointer { c in
                    vDSP_mmul(
                        a.baseAddress!, 1, b.baseAddress!, 1, c.baseAddress!, 1, vDSP_Length(rows),
                        vDSP_Length(columns), vDSP_Length(inner))
                }
            }
        }
    }

    /// Slaney-scale triangles from 0 to 8 kHz with Slaney area norm, `bins × bands`
    /// (`transformers.audio_utils.mel_filter_bank(..., norm="slaney", mel_scale="slaney")`).
    static func melFilters() -> [Float] {
        func mel(_ hz: Double) -> Double {
            hz < 1000 ? 3 * hz / 200 : 15 + log(hz / 1000) * 27 / log(6.4)
        }
        func hz(_ mel: Double) -> Double {
            mel < 15 ? 200 * mel / 3 : 1000 * exp(log(6.4) / 27 * (mel - 15))
        }
        let low = mel(0)
        let high = mel(Double(sampleRate / 2))
        let edges = (0..<(bands + 2)).map { hz(low + (high - low) * Double($0) / Double(bands + 1)) }
        let frequencies = (0..<bins).map { Double(sampleRate / 2) * Double($0) / Double(bins - 1) }
        var filters = [Float](repeating: 0, count: bins * bands)
        for b in 0..<bands {
            let norm = 2 / (edges[b + 2] - edges[b])
            for k in 0..<bins {
                let down = (frequencies[k] - edges[b]) / (edges[b + 1] - edges[b])
                let up = (edges[b + 2] - frequencies[k]) / (edges[b + 2] - edges[b + 1])
                filters[k * bands + b] = Float(max(0, min(down, up)) * norm)
            }
        }
        return filters
    }
}
