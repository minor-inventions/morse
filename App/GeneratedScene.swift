import AppKit
import MorseModels
import MorseShell
import MorseVisuals

@MainActor enum GeneratedScene {
    static func resolve(
        _ request: String, route: VisualRoute, last: VisualAttachment?, planner: any Planner,
        allowed: @MainActor () -> Bool, progress: @MainActor @Sendable (String) -> Void = { _ in },
        race: Race? = nil,
        standard: @MainActor () async -> VisualSession.Result
    ) async -> VisualSession.Result {
        let custom = route == .edit ? last?.flow.scene?.program != nil : SpatialProgram.requested(request)
        guard custom else { return await standard() }
        race?.trace?.event(.spatial, .start)
        do {
            return .answer(
                try await select(
                    request, editing: route == .edit ? last : nil, planner: planner, allowed: allowed,
                    progress: progress, race: race))
        } catch {
            guard !Task.isCancelled else { return .stopped }
            if let failure = error as? AssistantError { return .fallback(failure.spoken(provider: planner.provider)) }
            if SpatialProgram.simulating(request) && route == .draw {
                return .fallback("I couldn’t verify this simulation. Try naming the inputs and the output to show.")
            }
            guard route == .draw else { return .fallback("I couldn’t verify the revision. The original is unchanged.") }
            guard error is VisualError, allowed() else { return .fallback("I couldn’t finish that drawing.") }
            race?.trace?.event(.spatial, .switchedFormat)
            return await standard()
        }
    }

    /// Scoped to a single foreground request. No generated code or frames are cached on disk.
    @MainActor final class Race {
        let publish: @MainActor (VisualAttachment) -> Void
        var first: VisualAttachment?
        var frames = [String: [Data]]()
        // Only the primary draft can supply stills. The other draft keeps the original prompt.
        var pacing: VisualPacing?
        var persist = false
        var mode = VisualPacing.Mode.standard
        weak var draft: DrawingDraft?
        var onPreview: (@MainActor (Data) -> Void)?
        private var rendering: Task<Void, Never>?
        private var sequence = 0
        private(set) var previewMS = [Int]()
        func stopPreviews() {
            rendering?.cancel()
            rendering = nil
            onPreview = nil
        }
        func snapshot(_ source: String, start: Date) {
            guard first == nil, onPreview != nil, sequence < 2, !Task.isCancelled else { return }
            sequence += 1
            let number = sequence
            rendering?.cancel()
            rendering = Task { @MainActor [weak self] in
                guard !Task.isCancelled, let data = try? await SpatialHost.samples(source, preview: true).first,
                    !Task.isCancelled, let self, self.first == nil, self.sequence == number,
                    let onPreview = self.onPreview
                else { return }
                self.previewMS.append(Int(Date.now.timeIntervalSince(start) * 1000))
                self.trace?.event(.renderer, .preview)
                onPreview(data)
            }
        }
        private var announced = false
        func announce(_ summary: String, progress: @MainActor (String) -> Void) {
            guard !announced, first == nil, !Task.isCancelled else { return }
            announced = true
            progress(summary)
        }
        var trace: VisualDiagnostics.Trace?
        var attempts = [Attempt]()
        var firstReadyMS: Int?
        var retriesSkipped = 0
        func mayUpdate(_ visual: VisualAttachment, originalCue: UUID, currentCue: UUID) -> Bool {
            (first == nil || first == visual) && (visual.flow.scene?.program == nil || originalCue == currentCue)
        }
        init(publish: @escaping @MainActor (VisualAttachment) -> Void = { _ in }) { self.publish = publish }
        func receive(_ item: VisualAttachment, samples: [Data], start: Date) {
            guard let program = item.flow.scene?.program else { return }
            frames[program] = samples
            guard first == nil else { return }
            stopPreviews()
            first = item
            firstReadyMS = Int(Date.now.timeIntervalSince(start) * 1000)
            publish(item)
        }
    }

