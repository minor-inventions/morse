import Foundation

/// A provider account: where its key comes from and where Savi gets one. Model ids, voices
/// and prices below are data: they retire every quarter, so check them against
/// `research/speech-landscape/notes/cloud-apis.md` before a run.
public struct Account: Sendable {
    /// The Keychain account under `Keys.service`.
    public var id: String
    public var env: String
    public var name: String
    public var keysPage: String
    /// What to switch on in the account before a run, for the least kept.
    public var privacy: String
}

public enum Accounts {
    public static let openAI = Account(
        id: "openai", env: "OPENAI_API_KEY", name: "OpenAI", keysPage: "https://platform.openai.com/api-keys",
        privacy: "Nothing to set: /v1/audio/transcriptions keeps nothing for abuse monitoring.")
    public static let groq = Account(
        id: "groq", env: "GROQ_API_KEY", name: "Groq", keysPage: "https://console.groq.com/keys",
        privacy: "Settings → Data Controls: turn on zero data retention.")
    public static let elevenLabs = Account(
        id: "elevenlabs", env: "ELEVENLABS_API_KEY", name: "ElevenLabs",
        keysPage: "https://elevenlabs.io/app/settings/api-keys",
        privacy: "The bench asks for enable_logging=false. Only an explicit Zero Retention refusal enables logging for this adapter, with a note. Delete the history afterwards in the app if you like.")
    public static let assemblyAI = Account(
        id: "assemblyai", env: "ASSEMBLYAI_API_KEY", name: "AssemblyAI",
        keysPage: "https://www.assemblyai.com/dashboard/api-keys",
        privacy: "Dashboard → Data Controls: opt out of model training (paid accounts). The bench requests deletion of each batch transcript. Check notes and errors for deletion failures.")
    public static let deepgram = Account(
        id: "deepgram", env: "DEEPGRAM_API_KEY", name: "Deepgram", keysPage: "https://console.deepgram.com/",
        privacy: "Nothing to set: the bench sends mip_opt_out=true on every request.")
    public static let soniox = Account(
        id: "soniox", env: "SONIOX_API_KEY", name: "Soniox", keysPage: "https://console.soniox.com/",
        privacy: "Nothing to set: real-time audio isn't stored and nothing is used for training.")
    public static let fish = Account(
        id: "fish", env: "FISH_API_KEY", name: "Fish Audio", keysPage: "https://fish.audio/app/api-keys/",
        privacy: "No option offered.")
    public static let inworld = Account(
        id: "inworld", env: "INWORLD_API_KEY", name: "Inworld",
        keysPage: "https://platform.inworld.ai/ (API Keys; copy the Basic (Base64) key)",
        privacy: "Zero data retention is a workspace setting from the Developer plan up; nothing to set below that.")
    public static let cartesia = Account(
        id: "cartesia", env: "CARTESIA_API_KEY", name: "Cartesia", keysPage: "https://play.cartesia.ai/keys",
        privacy: "No option below enterprise.")
    public static let speechify = Account(
        id: "speechify", env: "SPEECHIFY_API_KEY", name: "Speechify", keysPage: "https://console.speechify.ai/api-keys",
        privacy: "No option documented.")

    public static let all = [openAI, groq, elevenLabs, assemblyAI, deepgram, soniox, fish, inworld, cartesia, speechify]
}

/// How a provider bills, for the estimate shown before a run. List prices on 2026-12-08; free
/// credit on most accounts makes the real charge lower.
public enum Pricing: Sendable {
    /// Per minute of audio, each request billed at least `minimum` seconds, plus `overhead`
    /// seconds of socket time (connecting, waiting for the final text).
    case audio(perMinute: Double, minimum: Double = 0, overhead: Double = 0)
    /// Per million characters of text.
    case text(perMillion: Double)

    public func cost(seconds clips: [Double], runs: Int) -> Double {
        guard case .audio(let rate, let minimum, let overhead) = self else { return 0 }
        return clips.map { max($0, minimum) + overhead }.reduce(0, +) * Double(runs) / 60 * rate
    }

    public func cost(sentences: [String], runs: Int) -> Double {
        guard case .text(let rate) = self else { return 0 }
        return Double(sentences.map(\.utf8.count).reduce(0, +) * runs) / 1_000_000 * rate
    }
}

public struct SpeechEntry: Sendable {
    public var id: String
    public var account: Account
    public var what: String
    public var pricing: Pricing
    public var make: @Sendable (_ key: String, _ keyterms: [String]) throws -> any Transcriber
}

public struct VoiceEntry: Sendable {
    public var id: String
    public var account: Account
    public var what: String
    public var pricing: Pricing
    /// The baseline every other voice is compared with.
    public var baseline = false
    public var make: @Sendable (_ key: String) throws -> any Voice
}

