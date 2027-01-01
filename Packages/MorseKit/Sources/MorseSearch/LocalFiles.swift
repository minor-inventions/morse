import Foundation
import Observation

#if os(macOS)
    @preconcurrency import AVFoundation
#endif

/// Owned by the app, shared by Settings and local results. A model download never grants file access.
@Observable @MainActor
public final class LocalFiles {
    public enum Status: Sendable, Equatable {
        case empty, scanning(Int), embedding(Int, Int), media(Int, Int, Int), paused(Int), ready(Int), incomplete(Int),
            keywords(Int), failed
    }

    public private(set) var status: Status = .empty
    public enum ClearFailure: Sendable { case settings, deletion }
    public private(set) var clearFailure: ClearFailure?
    public var enabled: Bool { scope.enabled ?? configured }
    public var projects: [URL] { scope.projects ?? [] }
    @ObservationIgnored public var onEnabledChange: (@MainActor (Bool) -> Void)?
    @ObservationIgnored public var onEncoderChange: (@MainActor (Bool) -> Void)?
    /// An explicit switch with no file sources is the saved apps-only choice.
    public var hasSetup: Bool { configured || scope.enabled != nil }
    public func canResume(hasModel: Bool) -> Bool { configured || (hasSetup && hasModel) }
    public var configured: Bool { !scope.isEmpty }
    public var includesPhotos: Bool { scope.photos == true }
    public private(set) var needsPhotoAccess = false
    public private(set) var photoRevision = 0
    public var folders: [URL] { scope.folders }
    public var exclusions: [URL] { scope.exclusions }
    public var paused: Bool { scope.paused }
    public var semantic: Bool { encoder != nil }
    public private(set) var revision = 0
    public private(set) var resultsRevision = 0
    private var nextResultsUpdate = ContinuousClock.now
    public private(set) var invalidFolder = false
    public private(set) var monitoring = false
    private var observeChanges = false
    private var pending: Set<URL> = []
    private var pendingPhotos = false
    private let photos: (any PhotoLibrary)?
    private var photoWatcher: AnyObject?
    private var accessRequest: Task<Void, Never>?
    #if os(macOS)
        private var watcher: FolderEvents?
    #endif

    private let store: FileIndex
    private let settings: URL
    private var scope: FileScope
    private var encoder: FileEncoder?
    private var work: Task<Void, Never>?

    /// Saves inside a project scan only their folder. Once saves pause, and at most once per `apart`,
    /// the whole project is scanned in case macOS missed an event. Steady saves can't postpone it
    /// past `apart`. The clock runs during sleep, so an overdue check starts on wake.
    @ObservationIgnored var recheckDelay = (quiet: Duration.seconds(120), apart: Duration.seconds(3600))
    @ObservationIgnored private(set) var recheck: (task: Task<Void, Never>, due: ContinuousClock.Instant)?
    @ObservationIgnored private var recheckNeeded: ContinuousClock.Instant?
    @ObservationIgnored private var lastRecheck: ContinuousClock.Instant?

    public convenience init(directory: URL) {
        #if os(macOS)
            self.init(directory: directory, photos: SystemPhotos())
        #else
            self.init(directory: directory, photos: nil)
        #endif
    }

    init(directory: URL, photos: (any PhotoLibrary)?) {
        self.photos = photos
        settings = directory.appending(path: "Folders.plist")
        store = FileIndex(directory: directory, photos: photos)
        if let data = try? Data(contentsOf: settings),
            let saved = try? PropertyListDecoder().decode(FileScope.self, from: data)
        {
            scope = saved
            needsPhotoAccess = enabled && saved.photos == true && photos?.authorized != true
            if saved.paused || saved.isEmpty { refresh() }
        } else {
            scope = FileScope()
        }
    }

    /// Off retains the database and selections. Pause still allows searches.
    @discardableResult
    public func setEnabled(_ enabled: Bool) -> Bool {
        guard self.enabled != enabled else { return true }
        var next = scope
        next.enabled = enabled
        change(next)
        return self.enabled == enabled
    }

    public func useEncoder(_ encoder: FileEncoder?) {
        guard encoder == nil || !Task.isCancelled else { return }
        self.encoder = encoder
        onEncoderChange?(encoder != nil)
        if enabled && configured && !paused { refresh() }
    }

    @discardableResult
    public func start(_ setup: FileSetup) -> Bool {
        guard !configured, let next = setup.selection() else { invalidFolder = true; return false }
        change(next)
        return configured
    }

    public func add(_ url: URL, excluding: Bool = false) {
        invalidFolder = false
        guard let folder = FileScope.folder(url) else { invalidFolder = true; return }
        var next = scope
        if excluding {
            guard scope.allows(folder), !folders.contains(where: { FileScope.contains(folder, $0) }) else {
                invalidFolder = true
                return
            }
            next.exclusions.removeAll { FileScope.contains(folder, $0) }
            next.exclusions.append(folder)
        } else {
            guard !scope.exclusions.contains(where: { FileScope.contains($0, folder) }) else {
                invalidFolder = true
                return
            }
            if scope.allows(folder) { return }
            next.folders.removeAll { FileScope.contains(folder, $0) }
            next.folders.append(folder)
            if FileTree.isProject(folder) { next.projects = projects + [folder] }
        }
        change(next)
    }

