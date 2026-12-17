import MorseKeys

/// The key: never one dictation, the assistant or macOS already uses.
extension DoCoordinator {
    func refused(_ key: Shortcut) -> String? {
        guard let model else { return nil }
        if key.isLone { return "Use a combination with ⌃, ⌥ or ⌘." }
        if model.keys.active.values.contains(key) { return "That’s the dictation key." }
        if model.askKeys.active.values.contains(key) { return "That’s the assistant key." }
        if SystemShortcuts.enabled().contains(key) { return "macOS already uses \(key.label)." }
        return nil
    }

    func useKey() {
        let heard = shortcut.flatMap { refused($0) == nil ? $0 : nil }
        // A first-run default never takes over an existing shortcut.
        if heard == nil, shortcut != nil, AppDefaults.shared.data(forKey: Self.keyPreference) == nil {
            shortcut = nil
            return
        }
        keyLabel = heard?.label ?? ""
        model?.keyMonitor.useControl(heard)
    }
}
