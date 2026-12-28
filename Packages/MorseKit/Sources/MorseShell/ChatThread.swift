import Foundation
import MorseDo
import MorseModels
import MorseVisuals

/// What a text answer knows about the conversation: the exchanges so far, and what each drawing
/// shows. Only text turns get it. Control of the Mac keeps the shorter `Chat.task`,
/// which reaches as far back when a text turn hands it the task.
extension Chat {
    /// A pause this long ends a conversation: it survives lunch, not the night.
    static let threadGap: TimeInterval = 12 * 60 * 60
    static let threadMost = 20
    static let threadLimit = 24_000
    /// The newest exchanges go nearly whole. Older ones go as an excerpt.
    private static let whole = 6
    private static let detailedDrawings = 3

    /// The current conversation, newest first, without dictations.
    static func thread(_ history: [RecentDictations.Entry], now: Date) -> [RecentDictations.Entry] {
        var after = now
        var result: [RecentDictations.Entry] = []
        for entry in history where entry.isAssistant {
            guard after.timeIntervalSince(entry.date) <= threadGap else { break }
            result.append(entry)
            after = entry.date
        }
        return result
    }

    /// Whether a text reply sees anything said before.
    public static func goesOn(_ history: [RecentDictations.Entry], now: Date = .now) -> Bool {
        !thread(history, now: now).isEmpty
    }

    /// The conversation's newest drawing, even when text replies followed it.
    public static func drawing(
        in history: [RecentDictations.Entry], now: Date = .now
    ) -> (entry: RecentDictations.Entry, visual: VisualAttachment)? {
        for entry in thread(history, now: now) { if let visual = entry.visual { return (entry, visual) } }
        return nil
    }

    /// The drawing a text answer wanted under it, made from that answer. Nil when no valid one came
    /// back: the words stand alone.
    @MainActor public static func illustration(
        _ drawing: String, history: RecentDictations,
        planner: any Planner, visuals: VisualSession, trace: VisualDiagnostics.Trace? = nil,
        allowed: @MainActor () -> Bool
    ) async -> VisualAttachment? {
        // A bundled renderer draws it. Never a generated program for something nobody asked for.
        let result = await visuals.respond(
            drawing, entry: .chat, context: .fresh, history: history, planner: planner, resolvedRoute: .draw,
            allowed: allowed, trace: trace)
        guard case .answer(let visual) = result, !Task.isCancelled else { return nil }
        return visual
    }

    /// Whether the last thing said was the drawing or a question about it, and so "it" means the drawing.
    static func endsOnDrawing(_ history: [RecentDictations.Entry]) -> RecentDictations.Entry? {
        guard let last = history.first(where: \.isAssistant), last.visual != nil || last.aboutDrawing == true,
            !last.isIllustrated
        else { return nil }
        return last
    }

    /// The request plainly names a drawing Morse made, not a chart in some app.
    static func namesDrawing(_ request: String) -> Bool {
        let text = IntentPrior.normalized(request)
        guard IntentPrior.surface(request) == nil, !text.contains(Patterns.place) else {
            return false
        }
        return QuickCommand.namesDrawing(text)
    }

    /// The request after the conversation it belongs to, as text. A drawing's parts go only to the
    /// provider that made it.
    static func conversation(
        _ request: String, history: [RecentDictations.Entry], provider: String, now: Date = .now
    ) -> String {
        var drawings = 0
        var room = threadLimit
        var blocks: [String] = []
        for (index, entry) in thread(history, now: now).prefix(threadMost).enumerated() {
            let recent = index < whole
            var lines = ["- The user asked: " + excerpt(entry.text, recent ? 3000 : 200)]
            for change in entry.corrections ?? [] { lines.append("  The user added: " + excerpt(change.text, 200)) }
            if let answer = entry.answer, !answer.isEmpty {
                lines.append("  You replied: " + excerpt(answer, recent ? 3000 : 240))
            }
            if let visual = entry.visual {
                drawings += 1
                // Its title and parts are the provider's own output, so another one only learns it exists.
                let own = visual.provider == provider
                var line = "  With that reply you showed " + (own ? "the drawing “\(visual.flow.title)”" : "a drawing")
                line += drawings == 1 ? ", the newest one." : "."
                if drawings <= detailedDrawings, own {
                    line += " It contains: " + excerpt(visual.flow.details.joined(separator: "; "), 1500)
                }
                lines.append(line)
            }
            let block = lines.joined(separator: "\n")
            guard block.count <= room else { break }
            room -= block.count
            blocks.append(block)
        }
        guard !blocks.isEmpty else { return request }
        return (["Earlier in this conversation, oldest first:"] + blocks.reversed() + ["Now the user asks: " + request])
            .joined(separator: "\n")
    }

    private static func excerpt(_ text: String, _ limit: Int) -> String {
        text.count <= limit ? text : text.prefix(limit) + "…"
    }
}

extension Flow {
    /// The drawing's public labels, values and connections. Never its program.
    var details: [String] {
        guard let scene else {
            return nodes.map { "\($0.id): \($0.label) (\($0.state.rawValue))" } + edges.map { "\($0.from) → \($0.to)" }
        }
        var notes = scene.narration
        if notes.isEmpty { notes = scene.labels ?? [] }
        if !scene.targets.isEmpty {
            notes.append("Parts in order: " + scene.targets.prefix(24).joined(separator: ", "))
            if let index = scene.highlight { notes.append("Highlighted: " + scene.targets[index]) }
        }
        notes += scene.marks?.compactMap(\.text) ?? []
        notes += scene.document?.layers.compactMap(\.label) ?? []
        if let values = scene.values { notes.append("Values in order: " + values.description) }
        return notes
    }
}

/// Swift compiles a pattern written inline again on every call, which costs far more than matching it.
/// Kept here it compiles once. A `Regex` never changes, so threads can share it.
private enum Patterns {
    nonisolated(unsafe) static let place = /\b(?:in|on|from) (?:my|this|the current)\b/
}
