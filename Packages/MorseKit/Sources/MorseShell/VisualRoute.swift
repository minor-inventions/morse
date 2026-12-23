import Foundation
import MorseDo
import MorseSearch

/// Local policy for new requests only. The caller owns active tasks.
/// Both entry points use the same final words. No speculative observation.
public enum VisualRoute: String, Codable, Sendable, Equatable {
    case draw, edit, explain, guide, act, local, clarify
    public enum Context: Sendable { case fresh, drawing, ambiguous }
    public enum Entry: Sendable { case chat, shortcut }

    private static func normalized(_ request: String) -> String {
        var text = request.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["can you ", "could you ", "would you ", "please "] where text.hasPrefix(prefix) {
            text.removeFirst(prefix.count)
        }
        return text
    }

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

    public static func choose(_ request: String, context: Context, entry: Entry) -> Self {
        let text = normalized(request)
        if FileRequest.parse(text) != nil { return .local }
        // Don't interpret quoted labels as a destination or a second command.
        let command = String(text.prefix { !"\"“".contains($0) })
        let words = command.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        guard let verb = words.first else { return .clarify }
        let explanation =
            lessonRequested(request) || questionWithDrawing(verb, command)
            || ["help", "explain", "teach", "describe", "show"].contains(verb)
                && ["and draw", "and sketch", "and illustrate", "with a diagram"].contains(where: command.contains)
        let creative =
            [
                "make", "create", "generate", "show", "give", "teach", "explain", "build", "design", "animate",
                "compare", "help",
            ].contains(verb)
            && [
                "visual", "poster", "illustration", "interactive", "animation", "slider", "chart", "graph",
                "3d ", "three.js", "threejs", "exploded view", "cutaway", "infographic", "floor plan", "pulse button",
                "stepper",
                "simulation", "diagram", "drawing",
                "sketch",
            ].contains(where: command.contains)
            && !command.hasPrefix("show me where")
            && !(verb == "show" && command.contains(" button") && !command.contains("interactive"))
        let study =
            ["show me how ", "explain how ", "teach me how "].contains(where: command.hasPrefix)
            && [
                "jet engine", "turbofan", "airplane", "airfoil", "wing generates lift", "inner planets", "slider crank",
                "piston", "gears", "turbine",
            ].contains(
                where: command.contains)
        let drawing =
            study || explanation || creative || verb == "animate"
            || (verb == "simulate" && !command.hasPrefix("simulate a failure"))
            || command.hasPrefix("teach me to clap ")
            || ["draw", "diagram", "chart", "plot", "illustrate", "map", "sketch"].contains(verb)
            || (["show", "make", "create", "generate", "visualize", "give"].contains(verb)
                && (words.contains("diagram") || words.contains("flowchart") || words.contains("visual")
                    || verb == "visualize"))
        if context == .ambiguous, !drawing, !["open", "click", "press", "type"].contains(verb) {
            return .clarify
        }
        if drawing || context == .drawing {
            if [" then ", " and open ", " and click ", " and send ", " and delete "].contains(where: command.contains) {
                return .clarify
            }
        }
        // The panel has first refusal. A static drawing can still be explained.
        if VisualLesson.Command.parse(text, active: false) == .restart {
            return context == .drawing ? .explain : .clarify
        }
        if context == .drawing, !explanation, isQuestion(words, drawing: drawing) {
            return .explain
        }
        if command.hasPrefix("draw attention") { return .guide }
        if context == .drawing
            && [
                "explode ", "reassemble ", "separate the parts", "show an exploded view",
                "show me an exploded view", "simulate a failure", "show me what happens if",
                "show me what happens when",
            ].contains(where: command.hasPrefix)
        {
            return .edit
        }
        if drawing {
            if [" in keynote", " in numbers", " in pages"].contains(where: command.hasSuffix) { return .act }
            if context == .drawing,
                ["the drawing", "this drawing", "the diagram", "this diagram", "the visual", "this visual"].contains(
                    where: { command.hasPrefix("make " + $0 + " ") })
            {
                return .edit
            }
            return .draw
        }
        if ["click", "press", "type", "paste", "insert", "open", "launch"].contains(verb) {
            return QuickCommand.parse(text) != nil ? .local : .act
        }
        if context == .drawing {
            if [
                "add", "take", "rename", "mark", "remove", "reverse", "put", "swap", "label", "delete", "change",
                "move", "connect",
            ].contains(verb)
                || [
                    "show traffic", "what if", "what happens if", "bring ", "put it back", "now ", "make ",
                    "highlight ", "color ", "hide ", "show me what",
                ].contains(where: command.hasPrefix)
            {
                return .edit
            }
        }
        if ["where", "which", "point", "circle", "highlight", "show"].contains(verb) { return .guide }
        if context == .drawing || words.contains("diagram") || words.contains("draw") || words.contains("flowchart") {
            return .clarify
        }
        if QuickCommand.parse(text) != nil { return .local }
        return .act
    }

    private static func isQuestion(_ words: [String], drawing: Bool) -> Bool {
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
