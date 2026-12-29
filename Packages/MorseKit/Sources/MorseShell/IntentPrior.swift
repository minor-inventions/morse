import Foundation
import MorseDo
import MorseSearch

/// The same rules supply the visual renderer and the classifier's local prior.
public typealias IntentPrior = VisualRoute

extension VisualRoute {
    /// Ignore leading hesitation and address only when checking intent.
    /// Keep the original request for the classifier, planner and input payload.
    static func normalized(_ request: String) -> String {
        request.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            .replacing(Patterns.hesitation, with: "")
    }

    /// The classifier identifies what to make. A separate check requires a destination
    /// in the current instruction before the computer can be used to make it.
    enum CreationDestination: Equatable, Sendable {
        case chat, application(String), ambiguous, candidate(String)
    }

    static func creationDestination(_ request: String) -> CreationDestination? {
        let text = normalized(request)
        let command = String(text.prefix { !"\"“‘`".contains($0) })
        let use = command.firstMatch(of: Patterns.use)
        guard
            use != nil
                || command.contains(Patterns.create)
        else { return nil }

        // Keep the whole name, including punctuation and spaces. A preposition
        // alone ("in blue", "with arrows") is never permission to use an app.
        let tail = command.matches(of: Patterns.destination).last
        guard let raw = use?.1 ?? tail.map({ command[$0.range.upperBound...] }) else { return .chat }
        let name = String(raw).trimmingCharacters(in: .whitespacesAndNewlines.union(.init(charactersIn: ".,!?")))
            .replacing(Patterns.please, with: "")
        guard !name.isEmpty, name.utf8.count <= 128, !name.contains("/"),
            !name.contains(Patterns.here)
        else { return .chat }
        // Common product aliases can also refer to web apps with no local bundle.
        let explicit = name.contains(Patterns.appSuffix) || workspaceAliases.contains(name)
        let conflict =
            blocked(command)
            || command.contains(Patterns.discusses)
            || command.contains(Patterns.decorates)
        if conflict { return explicit || use != nil ? .ambiguous : .chat }
        return explicit ? .application(name) : .candidate(name)
    }

    private static let workspaceAliases: Set<String> = [
        "keynote", "pages", "numbers", "notes", "figma", "canva", "sketch", "powerpoint", "excel", "word",
        "photoshop", "illustrator", "google slides", "google docs", "google sheets",
    ]

    /// A named workspace can override drawing history. A label, hypothetical
    /// change or reference to the drawing itself cannot authorize observation.
    public static func surface(_ request: String) -> String? {
        let text = normalized(request)
        // An embedded example cannot supply permission for a screen read.
        let command = String(text.prefix { !"\"“:".contains($0) })
            .replacing(Patterns.address, with: "")
        guard
            !command.contains(Patterns.hypothetical),
            !command.contains(Patterns.ownDrawing),
            !command.contains(Patterns.thenDraws)
        else { return nil }

        let screen = refersToScreenContent(command)
        let window = command.contains(Patterns.window)
        let app = command.contains(Patterns.app)
        let visible = command.contains(Patterns.openPage)
        guard screen || window || app || visible else { return nil }

        return command
    }

    /// A screen can be the subject of general advice. Require a request to inspect it
    /// or a reference to what is visible before treating it as a live destination.
    private static func refersToScreenContent(_ command: String) -> Bool {
        guard let screen = command.firstMatch(of: Patterns.screen) else { return false }
        let before = String(command[..<screen.range.lowerBound])
        let after = String(command[screen.range.upperBound...])
        if after.contains(Patterns.shown) { return true }
        guard after.contains(Patterns.follows) else { return false }
        if before.contains(Patterns.inspects) {
            return true
        }
        if before.contains(Patterns.contents) { return true }
        guard before.contains(Patterns.locates) || screen.output.hasPrefix("on ") else { return false }
        return !before.contains(Patterns.cleans)
    }

    static func comparesDrawing(_ request: String) -> Bool {
        let text = normalized(request).trimmingCharacters(in: .punctuationCharacters)
        guard let match = text.wholeMatch(of: Patterns.comparison)
        else { return false }
        return workspaceAliases.contains(String(match.1))
    }

    public static func isScreenReview(_ request: String) -> Bool {
        computerTarget(request) != nil
    }

    private static func computerTarget(_ request: String) -> Self? {
        guard let command = surface(request), !blocked(request) else { return nil }
        if command.contains(Patterns.points) { return .guide }
        if command.contains(Patterns.asksAbout),
            !command.contains(Patterns.live)
        {
            return nil
        }
        if command.contains(Patterns.reviews) {
            return .act
        }
        return nil
    }

    static func blocked(_ request: String) -> Bool {
        let text = normalized(request)
        return text.contains(Patterns.negated)
            || text.contains(Patterns.operates)
            || text.contains(Patterns.quotes)
    }

    static func exploresDrawing(_ command: String) -> Bool {
        [
            "explode ", "reassemble ", "separate the parts", "show an exploded view",
            "show me an exploded view", "simulate a failure", "show me what happens if", "show me what happens when",
        ].contains(where: command.hasPrefix)
    }