    // Relative times only. Never retain the prompt or generated text in diagnostics.
    struct Attempt: Encodable {
        let alternate: Bool
        let repair: Bool
        let startMS: Int
        var firstTextMS: Int?
        var headerMS: Int?
        var codeMS: Int?
        var bytes: Int?
        var validatedMS: Int?
    }

    struct Selection: Encodable {
        var mode = VisualPacing.Mode.standard
        var previewMS = [Int]()
        var attempts = [Attempt]()
        var firstReadyMS: Int?
        var retriesSkipped = 0
        var firstMS: Int?
        var alternateMS: Int?
        var selected = "first"
        var candidateFirst = Bool.random()
        var verdict: SpatialReview.Verdict?
    }

    static func select(
        _ request: String, editing: VisualAttachment?, planner: any Planner,
        allowed: @MainActor () -> Bool, progress: @MainActor @Sendable (String) -> Void = { _ in },
        race supplied: Race? = nil,
        record: (Selection, Data?) -> Void = { _, _ in }
    ) async throws -> VisualAttachment {
        guard editing == nil, planner.task(request, withHistory: request + " review") == request + " review"
        else {
            return try await draw(
                request, editing: editing, planner: planner, allowed: allowed, progress: progress,
                diagnostics: supplied?.trace)
        }
        try Task.checkCancellation()
        guard allowed() else { supplied?.trace?.event(.privacy, .blocked); throw VisualError.invalid }
        let start = Date.now
        var report = Selection(), sheet: Data?
        let race = supplied ?? Race()
        let calibration = race.pacing?.revision
        if let pacing = race.pacing {
            race.mode = pacing.mode(provider: planner.provider, model: planner.model)
        }
        defer {
            report.mode = race.mode
            if let pacing = race.pacing, calibration == pacing.revision, !Task.isCancelled, allowed(),
                let primary = race.attempts.first(where: { !$0.alternate && !$0.repair }),
                primary.firstTextMS != nil
            {
                pacing.record(
                    provider: planner.provider, model: planner.model, mode: race.mode,
                    readyMS: race.firstReadyMS, previewMS: race.previewMS.first,
                    primaryValid: primary.validatedMS != nil,
                    lostReview: report.verdict?.accept(candidateFirst: report.candidateFirst) == true,
                    persist: race.persist)
            }
            race.stopPreviews()
            report.previewMS = race.previewMS
            report.attempts = race.attempts
            report.firstReadyMS = race.firstReadyMS
            report.retriesSkipped = race.retriesSkipped
            race.trace?.event(
                .selection,
                report.selected == "failed"
                    ? .rejected : (report.selected.hasPrefix("alternate") ? .alternate : .primary))
            if report.selected.contains("unavailable") { race.trace?.event(.selection, .unavailable) }
            record(report, sheet)
        }
        async let alternative = alternate(
            request, planner: planner, allowed: allowed, start: start, race: race, progress: progress)
        let primary: VisualAttachment
        do {
            primary = try await draw(
                request, editing: nil, planner: planner, allowed: allowed,
                progress: progress, race: race, start: start)
            report.firstMS = Int(Date.now.timeIntervalSince(start) * 1000)
        } catch {
            report.selected = "failed"
            guard !Task.isCancelled, allowed(), let other = await alternative, allowed(), !Task.isCancelled else {
                throw error
            }
            report.alternateMS = other.1
            report.selected = "alternate only"
            return other.0
        }
        let other = await alternative
        try Task.checkCancellation()
        guard allowed() else { throw VisualError.invalid }
        guard let (second, elapsed) = other else { report.selected = "first only"; return primary }
        report.alternateMS = elapsed
        guard let a = primary.flow.scene, let b = second.flow.scene,
            let x = a.program, let y = b.program, x != y,
            b.extraControls.count >= a.extraControls.count, a.narration.isEmpty || !b.narration.isEmpty
        else { return primary }
        do {
            guard let one = race.frames[x], let two = race.frames[y] else { throw VisualError.invalid }
            let jpeg = try SceneCritic.sheet(report.candidateFirst ? two + one : one + two)
            sheet = jpeg
            try Task.checkCancellation()
            guard allowed() else { throw VisualError.invalid }
            report.verdict = try await SpatialReview.compare(request, jpeg: jpeg, planner: planner)
        } catch { report.selected = "first (comparison unavailable)" }
        try Task.checkCancellation()
        guard allowed() else { throw VisualError.invalid }
        // When the alternate arrived first, keep it on a tie unless the primary
        // preserves more controls or the comparison failed.
        if race.first == second, let vote = report.verdict,
            !vote.accept(candidateFirst: !report.candidateFirst),
            a.narration.count <= b.narration.count
        {
            report.selected = "alternate"
            return second
        }
        if report.verdict?.accept(candidateFirst: report.candidateFirst) == true {
            report.selected = "alternate"
            return second
        }
        return primary
    }

