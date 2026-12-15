import Foundation
import Testing

/// GitHub's hosted runners, where `checks.yml` runs `just check --unsigned` (ADR 0073).
/// They're virtual Macs: on their paravirtual GPU, Vision's `.accurate` text recognition
/// (the locator's) fails with `nilError` while `.fast` works (checked on PR #197), and
/// they're slower than any Mac Morse runs on. Tests that need a real Mac carry `.needsRealMac(…)`; they skip on those
/// runners and still run everywhere else, including the pre-push hook's signed check.
/// `scripts/check.sh` lists what skipped.
enum HostedRunner {
    static let isActive =
        ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true"
        || ProcessInfo.processInfo.environment["CI"] == "true"
}

extension Trait where Self == ConditionTrait {
    /// Skipped on CI's virtual Macs, with why. Prefixed so `check.sh` can list it.
    static func needsRealMac(_ why: String) -> Self {
        .disabled(if: HostedRunner.isActive, Comment(rawValue: "needs a real Mac: \(why)"))
    }
}
