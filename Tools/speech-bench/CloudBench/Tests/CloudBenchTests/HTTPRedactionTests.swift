import Foundation
import Testing

@testable import CloudBench

@Suite struct HTTPRedactionTests {
    @Test func scrubBeforeCharacterAndByteLimits() {
        let key = "fake-boundary-credential"
        Redaction.register(key)
        for prefix in [String(repeating: "a", count: 295), String(repeating: "界", count: 198)] {
            let body = Data((prefix + key).utf8)
            let error = CloudFailure(provider: "test", status: 400, body: body)
            #expect(error.description.hasSuffix(prefix + "[key]"))
        }
    }

    @Test func omitPotentiallyIncompleteStreamBody() {
        let key = "fake-stream-credential"
        Redaction.register(key)
        let body = Data((String(repeating: "a", count: 1995) + key).utf8.prefix(2000))
        let error = CloudFailure(provider: "test", status: 429, body: body)
        #expect(error.description == "test: HTTP 429 (rate limited): [body omitted]")
    }
}
