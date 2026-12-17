import Foundation

/// The app under test's bundle id and process name, read from its bundle: builds made here
/// are Morse Dev, `fyi.savi.morse.dev` (ADR 0088), not the downloaded Morse.
struct AppUnderTest {
    let id: String
    let process: String

    init(_ path: String) {
        let bundle = Bundle(path: path)
        id = bundle?.bundleIdentifier ?? "fyi.savi.morse.dev"
        process = bundle?.object(forInfoDictionaryKey: "CFBundleExecutable") as? String ?? "Morse Dev"
    }
}
