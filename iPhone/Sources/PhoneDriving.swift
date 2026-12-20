@preconcurrency import BackgroundTasks
import UIKit

/// PhoneHands on a real phone. Turns automation on when the first app opens, and off in stop().
@MainActor final class PhoneDriving: PhoneHands {
    enum Event {
        /// About to leave Morse for another app.
        case leaving
        /// What it's doing now, in a few words.
        case step(String)
        /// Waiting for the user to answer something iOS is showing.
        case blocked(String)
        case confirm(String), ask(String), expired
    }

    private let driver = PhoneDriver()
    private let queue = DispatchQueue(label: "fyi.savi.morse.phone.driver", qos: .userInitiated)
    /// The user's answer. Nil means no, or stop.
    private let report: (Event) async -> String?
    private var time: BackgroundTime?
    /// The app in use, for messages.
    private var name = "the app"
    private var size = CGSize.zero
    private(set) var started = false
    /// Why iOS ended the run, if it did.
    private(set) var expired: String?

    init(report: @escaping (Event) async -> String?) { self.report = report }

    private func call<Value: Sendable>(_ work: @escaping @Sendable (PhoneDriver) -> Value) async -> Value {
        time?.advance()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { [driver] done in
                queue.async { done.resume(returning: work(driver)) }
            }
        } onCancel: { [driver] in
            driver.cancel()
        }
    }

    /// Does one thing in the app. If iOS is asking something on top of it, waits a minute for the user to answer.
    private func waitOut(_ work: @escaping @Sendable (PhoneDriver) -> PhoneResult) async throws -> PhoneResult {
        var result = await call(work)
        for _ in 0..<7 where result == .prompt {
            try Task.checkCancellation()
            _ = await report(.blocked("Answer iOS to go on in \(name)"))
            result = await call(work)
        }
        return result
    }

    /// A touch. If another app is in front by now, the next look tells whether Morse's last touch opened it.
    private func act(_ work: @escaping @Sendable (PhoneDriver) -> PhoneResult) async throws {
        let result = try await waitOut(work)
        if result == .left { throw PhoneFailure.missing }
        try check(result)
    }

    private func say(_ step: String) async {
        time?.show(step)
        _ = await report(.step(step))
    }

    private func check(_ result: PhoneResult) throws {
        let reason: String
        try Task.checkCancellation()
        switch result {
        case .done: return
        case .missing: throw PhoneFailure.missing
        case .hidden: throw PhoneFailure.hidden
        case .uncertain: throw PhoneFailure.uncertain
        case .changedApp: reason = "Another app opened, so Morse stopped."
        case .left: reason = "You left \(name), so Morse stopped."
        case .prompt: reason = "iOS is asking you something in \(name). Answer it, then ask Morse again."
        case .launchFailed: reason = "Couldn’t bring \(name) to the front. Check that it’s installed."
        case .unreadable: reason = "Couldn’t read what’s on screen in \(name)."
        case .imageUnavailable: reason = "Can’t load the developer image. Reconnect this iPhone to Xcode to prepare it."
        case .sessionUnavailable: reason = "Lost the automation session. Close and reopen Morse."
        case .sessionTimeout: reason = "iOS didn’t start the automation session in time. Try again."
        case .unsupported: reason = "This iOS version doesn’t expose the required automation controls."
        case .noCleanup: reason = "Morse couldn’t find a way to stop automation, so it didn’t start."
        case .denied: reason = "iOS didn’t allow automation. Check UI Automation in Developer settings."
        case .reopenFailed: reason = "Close and reopen Morse to start a fresh session."
        case .cleanupFailed: reason = "Morse couldn’t confirm automation stopped. Close Morse and check the phone."
        @unknown default: reason = "Something went wrong. Check \(name) before trying again."
        }
        throw PhoneFailure.stopped(reason)
    }

    private func start() async throws {
        started = true
        time = BackgroundTime { [weak self] reason in
            self?.expired = reason
            Task { _ = await self?.report(.expired) }
        }
        // iOS can be slow to answer the first time. Nothing has been touched, so it's safe to ask again.
        var result = await call { $0.start() }
        for _ in 0..<2 where result == .sessionTimeout { result = await call { $0.start() } }
        try check(result)
        if driver.staysAwake { time?.unlimited = true } else { await time?.extend() }
    }

    func open(_ name: String) async throws {
        guard await report(.leaving) != nil else { throw CancellationError() }
        self.name = name
        await say("Opening \(name)")
        if !started { try await start() }
        try Task.checkCancellation()
        var result = PhoneResult.launchFailed
        if let app = PhoneApp.named(name) { result = await call { $0.open(app.bundleID) } }
        try Task.checkCancellation()
        if result == .launchFailed { result = await call { $0.find(name) } }
        guard [.missing, .hidden, .launchFailed].contains(result) else { return try check(result) }
        await comeForward()
        let stage = driver.stage.map { " (stopped while \($0))" } ?? ""
        throw result == .launchFailed ? PhoneFailure.refused("it didn’t open in time\(stage)") : .missing
    }

    func look() async throws -> [PhoneNode] {
        func checkApp() throws {
            if let app = PhoneApp.offLimits.first(where: { $0.bundleID == driver.bundleID }) {
                throw PhoneFailure.stopped("\(app.name) opened. Only you use that app, so Morse stopped.")
            }
        }
        try checkApp()
        // Runs on the driver's queue, and is read after it finishes.
        nonisolated(unsafe) var items: [PhoneItem]?
        let read: @Sendable (PhoneDriver) -> PhoneResult = { driver in
            var result = PhoneResult.unreadable
            items = driver.look(&result)
            return result
        }
        var result = try await waitOut(read)
        if result == .changedApp, let id = driver.bundleID {
            try checkApp()
            let next = PhoneApp.all.first { $0.bundleID == id }?.name ?? id
            guard try await confirm("Continue in \(next) and share its screen with ChatGPT?") else {
                throw PhoneFailure.stopped("Stopped.")
            }
            result = try await waitOut(read)
        }
        try check(result)
        if let label = items?.first?.label, !label.isEmpty { name = label }
        size = items?.first?.frame.size ?? .zero
        return (items ?? []).map { item in
            PhoneNode(
                type: Int(item.type), label: item.label, value: item.value, hint: item.hint,
                identifier: item.identifier, x: item.frame.minX, y: item.frame.minY, width: item.frame.width,
                height: item.frame.height, enabled: item.enabled, selected: item.selected, focused: item.focused,
                parent: item.parent < 0 ? nil : item.parent)
        }
    }

    /// Does something to one item, found again by what it was when Morse last looked.
    private func touch(
        _ item: PhoneScreen.Item, _ step: String, _ work: @escaping @Sendable (PhoneDriver, PhoneItem) -> PhoneResult
    ) async throws {
        await say(step)
        let node = item.node
        let target = PhoneItem(
            type: UInt(node.type), label: node.label, hint: node.hint, identifier: node.identifier,
            frame: CGRect(x: node.x, y: node.y, width: node.width, height: node.height))
        try await act { work($0, target) }
    }

    private static func name(_ item: PhoneScreen.Item) -> String {
        item.label.isEmpty ? "a \(item.kind)" : "“\(item.label)”"
    }

    func tap(_ item: PhoneScreen.Item) async throws {
        try await touch(item, "Tapping \(Self.name(item))") { $0.tap($1) }
    }
    func hold(_ item: PhoneScreen.Item) async throws {
        try await touch(item, "Holding \(Self.name(item))") { $0.hold($1) }
    }
    func swipe(_ item: PhoneScreen.Item, left: Bool) async throws {
        try await touch(item, "Swiping \(Self.name(item))") { $0.swipe($1, left: left) }
    }
    func set(_ item: PhoneScreen.Item, to value: String) async throws {
        do { try await touch(item, "Setting \(Self.name(item))") { $0.set($1, to: value) } } catch PhoneFailure
            .uncertain
        {
            guard let why = driver.problem, why.contains("possible values") else { throw PhoneFailure.uncertain }
            throw PhoneFailure.refused("Choose a value offered by the picker.")
        }
    }
    func type(_ text: String, into item: PhoneScreen.Item, replacing: Bool) async throws {
        try await touch(item, "Typing in \(Self.name(item))") { $0.type(text, into: $1, replacing: replacing) }
    }

    func tap(x: Int, y: Int) async throws {
        await say("Tapping")
        try await act { $0.tap(CGPoint(x: x, y: y)) }
    }

    func enter(in item: PhoneScreen.Item) async throws {
        try await touch(item, "Pressing Return") { $0.pressReturn(in: $1) }
    }
    func scroll(down: Bool) async throws {
        await say("Scrolling")
        try await act { $0.scrollDown(down) }
    }
    func pause(_ milliseconds: Int) async throws { try await Task.sleep(for: .milliseconds(milliseconds)) }

    func picture() async -> Data? {
        let size = size
        guard size.width > 1, size.height > 1 else { return nil }
        return await call { driver in
            guard var image = driver.picture() as? UIImage, image.size.height > 0 else { return nil }
            let turns: [Int: UIImage.Orientation] = [1: .up, 2: .down, 3: .left, 4: .right]
            if let turn = turns[driver.facing], let pixels = image.cgImage {
                image = UIImage(cgImage: pixels, scale: 1, orientation: turn)
            }
            // A spot in the picture has to be the same spot on screen.
            guard abs(image.size.width / image.size.height - size.width / size.height) < 0.02 else { return nil }
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = true
            return UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.6) { _ in
                image.draw(in: CGRect(origin: .zero, size: size))
            }
        }
    }

    /// If iOS won't bring Morse forward, its Live Activity says to check it.
    private func comeForward() async {
        guard started else { return }
        let morse = Bundle.main.bundleIdentifier ?? ""
        _ = await call { $0.open(morse) }
        for _ in 0..<40 where UIApplication.shared.applicationState != .active { try? await pause(50) }
    }

    /// Asks in Morse, then goes back to the app.
    private func visit(_ event: Event) async throws -> String? {
        let app = driver.bundleID
        await comeForward()
        guard let answer = await report(event) else { return nil }
        try Task.checkCancellation()
        if let app, app != Bundle.main.bundleIdentifier {
            try check(await call { $0.open(app) })
            try await pause(300)
        }
        return answer
    }

    func confirm(_ question: String) async throws -> Bool { try await visit(.confirm(question)) != nil }
    func ask(_ question: String) async throws -> String? { try await visit(.ask(question)) }

    /// False if iOS didn't confirm that automation is off.
    func stop() async -> Bool {
        let result = started ? await call { $0.stop() } : .done
        time?.end()
        time = nil
        return result == .done
    }
}

