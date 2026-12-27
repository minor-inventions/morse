#if DEBUG
    import AppKit
    import MorseCore
    import MorseDo
    import MorseShell
    import os

    extension AppModel {
        /// Only in the isolated snapshot app. Exercise each answer through its production callback.
        func snapshotReview(_ look: String, save: (NSWindow, String) -> Void) async {
            guard AppDefaults.snapshotting else { return }
            let original = doing.request
            let editor = pill.model.editor
            let drive = doing.drive
            defer {
                doing.request = nil
                doing.session.dismiss()
                closeChat()
                doing.request = original
                doing.drive = drive
                pill.model.editor = editor
            }
            doing.drive = false
            var previous: UUID?
            for input in ["button", "chat", "voice", "cancel"] {
                doing.request = nil
                doing.session.dismiss()
                chatOpen = true
                doing.request = Chat.Request(.task, "Tell Priya I’ll be there at 1", id: recent.nextID, generation: 1)
                pill.clearDraft()
                let answer = Task { await doing.session.previewApproval() }
                try? await Task.sleep(for: .milliseconds(600))
                guard let id = doing.session.pendingReview?.id, pill.model.replyTo == id,
                    pill.model.sendReview?.id == id, pill.model.composing
                else {
                    answer.cancel()
                    Log.make("snapshots").error("snapshot failed for draft review (missing reply binding)")
                    return
                }
                if let previous { pill.model.decideSend(previous, true) }
                previous = id
                switch input {
                case "button":
                    save(pill.window, "pill-chat-review\(look)")
                    pill.model.decideSend(id, true)
                case "chat":
                    pill.model.draft = "send it"
                    sendChat(pill.model.draft)
                case "voice":
                    doing.answeringReview = id
                    doing.follow(.run("send it", released: .now))
                default:
                    doing.request = nil
                    pill.model.decideSend(id, false)
                }
                let approved = await answer.value
                if approved != (input != "cancel") {
                    Log.make("snapshots").error(
                        "snapshot failed for draft review (wrong answer for \(input, privacy: .public))")
                }
            }
        }
    }
#endif
