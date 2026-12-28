#if DEBUG
    import AppKit

    /// Still frames of the lit window, the companion's states and Drive's takeover over a sample
    /// desktop, for `just snapshots` and design review. The real overlay draws every frame: the
    /// sample desktop and its two windows are the only things made up.
    extension WorkOverlay {
        public enum Backdrop: String, CaseIterable, Sendable { case light, dark, busy }

        /// Each scene, named, in each backdrop: plus Increase Contrast's solid look on light.
        public static func stills(scale: CGFloat = 2) -> [(name: String, image: CGImage)] {
            var shots: [(String, CGImage)] = []
            for backdrop in Backdrop.allCases {
                for scene in Scene.allCases {
                    if let image = still(scene, backdrop: backdrop, plain: false, scale: scale) {
                        shots.append(("do-\(scene.rawValue)-\(backdrop.rawValue)", image))
                    }
                }
            }
            for scene in [Scene.click, .drive, .peek] {
                if let image = still(scene, backdrop: .light, plain: true, scale: scale) {
                    shots.append(("do-\(scene.rawValue)-contrast", image))
                }
            }
            for backdrop in [Backdrop.light, .dark] {
                if let image = states(backdrop, scale: scale) {
                    shots.append(("do-states-\(backdrop.rawValue)", image))
                }
            }
            return shots
        }

        enum Scene: String, CaseIterable { case click, type, wait, covered, peek, drive }

        static let desk = CGSize(width: 960, height: 600)
        /// The sample windows, in Accessibility's points (top-left origin), as the mockup placed them.
        static let mail = CGRect(x: 380, y: 96, width: 548, height: 404)
        static let notes = CGRect(x: 28, y: 56, width: 400, height: 420)
        /// The user's window, pulled over Mail: the peek's scene.
        static let wideNotes = CGRect(x: 300, y: 60, width: 600, height: 470)
        static let reply = CGRect(x: 760, y: 104, width: 52, height: 22)
        static let field = CGRect(x: 560, y: 360, width: 356, height: 64)
        static let send = CGRect(x: 852, y: 466, width: 60, height: 24)

        static func still(_ scene: Scene, backdrop: Backdrop, plain: Bool, scale: CGFloat) -> CGImage? {
            let root = CALayer()
            root.frame = CGRect(origin: .zero, size: desk)
            root.addSublayer(Self.backdrop(backdrop))
            let dark = backdrop == .dark
            let mailWindow = window(mail, title: "Inbox", dark: dark, mail: true)
            let notesFrame = scene == .peek ? wideNotes : notes
            let notesWindow = window(notesFrame, title: "Launch checklist", dark: dark, mail: false)
            let notesFront = scene == .covered || scene == .peek
            for layer in notesFront ? [mailWindow, notesWindow] : [notesWindow, mailWindow] { root.addSublayer(layer) }
            let overlay = CALayer()
            overlay.frame = root.bounds
            root.addSublayer(overlay)
            let display = Display(frame: CGRect(origin: .zero, size: desk), scale: scale)
            let mailEntry = WindowList.Entry(id: 1, pid: 1, frame: mail)
            let notesEntry = WindowList.Entry(id: 2, pid: 2, frame: notesFrame)
            let list = notesFront ? [notesEntry, mailEntry] : [mailEntry, notesEntry]
            let work = WorkOverlay(windows: { list }, displays: { [display] }, every: .seconds(60))
            work.hosts = { _ in overlay }
            work.reduceMotion = { true }
            work.plainLook = { plain }
            // The peek shows the sample Mail window, drawn alone, as the capture would.
            let picture = Self.picture(of: window(mail, title: "Inbox", dark: dark, mail: true), scale: scale)
            work.appName = { _ in "Mail" }
            work.peekSource = { _, _, _, show in
                if let picture { show(PeekFrame(picture)) }
                return nil
            }
            let others = [reply, field, send]
            work.begin(scene == .drive ? .drive : .background)
            switch scene {
            case .click, .covered, .peek, .drive:
                work.act(
                    Step(
                        .click, point: CGPoint(x: reply.midX, y: reply.midY), control: reply, pid: 1, window: mail,
                        others: others))
            case .type:
                work.act(
                    Step(
                        .type, caret: CGRect(x: 703, y: 370, width: 1, height: 16), pid: 1, window: mail, others: others
                    ))
            case .wait:
                work.act(
                    Step(
                        .click, point: CGPoint(x: send.midX, y: send.midY), control: send, pid: 1, window: mail,
                        others: others))
                work.waiting()
            }
            // A few refreshes: the peek opens once the window has stayed hidden.
            for _ in 0..<PeekArea.openAfter { work.refresh() }
            if scene == .click || scene == .covered || scene == .drive, let host = work.lit?.cursorHost,
                let local = work.lit?.cursor.plan?.tip
            {
                let ring = CompanionCursor.ring(at: local, style: work.style, scale: scale)
                ring.setAffineTransform(CGAffineTransform(scaleX: 0.75, y: 0.75))
                ring.opacity = 0.85
                host.addSublayer(ring)
            }
            settle(root)
            defer { work.clear() }
            return render(root, scale: scale)
        }

        /// The companion's faces up close: moving, clicking, typing, waiting, done.
        static func states(_ backdrop: Backdrop, scale: CGFloat) -> CGImage? {
            let tile = CGSize(width: 150, height: 110)
            let root = CALayer()
            root.frame = CGRect(x: 0, y: 0, width: tile.width * 5 + 16 * 6, height: tile.height + 32)
            root.backgroundColor = backdrop == .dark ? CGColor(gray: 0.12, alpha: 1) : CGColor(gray: 0.97, alpha: 1)
            let ink = backdrop == .dark ? CGColor(gray: 0.92, alpha: 1) : CGColor(gray: 0.1, alpha: 1)
            let words = ["Moving", "Clicking", "Typing", "Waiting", "Done"]
            for (i, word) in words.enumerated() {
                let frame = CGRect(
                    x: 16 + CGFloat(i) * (tile.width + 16), y: 16, width: tile.width, height: tile.height)
                let card = CALayer()
                card.frame = frame
                card.cornerRadius = 10
                card.backgroundColor = backdrop == .dark ? CGColor(gray: 0.18, alpha: 1) : CGColor(gray: 1, alpha: 1)
                root.addSublayer(card)
                let label = CATextLayer()
                label.string = NSAttributedString(
                    string: word,
                    attributes: [
                        .font: MorseTypeface.font(size: 12, weight: .semibold),
                        .foregroundColor: NSColor(cgColor: ink)!,
                    ])
                label.frame = CGRect(x: 10, y: 8, width: 120, height: 16)
                label.contentsScale = scale
                card.addSublayer(label)
                let cursor = CompanionCursor(style: .morse, scale: scale)
                let plan = CompanionPlan(tip: CGPoint(x: 52, y: 78), side: CGVector(dx: 1, dy: -1))
                cursor.go(to: plan, gaze: .ahead, reduced: true)
                switch i {
                case 0: cursor.look(.lead(CGVector(dx: -1, dy: 1)), reduced: true)
                case 1:
                    let ring = CompanionCursor.ring(at: plan.tip, style: .morse, scale: scale)
                    ring.setAffineTransform(CGAffineTransform(scaleX: 0.6, y: 0.6))
                    card.addSublayer(ring)
                    cursor.root.setAffineTransform(
                        CGAffineTransform(scaleX: CompanionMotion.nodScale, y: CompanionMotion.nodScale))
                case 2:
                    let line = CALayer()
                    line.frame = CGRect(x: 14, y: 78, width: 34, height: 2)
                    line.backgroundColor = CGColor(gray: 0.6, alpha: 0.6)
                    let caret = CALayer()
                    caret.frame = CGRect(x: 49, y: 78, width: 1.5, height: 15)
                    caret.backgroundColor = ink
                    card.addSublayer(line)
                    card.addSublayer(caret)
                    cursor.go(to: .parked(beside: caret.frame, in: card.bounds), gaze: .down, reduced: true)
                case 3: cursor.look(.up, reduced: true)
                default:
                    for eye in cursor.face.sublayers ?? [] {
                        eye.setAffineTransform(CGAffineTransform(scaleX: 1, y: 0.18))
                    }
                }
                card.addSublayer(cursor.root)
            }
            settle(root)
            return render(root, scale: scale)
        }

        // MARK: - The sample desktop

        static func backdrop(_ backdrop: Backdrop) -> CALayer {
            let layer = CAGradientLayer()
            layer.frame = CGRect(origin: .zero, size: desk)
            switch backdrop {
            case .light:
                layer.colors = [
                    CGColor(srgbRed: 0.93, green: 0.91, blue: 0.88, alpha: 1),
                    CGColor(srgbRed: 0.82, green: 0.80, blue: 0.78, alpha: 1),
                ]
            case .dark:
                layer.colors = [
                    CGColor(srgbRed: 0.10, green: 0.10, blue: 0.13, alpha: 1),
                    CGColor(srgbRed: 0.03, green: 0.03, blue: 0.05, alpha: 1),
                ]
            case .busy:
                layer.colors = [
                    CGColor(srgbRed: 0.98, green: 0.55, blue: 0.20, alpha: 1),
                    CGColor(srgbRed: 0.85, green: 0.20, blue: 0.45, alpha: 1),
                    CGColor(srgbRed: 0.20, green: 0.35, blue: 0.85, alpha: 1),
                ]
                layer.startPoint = CGPoint(x: 0, y: 0)
                layer.endPoint = CGPoint(x: 1, y: 1)
                // Warm and busy on purpose: the hardest place for a warm edge to read.
                var seed: UInt64 = 7
                func next() -> CGFloat {
                    seed = seed &* 6364136223846793005 &+ 1442695040888963407
                    return CGFloat(seed >> 33) / CGFloat(UInt32.max >> 1)
                }
                for _ in 0..<70 {
                    let dot = CALayer()
                    let size = 20 + next() * 120
                    dot.frame = CGRect(x: next() * desk.width, y: next() * desk.height, width: size, height: size)
                    dot.cornerRadius = size / 2
                    dot.backgroundColor = CGColor(srgbRed: next(), green: next() * 0.8, blue: next(), alpha: 0.55)
                    layer.addSublayer(dot)
                }
            }
            let bar = CALayer()
            bar.frame = CGRect(x: 0, y: desk.height - 24, width: desk.width, height: 24)
            bar.backgroundColor = backdrop == .dark ? CGColor(gray: 0.15, alpha: 0.8) : CGColor(gray: 1, alpha: 0.55)
            layer.addSublayer(bar)
            return layer
        }

        /// A plain window: a title bar, lines of text, and in Mail the Reply and Send buttons
        /// the scenes act on.
        static func window(_ frame: CGRect, title: String, dark: Bool, mail: Bool) -> CALayer {
            let local = CGRect(x: frame.minX, y: desk.height - frame.maxY, width: frame.width, height: frame.height)
            let paper = dark ? CGColor(gray: 0.16, alpha: 1) : CGColor(gray: 1, alpha: 1)
            let bar = dark ? CGColor(gray: 0.21, alpha: 1) : CGColor(gray: 0.96, alpha: 1)
            let ink = dark ? CGColor(gray: 0.88, alpha: 1) : CGColor(gray: 0.12, alpha: 1)
            let line = dark ? CGColor(gray: 0.35, alpha: 1) : CGColor(gray: 0.86, alpha: 1)
            let window = CALayer()
            window.frame = local
            window.backgroundColor = paper
            window.cornerRadius = WorkArea.corner
            window.masksToBounds = false
            window.shadowOpacity = 0.35
            window.shadowRadius = 22
            window.shadowOffset = CGSize(width: 0, height: -14)
            window.shadowPath = CGPath(
                roundedRect: CGRect(origin: .zero, size: local.size), cornerWidth: WorkArea.corner,
                cornerHeight: WorkArea.corner, transform: nil)
            window.borderColor = CGColor(gray: 0, alpha: 0.2)
            window.borderWidth = 0.5
            let head = CALayer()
            head.frame = CGRect(x: 0, y: local.height - 38, width: local.width, height: 38)
            head.backgroundColor = bar
            head.cornerRadius = WorkArea.corner
            head.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
            window.addSublayer(head)
            for (i, color) in [(0.99, 0.37, 0.34), (1.0, 0.74, 0.18), (0.16, 0.78, 0.25)].enumerated() {
                let light = CALayer()
                light.frame = CGRect(x: 14 + CGFloat(i) * 19, y: 13, width: 12, height: 12)
                light.cornerRadius = 6
                light.backgroundColor = CGColor(srgbRed: color.0, green: color.1, blue: color.2, alpha: 1)
                head.addSublayer(light)
            }
            func text(
                _ string: String, at point: CGPoint, size: CGFloat = 13, weight: NSFont.Weight = .regular,
                in parent: CALayer
            ) {
                let layer = CATextLayer()
                layer.string = NSAttributedString(
                    string: string,
                    attributes: [
                        .font: NSFont.systemFont(ofSize: size, weight: weight),
                        .foregroundColor: NSColor(cgColor: ink)!,
                    ])
                layer.frame = CGRect(x: point.x, y: point.y, width: 400, height: size + 6)
                layer.contentsScale = 2
                parent.addSublayer(layer)
            }
            text(title, at: CGPoint(x: 80, y: 10), weight: .semibold, in: head)
            func button(_ rect: CGRect, _ label: String, blue: Bool = false) {
                let b = CALayer()
                b.frame = CGRect(
                    x: rect.minX - frame.minX, y: frame.maxY - rect.maxY, width: rect.width, height: rect.height)
                b.cornerRadius = 6
                b.backgroundColor = blue ? CGColor(srgbRed: 0.11, green: 0.43, blue: 0.96, alpha: 1) : paper
                b.borderColor = line
                b.borderWidth = blue ? 0 : 1
                window.addSublayer(b)
                let words = CATextLayer()
                words.string = NSAttributedString(
                    string: label,
                    attributes: [
                        .font: NSFont.systemFont(ofSize: 12, weight: blue ? .semibold : .regular),
                        .foregroundColor: blue ? NSColor.white : NSColor(cgColor: ink)!,
                    ])
                words.alignmentMode = .center
                words.frame = CGRect(x: 0, y: 3, width: rect.width, height: 16)
                words.contentsScale = 2
                b.addSublayer(words)
            }
            if mail {
                let list = CALayer()
                list.frame = CGRect(x: 0, y: 0, width: 168, height: local.height - 38)
                list.backgroundColor = dark ? CGColor(gray: 0.13, alpha: 1) : CGColor(gray: 0.985, alpha: 1)
                window.addSublayer(list)
                for (i, who) in ["Dana Lee", "Ari Moreno", "Build bot"].enumerated() {
                    text(
                        who, at: CGPoint(x: 12, y: local.height - 70 - CGFloat(i) * 52), size: 12, weight: .semibold,
                        in: window)
                }
                text("Dana Lee", at: CGPoint(x: 186, y: local.height - 66), weight: .semibold, in: window)
                text(
                    "Could we move the review to Thursday or Friday?", at: CGPoint(x: 186, y: local.height - 100),
                    in: window)
                button(reply, "Reply")
                let box = CALayer()
                box.frame = CGRect(
                    x: field.minX - frame.minX - 8, y: frame.maxY - field.maxY - 40, width: field.width + 8,
                    height: field.height + 52)
                box.cornerRadius = 10
                box.borderColor = line
                box.borderWidth = 1
                window.addSublayer(box)
                text("Thursday works for me.", at: CGPoint(x: field.minX - frame.minX, y: frame.maxY - 388), in: window)
                button(send, "Send", blue: true)
            } else {
                text(
                    "Launch checklist", at: CGPoint(x: 22, y: local.height - 74), size: 20, weight: .semibold,
                    in: window)
                for (i, item) in ["- Record the demo video", "- Write the release notes", "- Ask Ari about the icon"]
                    .enumerated()
                {
                    text(item, at: CGPoint(x: 22, y: local.height - 110 - CGFloat(i) * 24), size: 14, in: window)
                }
            }
            return window
        }

        /// A sample window on its own, as ScreenCaptureKit gives a single window.
        static func picture(of window: CALayer, scale: CGFloat) -> CGImage? {
            window.frame.origin = .zero
            window.shadowOpacity = 0
            let holder = CALayer()
            holder.frame = window.bounds
            holder.addSublayer(window)
            return render(holder, scale: scale)
        }

        /// The model state, with every animation's end applied: what the frame looks like at rest.
        static func settle(_ layer: CALayer) {
            layer.removeAllAnimations()
            for child in layer.sublayers ?? [] { settle(child) }
            if let mask = layer.mask { settle(mask) }
        }

        static func render(_ layer: CALayer, scale: CGFloat) -> CGImage? {
            let size = layer.bounds.size
            guard
                let context = CGContext(
                    data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8,
                    bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return nil }
            context.scaleBy(x: scale, y: scale)
            layer.render(in: context)
            return context.makeImage()
        }
    }
#endif