    public func remove(_ url: URL, keepApps: Bool = false) {
        var next = scope
        next.folders.removeAll { $0 == url }
        next.exclusions.removeAll { FileScope.contains(url, $0) }
        updateSources(next, keepApps: keepApps)
    }

    public func includePhotos(_ enabled: Bool, keepApps: Bool = false) {
        guard includesPhotos != enabled else { return }
        var next = scope
        next.photos = enabled
        updateSources(next, keepApps: keepApps)
    }

    private func updateSources(_ next: FileScope, keepApps: Bool) {
        // Only Clear forgets setup. No locations means apps only, or off without the model.
        change(next.isEmpty ? FileScope(enabled: enabled && keepApps) : next)
    }

    public func recheckPhotoAccess() {
        guard enabled, includesPhotos, accessRequest == nil, let photos else { return }
        let denied = !photos.authorized
        guard needsPhotoAccess != denied else { return }
        needsPhotoAccess = denied
        photoRevision += 1
        watch()
        refresh()
    }

    /// Other indexes would be rebuilt on launch if search were still enabled on disk.
    public func clear(also remove: () throws -> Void = {}) {
        guard change(FileScope()) else { clearFailure = .settings; return }
        do {
            try remove()
            clearFailure = nil
        } catch { clearFailure = .deletion }
    }

    public func togglePause() {
        var next = scope
        next.paused.toggle()
        change(next)
    }

