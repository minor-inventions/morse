import AppKit
import MorseCore
import MorseModels
import Observation

/// State belongs to one review window. Nothing starts until the corresponding
/// native button is pressed. Only deliberately saved notes outlive this window.
@MainActor
@Observable
final class CodingReview: Identifiable {
    static let windowID = "coding-task"

    enum Section: String, CaseIterable { case brief = "Brief", source = "Source", changes = "Changes", tests = "Tests" }
    enum Work: String { case connect = "Checking sign-in…", propose = "Preparing changes…", tests = "Running tests…" }

    let id = UUID()
    let providers: ModelProviders
    let speak: @MainActor (String) -> Bool
    var section = Section.brief
    var brief: String
    var notes = ProjectNotes.Notes()
    var savedNotes = ProjectNotes.Notes()
    var notesChanged: @MainActor (_ forgotten: Bool) -> Void = { _ in }
    var project: URL?
    var source: CodingSource?
    var references: [CodingSource] = []
    var selected: URL?
    var highlightedLine: Int?
    var provider: ProviderConnection = .claudeCode {
        didSet {
            guard provider != oldValue else { return }
            models = []
            model = ""
            problem = nil
        }
    }
    var models: [ProviderModel] = []
    var model = ""
    var check: ProjectCheck?
    var report: TestReport?
    var baseline: TestReport?
    var proposal: CodingProposal?
    var applied = false
    private(set) var undoable: CodingProposal?
    var work: Work?
    var problem: String?
    @ObservationIgnored private var job: Task<Void, Never>?

    init(brief: String, providers: ModelProviders, speak: @MainActor @escaping (String) -> Bool = { _ in false }) {
        self.brief = brief
        self.providers = providers
        self.speak = speak
    }

    var files: [CodingSource] { [source].compactMap { $0 } + references }
    var locked: Bool { work != nil || proposal != nil }

    var canSend: Bool {
        section == .brief && !locked && source != nil && !brief.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && models.contains(where: { $0.id == model })
    }

    func chooseProject() {
        guard !locked else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.prompt = "Choose project"
        panel.message = "Choose a trusted project. Only files you pick can go to \(provider.name)."
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        setProject(folder)
    }

    func setProject(_ folder: URL) {
        let root = folder.standardizedFileURL.resolvingSymlinksInPath()
        guard !locked, project != root else { return }
        project = root
        undoable = nil
        source = nil
        references = []
        selected = nil
        section = .brief
        check = ProjectCheck(project: root)
        report = nil
        baseline = nil
        problem = nil
        notes = .init()
        savedNotes = .init()
        do {
            notes = try ProjectNotes.standard.load(for: root)
            savedNotes = notes
        } catch { problem = "Couldn’t read the saved notes for this project." }
    }

    func chooseFile(reference: Bool) {
        guard !locked, let project else { return }
        let panel = NSOpenPanel()
        panel.directoryURL = project
        panel.resolvesAliases = false
        panel.prompt = reference ? "Add reference" : "Choose source"
        panel.message = reference ? "Choose a read-only example or test." : "Choose the one file you want to change."
        guard panel.runModal() == .OK, let file = panel.url else { return }
        do {
            let picked = try CodingSource(project: project, file: file)
            guard !files.contains(where: { $0.file == picked.file }) else {
                return problem = "That file is already included."
            }
            if reference {
                guard references.count < 3 else { return }
                references.append(picked)
            } else {
                source = picked
                undoable = nil
            }
            report = nil
            show(picked)
            problem = nil
        } catch { problem = error.localizedDescription }
    }

    func show(_ file: CodingSource, line: Int? = nil) {
        highlightedLine = line
        selected = file.file
        section = .source
    }

    func removeReference(_ file: CodingSource) {
        guard !locked else { return }
        references.removeAll { $0.file == file.file }
        report = nil
        if selected == file.file { selected = source?.file }
    }

    func refreshNotes(forgotten: Bool) {
        guard let project else { return }
        do {
            let current = forgotten ? ProjectNotes.Notes() : try ProjectNotes.standard.load(for: project)
            let conflict = notes.refresh(from: savedNotes, to: current)
            savedNotes = current
            if conflict { problem = "Another review changed these notes. Check your draft before saving." }
        } catch { problem = "Couldn’t refresh saved notes." }
    }