    public static func choose(_ request: String, context: Context, entry: Entry) -> Self {
        let text = normalized(request)
        if QuickCommand.reference(text) != nil { return .clarify }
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
        let computer = drawing ? nil : computerTarget(command)
        if drawing || context == .drawing || (context == .ambiguous && computer != nil) {
            if [" then ", " and open ", " and click ", " and send ", " and delete "].contains(where: command.contains) {
                return .clarify
            }
        }
        if let computer { return computer }
        if !drawing, context != .fresh, surface(command) != nil,
            !["open", "click", "press", "type", "paste", "insert", "launch"].contains(verb)
        {
            return .clarify
        }
        if context == .ambiguous, !drawing, !["open", "click", "press", "type"].contains(verb) {
            return .clarify
        }
        // The panel has first refusal. A static drawing can still be explained.
        if VisualLesson.Command.parse(text, active: false) == .restart {
            return context == .drawing ? .explain : .clarify
        }
        if context == .drawing, !explanation, isQuestion(words, drawing: drawing) {
            return .explain
        }
        if command.hasPrefix("draw attention") { return .guide }
        if context == .drawing, exploresDrawing(command) { return .edit }
        if drawing {
            switch creationDestination(request) {
            case .application: return .act
            case .ambiguous: return .clarify
            case .chat:
                if context == .drawing, AssistantIntent.canvasEdit(request, nodeIDs: []) { return .edit }
            case .candidate, nil: break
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
}

/// Swift compiles a pattern written inline again on every call, which costs far more than matching it.
/// Kept here it compiles once. A `Regex` never changes, so threads can share it.
private enum Patterns {
    nonisolated(unsafe) static let hesitation =
        /^(?:(?:um|uh|okay|ok|hey morse|please|can you|could you|would you)[, ]+)+/
    nonisolated(unsafe) static let use =
        /^use (.+?) to (?:draw|sketch|create|make|design|write|draft|compose|build|paint|render|illustrate)\b/
    nonisolated(unsafe) static let create =
        /^(?:(?:now|please|can you|could you|would you|i want you to|i need you to)[, ]+)*(?:create|make|draw|sketch|build|design|generate|write|draft|compose|illustrate|visualize|plot|diagram|chart|animate|simulate|paint|render)\b/
    nonisolated(unsafe) static let destination = /\b(?:in|into|using|with|on)\s+/
    nonisolated(unsafe) static let please = /(?:,? please)$/
    nonisolated(unsafe) static let here = /\b(?:here|chat|morse)\b/
    nonisolated(unsafe) static let appSuffix = /^(?:the )?.+ app$/
    nonisolated(unsafe) static let discusses =
        /\b(?:tutorial|instructions|guide|how|about (?:\w+ )*\w+ing) (?:in|using|with|on)\b/
    nonisolated(unsafe) static let decorates =
        /\b(?:here|in chat|in this chat|like|how to|or|style|called|labeled|labelled|and|then)\b/
    nonisolated(unsafe) static let address =
        /^(?:(?:now|okay|ok|hey morse|morse|please|can you|could you|would you|i want you to|i need you to)[, ]+)+/
    nonisolated(unsafe) static let hypothetical =
        /^(?:what if|what (?:(?:would|could|will) )?happens? if|show me what happens|imagine)\b/
    nonisolated(unsafe) static let ownDrawing =
        /\b(?:this|that|the|our|your) (?:drawing|diagram|illustration|simulation) (?:you|we|from)\b/
    nonisolated(unsafe) static let thenDraws = /\b(?:and |then )(?:draw|sketch|illustrate|animate)\b/
    nonisolated(unsafe) static let window =
        /\b(?:this|my|my current|the current|the active|the frontmost) (?:browser |safari |chrome )?(?:tab|window|webpage|page|website|app)\b/
    nonisolated(unsafe) static let app =
        /\b(?:in|on) (?:safari|chrome|mail|notes|finder|calendar|pages|numbers|keynote|slack|xcode)\b/
    nonisolated(unsafe) static let openPage =
        /\b(?:page|website|site|tab|window|app) (?:i have open|i['’]m viewing|in front of me)\b/
    nonisolated(unsafe) static let screen =
        /\b(?:my|the|this|on) (?:(?:computer|mac|laptop) )?(?:screen|display|desktop)\b/
    nonisolated(unsafe) static let shown = /^ (?:looks?|shows?|says?|clear|readable|legible)\b/
    nonisolated(unsafe) static let follows = /^(?:[,.!?]|$| (?:and|then|right|now|for|to|in|with)\b)/
    nonisolated(unsafe) static let inspects =
        /\b(?:look at|review|inspect|check|describe|summarize|read|see|examine|analyze) $/
    nonisolated(unsafe) static let contents = /\bcontents? of $/
    nonisolated(unsafe) static let locates = /\bon $/
    nonisolated(unsafe) static let cleans = /\b(?:clean|cleaner|cleaning|wipe|spray|alcohol|water|apply|put)\b/
    nonisolated(unsafe) static let comparison = /compare (?:this|that|it) (?:to|with) .+ (?:in|on) (.+)/
    nonisolated(unsafe) static let points = /^(?:where|which|point|circle|highlight|show me where)\b/
    nonisolated(unsafe) static let asksAbout = /^(?:what|tell|show|describe)\b/
    nonisolated(unsafe) static let live = /\b(?:this|my|current|active|frontmost|open|screen|desktop|display)\b/
    nonisolated(unsafe) static let reviews =
        /^(?:look|review|describe|summarize|read|what(?:[’']s)?|show|tell|take a look)\b/
    nonisolated(unsafe) static let negated =
        /\b(?:never|not|leave|stop|don['’]?t|without|ignore|instead of|then|except|avoid)\b/
    nonisolated(unsafe) static let operates =
        /\b(?:click|press|send|delete|type|paste|open up|launch|restart|buy|submit)\b/
    nonisolated(unsafe) static let quotes = /["“”`]/
}