public enum Catalog {
    /// For a rehearsal only: `SPEECH_BENCH_LOCAL_PORT=<port>` sends every request to that
    /// port on 127.0.0.1 (http and ws, same paths) instead of the provider. Never another host.
    private static let configuredPort = ProcessInfo.processInfo.environment["SPEECH_BENCH_LOCAL_PORT"]

    public static func validateRehearsal() throws {
        _ = try parsePort(configuredPort)
    }

    static func parsePort(_ value: String?) throws -> Int? {
        guard let value else { return nil }
        guard let port = Int(value), (1...65535).contains(port) else {
            throw CloudFailure("SPEECH_BENCH_LOCAL_PORT must be a port from 1 through 65535")
        }
        return port
    }

    static func local(_ url: URL, port: String? = configuredPort) throws -> URL {
        guard let localPort = try parsePort(port) else { return url }
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            throw CloudFailure("Cannot parse rehearsal URL")
        }
        parts.scheme = parts.scheme == "wss" ? "ws" : "http"
        parts.host = "127.0.0.1"
        parts.port = localPort
        guard let result = parts.url, result.host == "127.0.0.1", result.port == localPort else {
            throw CloudFailure("Cannot construct loopback rehearsal URL")
        }
        return result
    }

    public static let speech: [SpeechEntry] = [
        SpeechEntry(
            id: "openai", account: Accounts.openAI, what: "gpt-transcribe, batch, keywords",
            pricing: .audio(perMinute: 0.0045), make: {
                var preset = OpenAICompatibleTranscriber.Preset.openAI
                preset.base = try local(preset.base)
                return OpenAICompatibleTranscriber(preset: preset, key: $0, keyterms: $1)
            }),
        SpeechEntry(
            id: "groq", account: Accounts.groq, what: "whisper-large-v3-turbo, batch",
            pricing: .audio(perMinute: 0.04 / 60, minimum: 10),
            make: { key, _ in
                var preset = OpenAICompatibleTranscriber.Preset.groq
                preset.base = try local(preset.base)
                return OpenAICompatibleTranscriber(preset: preset, key: key)
            }),
        SpeechEntry(
            id: "scribe", account: Accounts.elevenLabs, what: "Scribe v3, batch, keyterms",
            pricing: .audio(perMinute: 0.25 / 60), make: { ScribeBatch(key: $0, keyterms: $1, base: try local(ScribeBatch.address)) }),
        SpeechEntry(
            id: "scribe-live", account: Accounts.elevenLabs, what: "Scribe v3 Live, commit at release, keyterms",
            pricing: .audio(perMinute: 0.27 / 60, overhead: 1), make: { ScribeLive(key: $0, keyterms: $1, base: try local(ScribeLive.address)) }),
        SpeechEntry(
            id: "assemblyai", account: Accounts.assemblyAI, what: "STT-3.7 Realtime Agent, ForceEndpoint, keyterms",
            pricing: .audio(perMinute: 0.45 / 60, overhead: 1.5), make: { AssemblyAIRealtime(key: $0, keyterms: $1, base: try local(AssemblyAIRealtime.address)) }),
        SpeechEntry(
            id: "assemblyai-batch", account: Accounts.assemblyAI, what: "STT-3.7, upload and poll, keyterms",
            pricing: .audio(perMinute: 0.26 / 60), make: { AssemblyAIBatch(key: $0, keyterms: $1, base: try local(AssemblyAIBatch.address)) }),
        SpeechEntry(
            id: "nova-3+keyterms", account: Accounts.deepgram, what: "Nova-3, Finalize at release, keyterms",
            pricing: .audio(perMinute: 0.0061, overhead: 0.5),
            make: { Deepgram(key: $0, model: .nova3Keyterms, keyterms: $1, base: try local(Deepgram.address)) }),
        SpeechEntry(
            id: "flux-close", account: Accounts.deepgram, what: "Flux, CloseStream at release",
            pricing: .audio(perMinute: 0.0065, overhead: 0.5), make: { Deepgram(key: $0, model: .fluxClose, keyterms: $1, base: try local(Deepgram.address)) }),
        SpeechEntry(
            id: "soniox", account: Accounts.soniox, what: "stt-rt-v6, finalize at release, context terms",
            pricing: .audio(perMinute: 0.12 / 60, overhead: 1), make: { SonioxRealtime(key: $0, keyterms: $1, base: try local(SonioxRealtime.address)) }),
    ]

    public static let voices: [VoiceEntry] = [
        VoiceEntry(
            id: "fish", account: Accounts.fish, what: "S3 Pro on /v1/tts, latency low",
            pricing: .text(perMillion: 15), baseline: true, make: { FishVoice(key: $0, base: try local(FishVoice.address)) }),
        VoiceEntry(
            id: "fish-openai", account: Accounts.fish, what: "S3 Pro on the OpenAI-shaped /v1/audio/speech",
            pricing: .text(perMillion: 15), make: {
                var preset = OpenAISpeechVoice.Preset.fish
                preset.base = try local(preset.base)
                return OpenAISpeechVoice(preset: preset, key: $0)
            }),
        VoiceEntry(
            id: "elevenlabs-flash", account: Accounts.elevenLabs, what: "Flash v2.5, HTTP stream",
            pricing: .text(perMillion: 40), make: { ElevenLabsVoice(key: $0, base: try local(ElevenLabsVoice.address)) }),
        VoiceEntry(
            id: "elevenlabs-v4-turbo", account: Accounts.elevenLabs, what: "v4 Turbo, Text-to-Dialogue socket",
            pricing: .text(perMillion: 40), make: { ElevenLabsDialogueVoice(key: $0, base: try local(ElevenLabsDialogueVoice.address)) }),
        VoiceEntry(
            id: "inworld", account: Accounts.inworld, what: "TTS-2, HTTP stream",
            pricing: .text(perMillion: 25), make: { InworldVoice(key: $0, model: "inworld-tts-2", base: try local(InworldVoice.address)) }),
        VoiceEntry(
            id: "inworld-flash", account: Accounts.inworld, what: "TTS-2 Flash, HTTP stream",
            pricing: .text(perMillion: 15), make: { InworldVoice(key: $0, model: "inworld-tts-2-flash", base: try local(InworldVoice.address)) }),
        VoiceEntry(
            id: "cartesia", account: Accounts.cartesia, what: "Sonic 3.6, server-sent events",
            pricing: .text(perMillion: 65), make: { CartesiaVoice(key: $0, base: try local(CartesiaVoice.address)) }),
        VoiceEntry(
            id: "speechify", account: Accounts.speechify, what: "Simba 3.5, HTTP stream",
            pricing: .text(perMillion: 15), make: { SpeechifyVoice(key: $0, base: try local(SpeechifyVoice.address)) }),
    ]

    /// The answers the voices read: the same six assistant-style sentences the local voices
    /// were measured on (research/speech-landscape/bench_tts.py), so the numbers line up.
    public static let sentences = [
        "Your build failed because the settings view still imports the old audio module.",
        "Open the file on the left, and delete line forty two.",
        "That button saves the draft, and the one next to it sends it.",
        "The test runs in about three seconds, so you can try it again right away.",
        "I'd rename the function to load profile, since that's what it does now.",
        "It's a quarter past nine in London, and it's raining.",
    ]
}

