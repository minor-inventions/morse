import Foundation

/// True on GitHub's hosted runners, where `checks.yml` runs `just check --unsigned`
/// (ADR 0073). Those are virtual Macs: Vision reads no text there, and they run slower
/// than any Mac Morse runs on. The few tests that need either skip there; the pre-push
/// hook still runs them on a real Mac.
enum HostedRunner {
    static let isActive = ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true"
}
