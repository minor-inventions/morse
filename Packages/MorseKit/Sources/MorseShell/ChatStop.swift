import Foundation
import MorseDo

extension Chat {
    /// A click belongs to one run, even if the card changes underneath it.
    public struct Stop: Equatable, Sendable {
        public enum Kind: Sendable { case reply, task, drawing, edit }
        public let id: UUID
        public let kind: Kind
        public let pending: Bool
        public var isVisual: Bool { kind == .edit || kind == .drawing }

        @MainActor
        public init?(session: AgentSession, drive: Bool, route: VisualRoute?, hasSteps: Bool) {
            guard !drive, let run = session.stoppingID ?? session.runningID else { return nil }
            if case .confirming = session.phase { return nil }
            id = run
            pending = session.stoppingID != nil
            switch route {
            case .edit: kind = .edit
            case .draw: kind = .drawing
            default: kind = hasSteps ? .task : .reply
            }
        }
    }
}
