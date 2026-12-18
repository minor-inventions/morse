#if DEBUG
    import AppKit
    import MorseCore
    import MorseShell
    import os

    /// Debug builds only: `MORSE_SNAPSHOT_FILM=1` (or `=only`, to skip the stills) plays
    /// each pill transition on the real panel and grabs it 60 times a second, for the
    /// videos in a PR (`scripts/pill-film.sh` stitches them). Made-up states and voice
    /// levels: the mic stays off. Each scene is filmed at full speed and, for the ones
    /// worth a close look, four times slower. Window capture needs no Screen Recording
    /// permission for the app's own windows.
    @MainActor
    struct PillFilm {
        let model: AppModel
        let folder: URL
        private let log = Log.make("snapshots")

        enum Step {
            case show(Pill)
            case openChat
            case closeChat(Pill)
            /// Hold identical levels for a pixel comparison across input routes.
            case sample(Pill)
            /// The paste landed: the next idle keeps the bright mark a moment.
            case land
            case hover(Bool)
            /// Wait this many seconds (at full speed), talking if the bars are up.
            case wait(Double)
        }

        struct Scene {
            let name: String
            let steps: [Step]
            var slow = false
            var reduceMotion = false
        }

        static let scenes: [Scene] = [
            Scene(
                name: "chat",
                steps: [
                    .wait(0.2), .openChat, .wait(0.95), .closeChat(.idle), .wait(0.7),
                    .hover(true), .wait(0.3), .openChat, .hover(false), .wait(0.7), .closeChat(.idle), .wait(0.65),
                    .hover(true), .wait(0.07), .openChat, .hover(false), .wait(0.12),
                    .closeChat(.idle), .wait(0.1), .openChat, .wait(0.6),
                    .closeChat(.assistant(.working("Finding notes"))), .wait(0.7),
                    .openChat, .wait(0.7), .closeChat(.idle), .wait(0.7),
                ]),
            Scene(
                name: "chat-reduced",
                steps: [
                    .wait(0.2), .hover(true), .wait(0.3), .openChat, .hover(false),
                    .wait(0.6), .closeChat(.idle), .wait(0.35),
                ], reduceMotion: true),
            Scene(
                name: "copied",
                steps: [
                    .show(.working), .wait(0.45), .show(.copied("Let’s meet at ten tomorrow.")), .wait(1.5),
                    .show(
                        .copied(
                            "I’ll send the revised draft after lunch. Can you check the numbers "
                                + "before we send it to the rest of the team?")),
                    .wait(1.5), .show(.copied("Yes.")), .wait(1),
                    .show(.copied(String(repeating: "Please send the notes after lunch. ", count: 9))),
                    .wait(1), .show(.idle), .wait(0.5),
                ]),
            Scene(
                name: "companion",
                steps: [
                    .wait(0.4), .show(.listening), .wait(1), .show(.working), .wait(1.2),
                    .land, .show(.idle), .wait(1),
                    .show(.assistant(.listening("Find my notes"))), .wait(1),
                    .show(.assistant(.working("Looking for notes"))), .wait(1.2),
                    .show(.assistant(.saying(step: "Opening Notes", words: "I found your notes.", speaking: true))),
                    .wait(1.2), .show(.idle), .wait(0.5),
                ]),
            Scene(
                name: "voice-cues",
                steps: [
                    .sample(.listening), .sample(.handsFree),
                ]),
            Scene(
                name: "hold-to-talk",
                steps: [
                    .wait(0.5), .show(.listening), .wait(1.6), .show(.working), .wait(0.5), .land, .show(.idle),
                    .wait(1.2),
                ], slow: true),
            Scene(
                name: "tap-hands-free",
                steps: [
                    .wait(0.5), .show(.listening), .wait(0.15), .show(.handsFree), .wait(1.8), .show(.working),
                    .wait(0.4), .show(.cleaning("Claude")), .wait(1.0), .land, .show(.idle), .wait(1.2),
                ], slow: true),
            Scene(name: "esc-cancel", steps: [.wait(0.5), .show(.listening), .wait(1.2), .show(.idle), .wait(0.8)]),
            Scene(
                name: "nothing-heard",
                steps: [
                    .wait(0.5), .show(.listening), .wait(0.8), .show(.working), .wait(0.4), .show(.idle), .wait(0.8),
                ]
            ),
            Scene(
                name: "error",
                steps: [
                    .wait(0.5), .show(.listening), .wait(1.0), .show(.working), .wait(0.4),
                    .show(.problem(.noSound)), .wait(1.6), .show(.idle), .wait(0.8),
                ], slow: true),
            Scene(
                name: "error-at-launch",
                steps: [
                    .wait(0.5), .show(.problem(.keyNeedsAccessibility("Left ⌥"))), .wait(1.6), .show(.idle),
                    .wait(0.8),
                ]),
            Scene(
                name: "rapid-taps",
                steps: [
                    .wait(0.4), .show(.listening), .wait(0.08), .show(.handsFree), .wait(0.12), .show(.working),
                    .wait(0.1), .show(.idle), .wait(0.08), .show(.listening), .wait(0.06), .show(.handsFree),
                    .wait(0.1), .show(.idle), .wait(0.07), .show(.listening), .wait(0.09), .show(.handsFree),
                    .wait(1.2), .show(.working), .wait(0.4), .land, .show(.idle), .wait(1.0),
                ]),
            Scene(name: "hover", steps: [.wait(0.5), .hover(true), .wait(1.0), .hover(false), .wait(0.8)]),
            Scene(
                name: "secure-input",
                steps: [
                    .wait(0.5), .show(.locked("1Password")), .wait(0.8), .hover(true), .wait(1.4), .hover(false),
                    .wait(0.6), .show(.idle), .wait(0.6),
                ]),
            Scene(
                name: "first-run",
                steps: [.wait(0.4), .show(.download(.downloading(0.05)))]
                    + (1...12).flatMap { [.wait(0.12), .show(.download(.downloading(0.05 + Double($0) * 0.08)))] }
                    + [
                        .wait(0.3), .show(.download(.preparing)), .wait(1.0), .show(.hint("⌥Space")), .wait(1.2),
                        .show(.listening), .wait(1.0), .show(.working), .wait(0.4), .land, .show(.idle), .wait(1.0),
                    ]),
            Scene(
                name: "reduce-motion",
                steps: [
                    .wait(0.5), .show(.listening), .wait(0.15), .show(.handsFree), .wait(1.2), .show(.working),
                    .wait(0.4), .land, .show(.idle), .wait(1.0), .show(.problem(.noSound)), .wait(1.2),
                    .show(.idle), .wait(0.6),
                ], reduceMotion: true),
        ]

        func run() async {
            let pill = model.pill
            let selected = ProcessInfo.processInfo.environment["MORSE_SNAPSHOT_SCENE"]
            for scene in Self.scenes where selected == nil || scene.name == selected {
                for slowdown in scene.slow ? [1.0, 4.0] : [1.0] {
                    let name = scene.name + (slowdown > 1 ? "-slow" : "")
                    PillPanel.slowdown = slowdown
                    pill.reduceOverride = scene.reduceMotion
                    _ = model.snapshotPill(.idle, level: 0)
                    try? await Task.sleep(for: .milliseconds(500))
                    await film(scene.steps, slowdown: slowdown, into: folder.appendingPathComponent(name))
                }
            }
            PillPanel.slowdown = 1
            pill.reduceOverride = nil
            pill.hover(false)
            model.snapshotPillDone()
        }

        private func film(_ steps: [Step], slowdown: Double, into folder: URL) async {
            let pill = model.pill
            // The whole panel, in the window server's top-left coordinates: with no rect it
            // crops to what's drawn, and every frame would be a different size.
            let frame = pill.window.frame
            let top = NSScreen.screens.first?.frame.maxY ?? frame.maxY
            let rect = CGRect(x: frame.minX, y: top - frame.maxY, width: frame.width, height: frame.height)
            let reel = Reel(window: CGWindowID(pill.window.windowNumber), rect: rect)
            reel.start()
            // A made-up voice: syllables rising and falling, 20 levels a second.
            var tick = 0
            for step in steps {
                switch step {
                case .show(let shown): pill.show(shown)
                case .openChat:
                    pill.showsChat = true
                    pill.chat = Chat.turns(history: AppModel.stageChat.entries, live: nil)
                    pill.show(.chat(.ready))
                case .closeChat(let destination):
                    pill.showsChat = false
                    pill.show(destination)
                case .sample(let shown):
                    _ = model.snapshotPill(shown, level: 0.9)
                    try? await Task.sleep(for: .milliseconds(800))
                case .land: pill.landed()
                case .hover(let on): pill.hover(on)
                case .wait(let seconds):
                    let end = ContinuousClock.now + .seconds(seconds * slowdown)
                    while ContinuousClock.now < end {
                        tick += 1
                        let syllable = abs(sin(Double(tick) * 0.9)) * (0.55 + 0.45 * abs(sin(Double(tick) * 0.23)))
                        pill.level(tick % 11 < 2 ? 0.05 : syllable)
                        try? await Task.sleep(for: .seconds(0.05 * slowdown))
                    }
                }
            }
            let frames = reel.stop()
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                var list = "ffconcat version 1.0\n"
                for (index, frame) in frames.enumerated() {
                    let file = String(format: "frame-%05d.png", index)
                    let data = NSBitmapImageRep(cgImage: frame.image).representation(using: .png, properties: [:])
                    try data?.write(to: folder.appendingPathComponent(file))
                    let next = index + 1 < frames.count ? frames[index + 1].at : frame.at + 1.0 / 60
                    list += "file \(file)\nduration \(String(format: "%.4f", next - frame.at))\n"
                }
                try list.write(to: folder.appendingPathComponent("frames.txt"), atomically: true, encoding: .utf8)
                log.notice("film: \(frames.count) frames in \(folder.lastPathComponent, privacy: .public)")
            } catch {
                log.error("film: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// Grabs one window 60 times a second off the main thread, so filming doesn't slow
    /// the animation it films.
    private final class Reel: @unchecked Sendable {
        // @unchecked: `frames` and `timer` are only touched while holding `lock`.
        struct Frame {
            let at: Double
            let image: CGImage
        }

        private let window: CGWindowID
        private let rect: CGRect
        private let lock = NSLock()
        private var frames: [Frame] = []
        private var timer: DispatchSourceTimer?
        private let queue = DispatchQueue(label: "fyi.savi.morse.film", qos: .userInteractive)

        init(window: CGWindowID, rect: CGRect) {
            self.window = window
            self.rect = rect
        }

        func start() {
            typealias CreateImage =
                @convention(c) (CGRect, CGWindowListOption, CGWindowID, CGWindowImageOption) -> Unmanaged<CGImage>?
            guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else {
                return
            }
            let create = unsafeBitCast(symbol, to: CreateImage.self)
            let window = window
            let rect = rect
            let started = ProcessInfo.processInfo.systemUptime
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now(), repeating: .milliseconds(16), leeway: .milliseconds(1))
            timer.setEventHandler { [weak self] in
                guard
                    let image = create(rect, .optionIncludingWindow, window, [.bestResolution])?
                        .takeRetainedValue()
                else { return }
                let at = ProcessInfo.processInfo.systemUptime - started
                guard let self else { return }
                lock.withLock { frames.append(Frame(at: at, image: image)) }
            }
            lock.withLock { self.timer = timer }
            timer.resume()
        }

        func stop() -> [Frame] {
            lock.withLock {
                timer?.cancel()
                timer = nil
                return frames
            }
        }
    }
#endif
