import Foundation

/// A local interpretation. Only AssistantIntent can authorize a computer task.
public enum VisualRoute: String, Codable, Sendable, Equatable {
    case draw, edit, explain, guide, act, local, clarify
    public enum Context: Sendable { case fresh, drawing, ambiguous }
    public enum Entry: Sendable { case chat, shortcut }

    /// Naming the drawing brings it back after other replies. "It" means the drawing only while
    /// the conversation is still about it.
    public static func context(
        history: [RecentDictations.Entry], request: String? = nil, now: Date = .now
    ) -> Context {
        if let request, Chat.namesDrawing(request), Chat.drawing(in: history, now: now) != nil { return .drawing }
        guard let last = Chat.endsOnDrawing(history) else { return .fresh }
        return Chat.answerable(last, now: now) ? .drawing : .ambiguous
    }

    /// Start a new visual lesson only for a named subject or an explicit visual request.
    /// “Teach me how to …” can instead be an ordinary question about using the Mac.
    public static func lessonRequested(_ request: String) -> Bool {
        let text = normalized(request).trimmingCharacters(in: .punctuationCharacters)
        guard text.hasPrefix("teach me "), !text.contains("without a diagram"), !text.contains("text only") else {
            return false
        }
        if ["with a diagram", "with a visual", "in 3d", "with an animation", "and draw"].contains(where: text.contains)
        {
            return true
        }
        return ["teach me how a ", "teach me how an ", "teach me how the "].contains(where: text.hasPrefix)
            && text.hasSuffix(" works")
    }

    static func questionWithDrawing(_ verb: String, _ command: String) -> Bool {
        ["how", "what", "why"].contains(verb)
            && ["can you draw it", "could you draw it", "can you draw that", "with a diagram"].contains(where: {
                command.trimmingCharacters(in: .punctuationCharacters).hasSuffix(" " + $0)
            })
    }

    static func isQuestion(_ words: [String], drawing: Bool) -> Bool {
        let text = words.joined(separator: " ")
        let reference = [
            "this drawing", "the drawing", "that drawing", "this diagram", "the diagram", "that diagram",
            "this animation", "the animation", "that animation", "you drew", "you just drew",
        ].contains(where: text.contains)
        if ["the drawing", "the diagram", "the animation", "in the drawing", "in the diagram"].contains(text) {
            return true
        }
        if [
            "that one", "the other one", "the other side", "and the other side", "and that one", "go on",
            "and the other one", "say more", "why is that", "and then",
        ].contains(text) {
            return true
        }
        if drawing && !reference { return false }
        if ["what if", "what happens if", "show me what happens"].contains(where: text.hasPrefix) {
            return false
        }
        if !reference
            && ["button", "menu", "mac", "screen", "click", "settings", "toolbar"].contains(where: words.contains)
        {
            return false
        }
        // A spoken interruption often arrives in the same utterance as the question.
        for prefix in ["wait ", "hold on ", "pause ", "pause the lesson "] where text.hasPrefix(prefix) {
            let question = text.dropFirst(prefix.count)
            if ["why ", "how ", "what ", "which part ", "can you explain "].contains(where: question.hasPrefix) {
                return true
            }
        }
        if text.hasPrefix("which part ") { return true }
        if reference && ["where", "which"].contains(words.first ?? "") { return true }
        return ["explain", "describe", "why", "what", "how"].contains(words.first ?? "")
            || [
                "talk about ", "talk to me about ", "talk me through ", "walk me through ",
                "tell me ", "discuss ", "go into detail about ", "help me understand ", "elaborate on ", "expand on ",
                "now explain ", "now tell me ", "now talk about ", "and what about ", "and why ",
                "show me why ", "and how ", "and the ", "does it ", "does that ", "is it ", "is that ",
                "could it ", "would it ", "and what ", "where does it ", "which one ",
            ].contains(where: text.hasPrefix)
    }
}