    private static func alternate(
        _ request: String, planner: any Planner, allowed: @MainActor () -> Bool, start: Date, race: Race,
        progress: @MainActor @Sendable (String) -> Void
    )
        async -> (VisualAttachment, Int)?
    {
        guard
            let item = try? await draw(
                request, editing: nil, planner: planner, allowed: allowed, alternate: true,
                progress: progress, race: race, start: start)
        else { return nil }
        return (item, Int(Date.now.timeIntervalSince(start) * 1000))
    }

    static func draw(
        _ request: String, editing: VisualAttachment?, planner: any Planner,
        allowed: @MainActor () -> Bool, fast: Bool = true, alternate: Bool = false,
        progress: @MainActor @Sendable (String) -> Void = { _ in },
        race: Race? = nil, start: Date = .now,
        diagnostics: VisualDiagnostics.Trace? = nil,
        onRetry: (String?, SpatialQuality?) -> Void = { _, _ in }
    ) async throws -> VisualAttachment {
        try Task.checkCancellation()
        if let editing {
            guard editing.provider == planner.provider, editing.model == planner.model,
                editing.flow.scene?.program != nil
            else { throw VisualError.invalid }
        }
        var prior = editing?.flow.scene?.program
        if let scene = editing?.flow.scene, let source = prior {
            var metadata =
                [
                    "title": scene.title, "summary": scene.summary, "control": scene.control ?? "",
                    "stages": scene.narration, "extras": scene.extraControls,
                ] as [String: Any]
            if let sim = scene.simulation {
                var spec = ["output": sim.output, "rule": sim.rule]
                spec["failure"] = sim.failure
                metadata["simulation"] = spec
            }
            let data = try JSONSerialization.data(withJSONObject: metadata, options: [.sortedKeys])
            prior = "// " + String(decoding: data, as: UTF8.self) + "\n" + source
        }
        let retained = SpatialQuality.retainedControl(editing?.flow.scene?.control, request: request)
        var issue: SpatialQuality?
        for attempt in 0...1 {
            try Task.checkCancellation()
            let trace = race?.trace ?? diagnostics
            guard allowed() else { trace?.event(.privacy, .blocked); throw VisualError.invalid }
            let index = attempt + (alternate ? 2 : 0)
            var stage = VisualDiagnostics.Stage.generation
            trace?.event(stage, attempt == 0 ? .start : .repair, attempt: index)
            @MainActor func elapsed() -> Int { Int(Date.now.timeIntervalSince(start) * 1000) }
            var timing = Attempt(alternate: alternate, repair: attempt != 0, startMS: elapsed())
            defer { race?.attempts.append(timing) }
            do {
                var preview: (@MainActor @Sendable (String) -> Void)?
                if let race, race.onPreview != nil, !alternate, attempt == 0, editing == nil {
                    preview = { source in race.snapshot(source, start: start) }
                }
                let proposal = try await SpatialProgram.generate(
                    request, prior: prior, planner: planner, repair: attempt != 0, fast: fast, alternate: alternate,
                    retainedControl: retained, issue: issue, previewMode: race?.mode ?? .standard,
                    firstText: {
                        timing.firstTextMS = elapsed(); trace?.event(.generation, .firstText, attempt: index)
                    }, checkpoint: preview,
                    summary: { summary in
                        timing.headerMS = elapsed()
                        SpatialHost.prepareRenderer()
                        guard allowed(), !Task.isCancelled else { return }
                        if let race { race.announce(summary, progress: progress) } else { progress(summary) }
                    })
                timing.codeMS = elapsed()
                trace?.capture(proposal, attempt: index)
                timing.bytes = proposal.source.utf8.count
                trace?.event(.generation, .generated, attempt: index, bytes: timing.bytes)
                stage = .validation
                if SpatialProgram.simulating(request) || editing?.flow.scene?.simulation != nil {
                    guard let model = proposal.simulation else { throw VisualError.invalid }
                    if ["failure", "fails", "stoppage"].contains(where: request.lowercased().contains),
                        model.failure == nil
                    {
                        throw VisualError.invalid
                    }
                }
                prior = proposal.source
                if retained != nil, let previous = editing?.flow.scene?.extraControls, previous != proposal.extras {
                    throw SpatialQuality.control
                }
                let labels = try SpatialQuality.check(
                    control: proposal.control, retained: retained, stages: proposal.stages)
                stage = .renderer
                trace?.event(.renderer, .start, attempt: index)
                let draft = race?.draft
                draft?.checks += 1
                defer { draft?.checks -= 1 }
                let result = try await validate(
                    proposal, labels: labels, editing: editing, planner: planner, review: race != nil)
                try Task.checkCancellation()
                guard allowed() else { trace?.event(.privacy, .blocked); throw VisualError.invalid }
                timing.validatedMS = elapsed()
                trace?.event(.renderer, .accepted, attempt: index)
                race?.receive(result.visual, samples: result.samples, start: start)
                return result.visual
            } catch let reason as SpatialQuality {
                trace?.event(stage, .rejected, attempt: index, quality: reason)
                guard attempt == 0 else { throw VisualError.invalid }
                issue = reason
            } catch {
                trace?.event(stage, .failure(error), attempt: index)
                guard error is VisualError, attempt == 0 else { throw error }
                issue = nil
            }
            if let race, race.first != nil {
                race.retriesSkipped += 1
                throw VisualError.invalid
            }
            onRetry(prior, issue)
        }
        throw VisualError.invalid
    }

