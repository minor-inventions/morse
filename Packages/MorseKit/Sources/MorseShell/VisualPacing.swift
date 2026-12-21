import Foundation

/// Per-model calibration for the first attempt only. Never changes the validation or repair path.
@MainActor public final class VisualPacing {
    public enum Mode: String, Codable, Sendable { case standard, early, direct }

    private struct Sample: Codable {
        let mode: Mode
        let ready: Int?
        let preview: Int?
        let valid: Bool
        let lostReview: Bool
    }
    private struct Profile: Codable {
        let provider, model: String
        var samples: [Sample]
    }
    private let defaults: UserDefaults?
    private let key = "visualPacing.v1"
    private var profiles = [Profile]()
    public private(set) var revision = 0

    public init(defaults: UserDefaults? = nil) {
        self.defaults = defaults
        if let data = defaults?.data(forKey: key), data.count <= 131072,
            let saved = try? JSONDecoder().decode([Profile].self, from: data)
        {
            profiles = Array(saved.suffix(12))
        }
    }

    public func clear() {
        revision += 1
        profiles.removeAll()
        defaults?.removeObject(forKey: key)
    }

    public func record(
        provider: String, model: String, mode: Mode, readyMS: Int?, previewMS: Int?,
        primaryValid: Bool, lostReview: Bool = false, persist: Bool = false
    ) {
        guard !provider.isEmpty, !model.isEmpty, provider.utf8.count <= 256, model.utf8.count <= 512,
            readyMS.map({ (1...600000).contains($0) }) ?? !primaryValid
        else { return }
        let index = profiles.firstIndex { $0.provider == provider && $0.model == model }
        var profile = index.map { profiles.remove(at: $0) } ?? Profile(provider: provider, model: model, samples: [])
        let preview = previewMS.flatMap { $0 > 0 && $0 < (readyMS ?? 0) ? $0 : nil }
        profile.samples =
            Array(profile.samples.suffix(11)) + [
                Sample(mode: mode, ready: readyMS, preview: preview, valid: primaryValid, lostReview: lostReview)
            ]
        profiles.append(profile)
        profiles = Array(profiles.suffix(12))
        if persist, let data = try? JSONEncoder().encode(profiles) { defaults?.set(data, forKey: key) }
    }

    public func mode(provider: String, model: String) -> Mode {
        guard let history = profiles.first(where: { $0.provider == provider && $0.model == model })?.samples,
            history.count >= 4
        else { return .standard }
        let recent = history.suffix(4)
        // Recheck the normal prompt after four direct draws, even for a formerly fast model.
        if recent.allSatisfy({ $0.mode == .direct }) { return .standard }
        if recent.last?.mode == .direct { return .direct }
        if recent.contains(where: { $0.mode == .direct }) { return .standard }
        if recent.filter({ $0.valid }).count < 2 || recent.filter({ ($0.ready ?? Int.max) <= 10000 }).count >= 3 {
            return .direct
        }
        let early = recent.filter { $0.mode == .early }
        if !early.isEmpty {
            if recent.last?.mode == .standard { return .standard }
            if early.filter({ $0.lostReview }).count >= 2 { return .standard }
            if early.count < 4 { return .early }
            // Drop experiments that lose primary reliability or fail to buy useful viewing time.
            let control = history.filter { $0.mode == .standard }.suffix(4)
            guard control.count == 4, early.filter({ $0.valid }).count >= control.filter({ $0.valid }).count,
                early.filter({ sample in
                    guard sample.valid, let preview = sample.preview, let ready = sample.ready else { return false }
                    return preview <= 20000 && ready >= preview + 3000
                }).count >= 2
            else { return .standard }
            return .early
        }
        let slow = recent.filter { ($0.ready ?? 0) > 25000 }.count
        let late = recent.filter { ($0.preview ?? Int.max) > 20000 }.count
        return slow >= 3 && late >= 3 ? .early : .standard
    }
}