    @discardableResult
    private func change(_ selection: FileScope) -> Bool {
        var next = selection
        let wasEnabled = enabled
        next.projects?.removeAll { !selection.folders.contains($0) }
        guard next.bindVolumes() else { invalidFolder = true; return false }
        invalidFolder = false
        do {
            let manager = FileManager.default
            try manager.createDirectory(
                at: settings.deletingLastPathComponent(), withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700])
            // Persist an empty scope too, so quitting mid-clear retries deletion at the next launch.
            try PropertyListEncoder().encode(next).write(to: settings, options: .atomic)
            let request = next.photos == true && !includesPhotos
            scope = next
            needsPhotoAccess = enabled && includesPhotos && accessRequest == nil && photos?.authorized != true
            if request, needsPhotoAccess, let photos {
                needsPhotoAccess = false
                accessRequest = Task {
                    if enabled && includesPhotos { await photos.requestAccess() }
                    accessRequest = nil
                    guard enabled, includesPhotos else { return }
                    needsPhotoAccess = !photos.authorized
                    watch()
                    if photos.authorized { refresh() }
                }
            }
            revision += 1
            if wasEnabled != enabled { onEnabledChange?(enabled) }
            watch()
            refresh()
            return true
        } catch {
            status = .failed
            return false
        }
    }

    public func startWatching() {
        observeChanges = true
        watch()
    }

    private func watch() {
        photoWatcher = nil
        if enabled && observeChanges && includesPhotos && !paused, let photos, photos.authorized {
            let generation = revision
            photoWatcher = photos.observe { [weak self] in
                Task { @MainActor in
                    guard let self, generation == self.revision else { return }
                    self.photosChanged()
                }
            }
        }
        monitoring = folders.isEmpty && photoWatcher != nil
        #if os(macOS)
            watcher = nil
            guard enabled, observeChanges, !paused, !folders.isEmpty else { return }
            let generation = revision
            let local = folders.filter(scope.onSelectedVolume)
            guard !local.isEmpty else { return }
            watcher = FolderEvents(local) { [weak self] paths in
                Task { @MainActor in
                    guard let self, generation == self.revision else { return }
                    self.changed(paths)
                }
            }
            monitoring = watcher != nil && local.count == folders.count
        #endif
    }

    func photosChanged() {
        guard enabled, includesPhotos else { return }
        recheckPhotoAccess()
        photoRevision += 1
        guard !paused, !needsPhotoAccess else { return }
        if work != nil { pendingPhotos = true } else { schedule(events: [], photosOnly: true) }
    }

    func changed(_ paths: [URL]?) {
        guard enabled, !paused, !folders.isEmpty else { return }
        let changes = (paths ?? folders).filter { path in
            scope.allows(path) && !path.pathComponents.contains(where: FileScope.skip)
        }
        pending.formUnion(changes)
        if pending.count > 128 { pending = Set(folders) }
        if work == nil, !pending.isEmpty { schedule(events: pending) }
    }

    public func refresh() { schedule(events: []) }

    private func schedule(events: Set<URL>, photosOnly: Bool = false) {
        pendingPhotos = false
        pending.removeAll()
        recheck?.task.cancel()
        recheck = nil
        let prior = work
        prior?.cancel()
        // Keep the predecessor chain intact even during a rapid off/on or clear.
        let stopping = !enabled && configured
        status = stopping ? .empty : paused ? .paused(0) : .scanning(0)
        work = Task(priority: .utility) { [scope, store, encoder, weak self] in
            await prior?.value
            guard !Task.isCancelled else { return }
            if stopping { self?.work = nil; return }
            do {
                try await store.scan(
                    scope, encoder: encoder, events: events, photosOnly: photosOnly,
                    changes: { [weak self] in await self?.takePending() ?? [] },
                    report: { [weak self] in await self?.report($0) })
            } catch {
                self?.report(.failed)
            }
            guard let self, !Task.isCancelled else { return }
            self.work = nil
            if self.pendingPhotos {
                self.schedule(events: [], photosOnly: self.pending.isEmpty)
            } else if !self.pending.isEmpty {
                self.schedule(events: self.pending)
            } else {
                await self.scheduleRecheck()
            }
        }
    }

    /// A cancelled scan must leave new changes for the one replacing it.
    private func takePending() -> Set<URL> {
        guard !Task.isCancelled else { return [] }
        defer { pending.removeAll() }
        return pending
    }

    private func scheduleRecheck() async {
        let projects = await store.unchecked
        guard !Task.isCancelled, work == nil, enabled, !paused else { return }
        guard !projects.isEmpty else { recheckNeeded = nil; return }
        let now = ContinuousClock.now
        let needed = recheckNeeded ?? now
        recheckNeeded = needed
        var due = min(now + recheckDelay.quiet, needed + recheckDelay.apart)
        if let lastRecheck { due = max(due, lastRecheck + recheckDelay.apart) }
        let task = Task(priority: .utility) { [weak self] in
            try? await Task.sleep(until: due, clock: .continuous)
            guard !Task.isCancelled, let self, self.work == nil else { return }
            self.lastRecheck = .now
            self.recheckNeeded = nil
            self.schedule(events: projects)
        }
        recheck = (task, due)
    }

    private func report(_ update: Status) {
        guard !Task.isCancelled else { return }
        // Publish committed keywords before waiting for MLX. Coalesce progress within each phase.
        let now = ContinuousClock.now
        switch (status, update) {
        case (.scanning, .scanning), (.embedding, .embedding), (.media, .media):
            if now >= nextResultsUpdate { resultsRevision += 1 }
        default: resultsRevision += 1
        }
        if now >= nextResultsUpdate { nextResultsUpdate = now.advanced(by: .seconds(2)) }
        status = update
    }

    public func refreshIfIdle() {
        guard enabled, configured, !paused else { return }
        switch status {
        case .scanning, .embedding, .media: break
        default: refresh()
        }
    }

    public func search(_ query: String, byMeaning: Bool = true) async throws -> [FileItem] {
        recheckPhotoAccess()
        guard enabled, configured else { return [] }
        let start = revision
        let generation = photoRevision
        let items = try await store.search(query, scope: scope, encoder: byMeaning ? encoder : nil)
        try Task.checkCancellation()
        guard revision == start, generation == photoRevision else { return [] }
        return items
    }

    public func canReveal(_ item: FileItem) -> Bool {
        enabled && !item.isPhoto && scope.valid(item.url) && FileTree.attributes(item.url) != nil
    }

    public func photoLink(_ item: FileItem) async -> URL? {
        guard enabled, includesPhotos, item.isPhoto, let photos, photos.authorized else { return nil }
        let start = revision
        let generation = photoRevision
        let link = await photos.link(item)
        guard start == revision, generation == photoRevision, photos.authorized, !Task.isCancelled else { return nil }
        return link
    }

    #if os(macOS)
        /// Resolve the authorized source again at click time. Playback never starts during indexing.
        public func player(for item: FileItem) async -> AVPlayer? {
            guard enabled else { return nil }
            let start = revision
            let generation = photoRevision
            guard let media = await LocalMedia.load(item, scope: scope, photos: photos),
                start == revision, !Task.isCancelled
            else { return nil }
            let player = AVPlayer(playerItem: AVPlayerItem(asset: media.asset))
            let time = CMTime(value: Int64(item.moment?.seconds ?? 0), timescale: 1)
            guard await player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero),
                start == revision, !Task.isCancelled,
                !item.isPhoto || (generation == photoRevision && photos?.authorized == true)
            else { return nil }
            return player
        }
    #endif

    public func thumbnail(_ item: FileItem) async -> FileImage? {
        guard enabled else { return nil }
        let start = revision
        let preview: FileImage?
        if item.isPhoto {
            guard includesPhotos, let photos, photos.authorized else { return nil }
            let generation = photoRevision
            preview = await photos.image(item, maxSide: 128)
            guard generation == photoRevision, photos.authorized else { return nil }
        } else {
            preview = await FileImage.read(item, in: scope, maxSide: 128)
        }
        guard revision == start, !Task.isCancelled else { return nil }
        return preview
    }

    func wait() async {
        await accessRequest?.value
        while let work { await work.value }
    }
}