    static func validate(
        _ proposal: SpatialProgram, labels: [String], editing: VisualAttachment?, planner: any Planner,
        review: Bool = false
    )
        async throws -> (visual: VisualAttachment, samples: [Data])
    {
        let samples = try await SpatialHost.samples(
            proposal.source, labels: labels, review: review, extras: proposal.extras.count,
            simulation: proposal.simulation)
        try Task.checkCancellation()
        guard samples[0] != samples[1], samples[0] != samples[2] || samples[1] != samples[3],
            let image = NSBitmapImageRep(data: samples[0])?.cgImage,
            let ctx = CGContext(
                data: nil, width: 480, height: 240, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { throw VisualError.invalid }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: 480, height: 240))
        guard let small = ctx.makeImage() else { throw VisualError.invalid }
        let rep = NSBitmapImageRep(cgImage: small)
        for quality in [0.82, 0.6, 0.4, 0.2] {
            guard let jpeg = rep.representation(using: .jpeg, properties: [.compressionFactor: quality]),
                jpeg.count <= 21000
            else { continue }
            let flow = try Flow.generated(
                title: proposal.title, summary: proposal.summary, control: proposal.control, source: proposal.source,
                preview: jpeg, stages: proposal.stages, extraControls: proposal.extras, simulation: proposal.simulation)
            let visual = VisualAttachment(
                flow: flow, provider: planner.provider, model: planner.model, parent: editing?.flow.revision)
            return (visual, samples)
        }
        throw VisualError.limit
    }
}
