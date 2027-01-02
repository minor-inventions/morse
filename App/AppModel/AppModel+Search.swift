import MorseKeys
import MorseMeetings
import MorseSpeech

/// The search key: opens the window that finds apps, meetings and files on this Mac.
extension AppModel {
    func showSearch() {
        fileWindow.show(localFiles, library: library, embeddings: appEmbeddings, meetings: meetings)
    }

    /// Meetings are found by what was meant with the same model as files, once it's here.
    func searchMeetings(byMeaning ready: Bool) {
        guard ready else { return meetings.notes.useEncoder(nil) }
        meetings.notes.useEncoder(
            MeetingEncoder(
                model: AppEmbeddings.revision,
                passages: { [weak self, appEmbeddings] passages in
                    // Dictation uses the same hardware, and someone is waiting for it.
                    while await self?.dictation.busy == true { try await Task.sleep(for: .seconds(1)) }
                    return try await appEmbeddings.documentVectors(passages)
                },
                question: { [appEmbeddings] in try await appEmbeddings.queryVector($0) }))
    }

    /// Why the search key can't be `key`, in a few words for under its field. Nil when it's free.
    func refusedForSearch(_ key: Shortcut) -> String? {
        if key.isLone { return "Use a combination with ⌃, ⌥ or ⌘." }
        if keys.active.values.contains(key) { return "That’s the dictation key." }
        if let reason = takenByMeeting(key) { return reason }
        if SystemShortcuts.enabled().contains(key) { return "macOS already uses \(key.label)." }
        return nil
    }

    func useSearchKey() {
        let heard = searchKey.flatMap { refusedForSearch($0) == nil ? $0 : nil }
        // The default never takes over an existing shortcut.
        if heard == nil, searchKey != nil, !Shortcut.choseSearch(in: AppDefaults.shared) {
            searchKey = nil
            return
        }
        keyMonitor.useSearch(heard)
    }
}
