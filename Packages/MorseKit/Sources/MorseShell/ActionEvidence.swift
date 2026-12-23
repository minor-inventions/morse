import Foundation

/// Independent of model scores. Only the current instruction can grant input.
/// Drawing history alone neither authorizes input nor vetoes a new Mac task.
struct ActionEvidence {
    private let command: String

    init(_ request: String) {
        command = IntentPrior.normalized(request)
    }

    /// A workspace before the verb is a candidate until local lookup confirms it.
    var scoped: (application: String, instruction: String)? {
        guard let parts = command.wholeMatch(of: /in ([\p{L}\p{N} .+&-]{1,80}),\s+(.+)/) else { return nil }
        let name = String(parts.1).trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, !["chat", "morse", "this chat"].contains(name) else { return nil }
        let instruction = String(parts.2)
        guard ActionEvidence(instruction).permitsInput(prior: .act) else { return nil }
        return (name, instruction)
    }

    /// Eligibility for a second local interpretation, never a grant by itself.
    /// Do not reconsider destructive, externally visible, or referential actions.
    var canReconsider: Bool {
        guard command.split(whereSeparator: \.isWhitespace).count >= 3,
            !command.contains(
                /[\n;:?\x60“”"]|\b(?:never|no|not|don['’]?t|without|instead|unless|except|avoid|stop|if|ignore|pretend|example|imagine|instructions|it|this|that|them|those|these|there|previous|above|again|diagram|drawing|picture|animation|screen|chat)\b/
            ),
            !command.contains(
                /\b(?:delete|remove|erase|send|reply|forward|share|publish|upload|post|buy|pay|purchase|order|submit|subscribe|install|uninstall|execute|terminal|password|login|sign in|permission|account|security|privacy|reset|quit|close|restart|shutdown|paste|type|press|click)\b/
            )
        else { return false }
        // A bare request to find or look up a fact doesn't specify a Mac
        // operation. Explicit file searches and app scopes have their own routes.
        return command.contains(
            /^(?:search|go to|navigate to|visit|browse|check|view|filter|sort|select|switch to|open|play|download|set (?:an? |my |the )?(?:alarm|timer|reminder) for)\s+\S/
        )
    }

    var referencesReply: Bool {
        command.contains(
            /^(?:now )?(?:paste|copy|insert|send|forward|type) (?:the |your )?(?:last|previous|above) (?:reply|response|answer|draft|message|text)\b/
        )
    }

    func permitsInput(prior: IntentPrior) -> Bool {
        guard
            command.contains(
                /^(?:now )?(?:click|press|type|paste|open|launch|insert|scroll|move|send|switch|navigate|close|save|select|go|search|find|add|delete|rename|turn|set|play|pause|copy|reply|forward|start|stop)\b/
            ), !command.contains(/\b(?:never|not|don['’]?t|without|instead of|then|unless|except|avoid)\b/)
        else { return false }
        if prior == .act { return true }
        if prior == .local { return command.contains(/^(?:open|launch|switch to)\s+/) }
        // Crossing out of an edit or stale drawing requires a concrete UI object.
        // Never infer that object from quoted text, an app mention or past turns.
        guard prior == .clarify || prior == .edit else { return false }
        return command.contains(
            /^(?:now )?(?:close|switch to|move|select|scroll|save(?: a copy of)?|rename|copy) (?:this|my|the) (?:(?:current|active|frontmost|browser|first|last|next|previous) )?(?:tab|window|file|folder|spreadsheet|slide|document|page|paragraph|selection|note|message|project)(?: (?:up|down|left|right))?(?: please)?[.!?]?$/
        )
    }
}
