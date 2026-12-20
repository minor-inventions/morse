#if DEBUG
    import Foundation

    import MorseModels

    struct PlannerTrial: Sendable {
        let planner: any Planner
        let watch: Bool
        let effort: String
    }

    /// Only the capture comparison varies the settling path.
    struct PlannerVariant: Sendable {
        let model: String
        let effort: ThinkingEffort?
        let watch: Bool

        static let models = [
            Self(model: CleanupModel.gptTerra.id, effort: nil, watch: true),
            Self(model: CleanupModel.gptTerra.id, effort: ThinkingEffort.none, watch: true),
            Self(model: CleanupModel.gptLuna.id, effort: ThinkingEffort.none, watch: true),
        ]

        static let efforts = [ThinkingEffort.none, .low, .medium].map {
            Self(model: CleanupModel.gptTerra.id, effort: $0, watch: true)
        }

        static func capture(model: String, effort: ThinkingEffort?) -> [Self] {
            let resolved = Planners.openAIEffort(model: model, override: effort)
            return [false, true].map { Self(model: model, effort: resolved, watch: $0) }
        }

        // Give each model every position twice in six measured rounds, in both directions.
        static func order<T>(_ variants: [T], round: Int) -> [T] {
            if variants.count == 2 { return round.isMultiple(of: 2) ? variants : variants.reversed() }
            let orders = [[0, 1, 2], [2, 1, 0], [1, 2, 0], [0, 2, 1], [2, 0, 1], [1, 0, 2]]
            return orders[round % orders.count].map { variants[$0] }
        }

        // Count completed rows, including warm-ups, so a resume keeps each trial's original position.
        static func schedule<T>(_ variants: [T], runs: Int) -> [(Int, T)] {
            (0...runs).flatMap { round in order(variants, round: round).map { (round, $0) } }
        }

        func planner(_ providers: ModelProviders, account: UUID) -> any Planner {
            providers.benchmarkPlanner(account, model: model, effort: effort)
        }
    }
#endif
