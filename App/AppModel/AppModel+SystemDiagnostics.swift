import Foundation
import MorseShell
import MorseSpeech
import Security

extension AppModel {
    /// Every finished load counts, whoever asked for it: launch, Setup, Settings or a retry.
    func observeModelLoads() {
        speechModels.onLoad = { [weak self, weak diagnostics] model in
            let id = self?.speechModels.savedID(model) ?? model.id
            let trace = diagnostics?.begin(model: id, feature: .speechModel, initial: .modelLoad)
            return { result in
                switch result {
                case .ready:
                    trace?.finish(.committed)
                    self?.meetings.ready()
                case .cancelled: trace?.finish(.stopped)
                case .failed, .mismatch:
                    trace?.event(.modelLoad, result == .mismatch ? .mismatch : .failed)
                    trace?.finish(.failed)
                }
                if let event = DictationReadiness.Event(result) { self?.apply(event) }
            }
        }
        library.onDownload = { [weak diagnostics] asset in
            let trace = diagnostics?.begin(model: asset.name, feature: .download, initial: .download)
            return { result in
                switch result {
                case .ready: trace?.finish(.committed)
                case .cancelled: trace?.finish(.stopped)
                case .failed:
                    trace?.event(.download, .failed)
                    trace?.finish(.failed)
                }
            }
        }
    }

    func recordGrants(trusted: Bool, keys: Bool) {
        let trace = diagnostics.begin(feature: .permissions, initial: .setup, checkpoint: false)
        let mic: VisualDiagnostics.Code =
            switch micAccess {
            case .allowed: .granted
            case .denied: .denied
            case .notAsked: .notAsked
            }
        trace.event(.microphone, mic)
        trace.event(.accessibility, trusted ? .granted : .blocked)
        trace.event(.postEvents, keys ? .granted : .blocked)
        if PrivacyEntry.isTranslocated(Bundle.main.bundlePath) { trace.event(.installation, .translocated) }
        trace.event(.installation, Self.signatureKind())
        // A launch is an observation, not a failed permission request.
        trace.finish(.passedThrough)
    }

    private static func signatureKind() -> VisualDiagnostics.Code {
        var code: SecCode?
        var info: CFDictionary?
        var staticCode: SecStaticCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
            SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode,
            SecCodeCopySigningInformation(staticCode, [], &info) == errSecSuccess,
            let flags = (info as? [String: Any])?[kSecCodeInfoFlags as String] as? UInt32
        else { return .unverified }
        return SecCodeSignatureFlags(rawValue: flags).contains(.adhoc) ? .adHoc : .signed
    }
}