    func saveNotes() {
        guard let project, !locked else { return }
        do {
            try ProjectNotes.standard.save(notes, for: project)
            savedNotes = notes
            notesChanged(false)
            problem = nil
        } catch { problem = error.localizedDescription }
    }

    func forgetNotes() {
        do {
            try ProjectNotes.standard.forgetAll()
            savedNotes = .init()
            notes = .init()
            notesChanged(true)
            problem = nil
        } catch { problem = "Couldn’t remove the saved notes." }
    }

    func loadModels() {
        guard !locked else { return }
        models = []
        model = ""
        begin(.connect) {
            let choices = try await self.providers.models(for: self.provider)
            try Task.checkCancellation()
            self.models = choices
            self.model = choices.first?.id ?? ""
            if choices.isEmpty { self.problem = "\(self.provider.name) has no available models." }
        }
    }

    func propose() {
        guard canSend, let source else { return }
        let choice = ModelSelection(connection: provider, modelID: model)
        begin(.propose) {
            let request = try CodingRequest(
                brief: self.brief, source: source, references: self.references, notes: self.notes.text)
            let result = try await self.providers.propose(request, using: choice)
            try Task.checkCancellation()
            self.proposal = result
            self.section = .changes
        }
    }

    func apply() {
        guard let proposal, work == nil, !applied else { return }
        do {
            try proposal.apply(references: references)
            applied = true
            undoable = proposal
            baseline = report
            report = nil
            problem = nil
            section = check == nil ? .changes : .tests
        } catch { problem = error.localizedDescription }
    }

    func undo() {
        guard let edit = undoable, work == nil else { return }
        do {
            try edit.undo()
            source = edit.source
            proposal = edit
            undoable = nil
            applied = false
            baseline = nil
            report = nil
            problem = nil
            section = .changes
        } catch { problem = error.localizedDescription }
    }

    /// A second edit always starts from disk. No previous diff is silently applied,
    /// and diagnostics go into the editable brief only at the user's request.
    func revise(includeFailures: Bool = false) {
        guard work == nil, let project else { return }
        do {
            if includeFailures {
                guard let report, !report.failures.isEmpty else { return }
                source = try verifyFiles()
                let failures = report.failures.prefix(5).map { $0.excerpt(in: project) }
                brief += "\n\nFailing tests\n" + failures.joined(separator: "\n")
            } else {
                let current = try source.map { try CodingSource(project: project, file: $0.file) }
                references = try references.map { try CodingSource(project: project, file: $0.file) }
                source = current
                report = nil
                if applied { undoable = nil }
            }
            proposal = nil
            applied = false
            baseline = nil
            problem = nil
            section = .brief
        } catch {
            report = nil
            baseline = nil
            // A deleted reference must not trap the user behind a locked proposal.
            // Send still verifies every file. Keep any independent Undo available.
            if !includeFailures {
                proposal = nil
                applied = false
                section = .brief
            }
            problem = error.localizedDescription
        }
    }

    func runTests() {
        guard let check, work == nil else { return }
        section = .tests
        report = nil
        begin(.tests) {
            try self.verifyFiles()
            let result = try await check.run()
            try Task.checkCancellation()
            try self.verifyFiles()
            self.report = result
        }
    }

    @discardableResult private func verifyFiles() throws -> CodingSource? {
        try references.forEach { try $0.verify() }
        if applied, let proposal { return try proposal.verifyApplied() }
        try source?.verify()
        return source
    }

    func readResult() {
        guard let report else { return }
        problem = speak(report.readout(since: baseline)) ? nil : "Finish the current recording or answer first."
    }

    func cancel() { job?.cancel() }

    private func begin(_ action: Work, operation: @MainActor @escaping () async throws -> Void) {
        guard work == nil else { return }
        work = action
        problem = nil
        job = Task {
            defer {
                work = nil
                job = nil
            }
            do {
                try Task.checkCancellation()
                try await operation()
            } catch is CancellationError {
                problem = "Stopped."
            } catch let error as AssistantError {
                problem = error.spoken(provider: provider.name)
            } catch {
                problem = error.localizedDescription
            }
        }
    }
}