/// What a `--cloud` run would do and cost, given the keys found.
public struct Plan: Sendable {
    public struct Line: Sendable {
        public var id: String
        public var what: String
        public var account: Account
        public var cost: Double
        public var hasKey: Bool
    }

    public var speech: [Line]
    public var voices: [Line]
    public var total: Double { (speech + voices).filter(\.hasKey).map(\.cost).reduce(0, +) }

    public init(
        speech ids: [String], voices voiceIds: [String], clipSeconds: [Double], speechRuns: Int, voiceRuns: Int,
        hasKey: (Account) -> Bool
    ) {
        speech = Catalog.speech.filter { ids.contains($0.id) }.map {
            Line(
                id: $0.id, what: $0.what, account: $0.account, cost: $0.pricing.cost(seconds: clipSeconds, runs: speechRuns),
                hasKey: hasKey($0.account))
        }
        voices = Catalog.voices.filter { voiceIds.contains($0.id) }.map {
            Line(
                id: $0.id, what: $0.what, account: $0.account,
                cost: $0.pricing.cost(sentences: Catalog.sentences, runs: voiceRuns), hasKey: hasKey($0.account))
        }
    }

    /// The plan as Savi sees it before saying y or n. Never shows a key, only whether one
    /// was found.
    public func describe() -> String {
        var lines: [String] = []
        func row(_ line: Line) -> String {
            let id = line.id.padding(toLength: 21, withPad: " ", startingAt: 0)
            let what = line.what.padding(toLength: 56, withPad: " ", startingAt: 0)
            return line.hasKey
                ? "  \(id)\(what)\(String(format: "$%.3f", line.cost))"
                : "  \(id)\(what)skipped: no key (\(line.account.env), or Keychain item \(line.account.id))"
        }
        lines.append("Speech to text:")
        lines += speech.map(row)
        lines.append("Voices:")
        lines += voices.map(row)
        lines.append(String(format: "Estimated total at list prices: $%.2f (free credit usually covers it).", total))
        return lines.joined(separator: "\n")
    }
}
