import Foundation
import MorseModelCore

/// Opens the connection to a planner's or cloud cleanup's host while the user is still talking, so the
/// request doesn't pay for DNS, TCP and TLS after they stop.
///
/// One `HEAD` to the host's root through the same session the request will use, so the
/// request rides the connection it left open. It carries no key, no request, no screen
/// and no cookie; the reply is thrown away. Sent only to the cloud provider the user picked,
/// only once a request may be coming: the do-it key, or the dictation key with cloud cleanup
/// on (`CleanupWarmup`).
public enum Warmup {
    /// How long the warm-up may take before it's dropped; the request goes out regardless.
    static let timeout: TimeInterval = 5

    /// Opens the connection to `url`'s host. Returns how long it took, or nil if it failed.
    @discardableResult
    public static func connect(to url: URL, http: any HTTP = URLSession.cleanup) async -> Duration? {
        guard let root = root(of: url) else { return nil }
        var request = URLRequest(url: root, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.httpMethod = "HEAD"
        let started = ContinuousClock.now
        do {
            _ = try await http.send(request)
            return started.duration(to: .now)
        } catch {
            return nil
        }
    }

    /// `https://api.openai.com/v1/messages` → `https://api.openai.com/`: the host only.
    static func root(of url: URL) -> URL? {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false), parts.scheme == "https"
        else { return nil }
        parts.path = "/"
        parts.query = nil
        parts.fragment = nil
        parts.user = nil
        parts.password = nil
        return parts.url
    }
}
