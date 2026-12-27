import Foundation
import MorseShell

extension PillPanel {
    /// The card: send what's written, or close it (Esc, its Esc button, or a click elsewhere).
    var onSend: (String) -> Void {
        get { model.send }
        set { model.send = newValue }
    }
    var onAnswer: (String) -> Void {
        get { model.answer }
        set { model.answer = newValue }
    }
    var onClose: () -> Void {
        get { model.close }
        set { model.close = newValue }
    }
    /// The card's Clear: the chat's history goes, on this Mac.
    var onClearChat: () -> Void {
        get { model.clearChat }
        set { model.clearChat = newValue }
    }

    /// Clicking the idle pill opens the chat: hovering says so.
    var opensChat: Bool {
        get { model.opensChat }
        set { if model.opensChat != newValue { model.opensChat = newValue } }
    }

    /// The chat above the card.
    var chat: [Chat.Turn] {
        get { model.chat }
        set {
            guard model.chat != newValue else { return }
            model.expansion.update(from: model.chat, to: newValue)
            model.chat = newValue
        }
    }
    var showsChat: Bool {
        get { model.showsChat }
        set {
            guard model.showsChat != newValue else { return }
            model.showsChat = newValue
            if !newValue {
                model.typingAreas = []
                chat = []
            }
        }
    }

    /// The dictation key, for the mic's tooltip.
    var dictationKey: String {
        get { model.dictationKey }
        set { if model.dictationKey != newValue { model.dictationKey = newValue } }
    }

    /// The card's mic: starts and finishes dictating into the card.
    var onDictate: () -> Void {
        get { model.dictate }
        set { model.dictate = newValue }
    }

    var draft: Chat.Draft { model.editor }
    func tooLate() { model.editor.tooLate() }
    /// The draft set aside while an edit is revised goes too, so a private chat's can't come back.
    func clearDraft() {
        model.revisionDraft = nil
        model.editor = Chat.Draft()
    }

    func write(_ text: String, from recording: Chat.Draft.Recording) {
        model.editor.append(text, from: recording)
    }
}
