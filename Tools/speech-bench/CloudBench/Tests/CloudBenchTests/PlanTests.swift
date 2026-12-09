import Foundation
import Testing

@testable import CloudBench

@Suite struct KeysAndPlan {
    @Test func theEnvironmentComesBeforeTheKeychain() {
        let keys = Keys(environment: ["SONIOX_API_KEY": " env-key-1234 "], keychain: { $0 == "soniox" ? "chain-key-1234" : nil })
        #expect(keys.key(account: "soniox", env: "SONIOX_API_KEY") == "env-key-1234")
        let chain = Keys(environment: [:], keychain: { $0 == "soniox" ? "chain-key-1234" : nil })
        #expect(chain.key(account: "soniox", env: "SONIOX_API_KEY") == "chain-key-1234")
        #expect(Keys(environment: [:], keychain: nil).key(account: "soniox", env: "SONIOX_API_KEY") == nil)
    }

    @Test func everyLoadedKeyIsScrubbedInEveryForm() {
        let key = Keys(environment: ["X": "abc-def/ghi+jkl"], keychain: nil).key(account: "x", env: "X")!
        let base64 = Data(key.utf8).base64EncodedString()
        let text = Redaction.scrub("a \(key) b \(base64) c")
        #expect(!text.contains(key))
        #expect(!text.contains(base64))
        #expect(text == "a [key] b [key] c")
        #expect(CloudFailure("oops \(key)").description == "oops [key]")
    }

    @Test func theStoreCommandAsksForTheKeyInsteadOfTakingIt() {
        #expect(Keys.storeCommand(account: "groq") == "security add-generic-password -U -s fyi.savi.morse.bench -a groq -w")
    }

    @Test func thePlanSkipsProvidersWithoutAKeyAndCostsTheRest() {
        let plan = Plan(
            speech: ["openai", "groq"], voices: ["fish", "cartesia"], clipSeconds: [3, 3], speechRuns: 2, voiceRuns: 2,
            hasKey: { $0.id != "cartesia" && $0.id != "groq" })
        #expect(plan.speech.map(\.id) == ["openai", "groq"])
        // 12 s of audio at $0.0045 a minute.
        #expect(abs(plan.speech[0].cost - 0.0009) < 1e-9)
        // Groq bills 10 s a request: 40 s at $0.04 an hour.
        #expect(abs(plan.speech[1].cost - 40.0 / 3600 * 0.04) < 1e-9)
        let text = plan.describe()
        #expect(text.contains("skipped: no key (GROQ_API_KEY, or Keychain item groq)"))
        #expect(text.contains("skipped: no key (CARTESIA_API_KEY"))
        #expect(abs(plan.total - plan.speech[0].cost - plan.voices[0].cost) < 1e-12)
    }

    @Test func theDefaultRunStaysWellUnderADollar() {
        // The 65 eval clips are about 200 s of audio, three seconds each.
        let clips = [Double](repeating: 200.0 / 65, count: 65)
        let plan = Plan(
            speech: Catalog.speech.map(\.id), voices: Catalog.voices.map(\.id), clipSeconds: clips, speechRuns: 2,
            voiceRuns: 2, hasKey: { _ in true })
        #expect(plan.total < 0.6)
    }

    @Test func everyAccountSaysWhereItsKeyComesFrom() {
        #expect(Set(Accounts.all.map(\.id)).count == Accounts.all.count)
        for account in Accounts.all {
            #expect(account.env.hasSuffix("_API_KEY"))
            #expect(account.keysPage.hasPrefix("https://"))
        }
        #expect(Set(Catalog.speech.map(\.id)).count == Catalog.speech.count)
        #expect(Catalog.voices.filter(\.baseline).map(\.id) == ["fish"])
    }
}

@Suite struct AudioShapes {
    @Test func aWAVRoundTrips() throws {
        let wav = WAV.encode(Array(tone.prefix(1000)), rate: 24_000)
        let decoded = try #require(WAV.decode(wav))
        #expect(decoded.rate == 24_000)
        #expect(decoded.samples.count == 1000)
        #expect(abs(decoded.samples[100] - tone[100]) < 0.001)
    }

    @Test func pcmIsResampledTo16kHz() throws {
        // 24 000 samples (1 s at 24 kHz) of 16-bit PCM.
        let pcm = PCM.int16(tone[...]) + PCM.int16(tone.prefix(8_000))
        let samples = try Decode.samples16k(pcm, format: .pcm16(rate: 24_000))
        #expect(abs(samples.count - 16_000) < 400)
    }
}
