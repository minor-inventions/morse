import Foundation

extension ProviderSettings {
    public enum ProviderIssue: Equatable, Sendable {
        case signIn, other(String)

        var message: String {
            switch self {
            case .signIn: "Sign in again"
            case .other(let message): message
            }
        }
    }

    public var configured: [ProviderItem] {
        all.filter { item in
            if item == .local { return assistant.hasLocalChoice }
            if item == .onDevice || item == .chatGPT(nil) { return false }
            if case .chatGPT = item { return true }
            if case .api(let provider) = item, provider.editableAddress {
                // Keys are scoped to a host. An optional localhost key doesn't
                // mean every suggested port on that host is configured.
                return cleanup.hasServer(provider)
            }
            return hasKey(item) || !usedFor(item).isEmpty
        }
    }
}