/// Keeps Morse running while another app is in front. iOS gives any app about 30 seconds. The testing
/// service can lift that. If it won't, a continued task lasts longer, and iOS shows it with its own stop button.
@MainActor private final class BackgroundTime {
    private var lease = UIBackgroundTaskIdentifier.invalid
    private var task: BGContinuedProcessingTask?
    private var ended = false
    private var refusal: String?
    /// The testing service is keeping Morse running.
    var unlimited = false
    private let expired: (String) -> Void

    init(expired: @escaping (String) -> Void) {
        self.expired = expired
        lease = UIApplication.shared.beginBackgroundTask(withName: "Morse command") { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.task == nil, !self.unlimited {
                    self.expired(
                        "iOS gave Morse only a short time in the background. Check how far it got.\niOS said: "
                            + (self.refusal ?? "no continued task"))
                }
                self.release()
            }
        }
    }

    /// Asks for a continued task. iOS accepts it before it starts it, and only while Morse is in front,
    /// so this waits for it to start.
    func extend() async {
        let id = "\(Bundle.main.bundleIdentifier ?? "").command.\(UUID().uuidString)"
        let known = BGTaskScheduler.shared.register(forTaskWithIdentifier: id, using: .main) { [weak self] task in
            MainActor.assumeIsolated {
                guard let self, !self.ended, let task = task as? BGContinuedProcessingTask else {
                    task.setTaskCompleted(success: true)
                    return
                }
                self.task = task
                task.progress.totalUnitCount = 400
                task.expirationHandler = { [weak self] in
                    Task { @MainActor in self?.expired("Stopped before it finished. Check how far it got.") }
                }
            }
        }
        guard known else {
            refusal = "not registered"
            return
        }
        let request = BGContinuedProcessingTaskRequest(
            identifier: id, title: "Morse", subtitle: "Working on your command")
        request.strategy = .fail
        do {
            if #available(iOS 27, *) {
                try await BGTaskScheduler.shared.submitTaskRequest(request)
            } else {
                try BGTaskScheduler.shared.submit(request)
            }
        } catch { refusal = error.localizedDescription }
        for _ in 0..<40 where task == nil && refusal == nil { try? await Task.sleep(for: .milliseconds(50)) }
    }

    func show(_ step: String) { task?.updateTitle("Morse", subtitle: step) }

    /// iOS ends a continued task that doesn't report progress.
    func advance() {
        guard let progress = task?.progress, progress.completedUnitCount < progress.totalUnitCount - 1 else { return }
        progress.completedUnitCount += 1
    }

    func end() {
        ended = true
        task?.setTaskCompleted(success: true)
        task = nil
        release()
    }

    private func release() {
        if lease != .invalid { UIApplication.shared.endBackgroundTask(lease) }
        lease = .invalid
    }
}
