import AppKit
import Foundation
import Testing

@testable import MorseOverlay

@Suite struct PeekAreaTests {
    let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
    let window = CGRect(x: 200, y: 100, width: 800, height: 600)

    @Test("A window in sight isn't hidden; under half in sight, off screen or gone, it is")
    func hidden() {
        #expect(!PeekArea.hidden(TrackedWindow(id: 1, frame: window), cursor: nil, screens: [screen]))
        let most = CGRect(x: 150, y: 50, width: 700, height: 700)
        #expect(PeekArea.hidden(TrackedWindow(id: 1, frame: window, covers: [most]), cursor: nil, screens: [screen]))
        let some = CGRect(x: 150, y: 50, width: 300, height: 700)
        #expect(!PeekArea.hidden(TrackedWindow(id: 1, frame: window, covers: [some]), cursor: nil, screens: [screen]))
        let away = CGRect(x: 1300, y: 100, width: 800, height: 600)
        #expect(PeekArea.hidden(TrackedWindow(id: 1, frame: away), cursor: nil, screens: [screen]))
        #expect(PeekArea.hidden(nil, cursor: nil, screens: [screen]))
    }

    @Test("A window mostly in sight is hidden when the spot Morse works at is covered")
    func spot() {
        let small = CGRect(x: 500, y: 300, width: 120, height: 120)
        let tracked = TrackedWindow(id: 1, frame: window, covers: [small])
        #expect(PeekArea.hidden(tracked, cursor: CGRect(x: 550, y: 350, width: 6, height: 6), screens: [screen]))
        #expect(!PeekArea.hidden(tracked, cursor: CGRect(x: 300, y: 200, width: 6, height: 6), screens: [screen]))
    }

    @Test("The card sits in the bottom-right corner, clear of the middle where the pill is")
    func card() {
        let usable = CGRect(x: 0, y: 70, width: 1440, height: 805)
        let card = PeekArea.card(for: window.size, on: usable)
        #expect(card.maxX == usable.maxX - PeekArea.margin)
        #expect(card.minY == usable.minY + PeekArea.margin)
        #expect(usable.contains(card))
        // A 1024 pt display still leaves the middle 360 pt to the pill.
        let small = PeekArea.card(for: window.size, on: CGRect(x: 0, y: 0, width: 1024, height: 700))
        #expect(small.minX > 512 + 180)
    }

    @Test("The picture fits the window inside the card, never enlarged, keeping its shape")
    func picture() {
        let wide = PeekArea.view(for: CGSize(width: 1600, height: 1000))
        #expect(wide.width <= PeekArea.picture.width && wide.height <= PeekArea.picture.height)
        #expect(abs(wide.width / wide.height - 1.6) < 0.02)
        let tall = PeekArea.view(for: CGSize(width: 400, height: 1200))
        #expect(tall.height == PeekArea.picture.height)
        #expect(PeekArea.view(for: CGSize(width: 100, height: 80)) == CGSize(width: 100, height: 80))
        let card = PeekArea.card(for: CGSize(width: 1600, height: 1000), on: screen)
        let inside = PeekArea.picture(for: CGSize(width: 1600, height: 1000), in: card.size)
        #expect(CGRect(origin: .zero, size: card.size).contains(inside))
    }

    @Test("Window-local points go there and back")
    func local() {
        let control = CGRect(x: 760, y: 104, width: 52, height: 22)
        let local = PeekArea.local(control, in: window)
        #expect(local.origin == CGPoint(x: 560, y: 574))
        #expect(PeekArea.global(local, in: window) == control)
    }
}

/// A capture that only records being asked and stopped, and sends frames when a test says.
@MainActor final class FakeFeeds {
    final class Feed: PeekFeed {
        let id: Int
        let pixels: CGSize
        let show: @MainActor @Sendable (PeekFrame) -> Void
        var stopped = false
        init(id: Int, pixels: CGSize, show: @escaping @MainActor @Sendable (PeekFrame) -> Void) {
            self.id = id
            self.pixels = pixels
            self.show = show
        }
        func stop() { stopped = true }
        func send() { show(PeekFrame(CGImage.sample)) }
    }
    var feeds: [Feed] = []
    var source: PeekSource {
        { [unowned self] id, _, pixels, show in
            let feed = Feed(id: id, pixels: pixels, show: show)
            feeds.append(feed)
            return feed
        }
    }
}

extension CGImage {
    @MainActor static let sample: CGImage = {
        let context = CGContext(
            data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        return context.makeImage()!
    }()
}

@MainActor @Suite struct WorkOverlayPeekTests {
    let display = Display(frame: CGRect(x: 0, y: 0, width: 1440, height: 900), scale: 2)
    let window = CGRect(x: 200, y: 100, width: 800, height: 600)
    let over = CGRect(x: 150, y: 50, width: 900, height: 700)

    func overlay(_ screen: Screen, reduced: Bool = false) -> (WorkOverlay, CALayer, FakeFeeds) {
        let host = CALayer()
        let overlay = WorkOverlay(
            windows: { screen.windows }, displays: { [display] in [display] }, every: .seconds(60))
        overlay.hosts = { _ in host }
        overlay.reduceMotion = { reduced }
        overlay.plainLook = { false }
        let feeds = FakeFeeds()
        overlay.peekSource = feeds.source
        return (overlay, host, feeds)
    }

    var covered: [WindowList.Entry] {
        [WindowList.Entry(id: 3, pid: 9, frame: over), WindowList.Entry(id: 7, pid: 42, frame: window)]
    }

    func click() -> WorkOverlay.Step {
        .init(.click, point: CGPoint(x: 400, y: 300), pid: 42, window: window)
    }

    @Test("A covered window opens the peek after a moment; it shows once its first frame lands")
    func opens() throws {
        let screen = Screen(covered)
        let (overlay, _, feeds) = overlay(screen)
        defer { overlay.clear() }
        overlay.begin(.background)
        overlay.act(click())
        #expect(feeds.feeds.isEmpty)
        overlay.refresh()
        let feed = try #require(feeds.feeds.first)
        #expect(feed.id == 7)
        let peek = try #require(overlay.peek)
        #expect(peek.card.opacity == 0)
        feed.send()
        #expect(peek.card.opacity == 1)
        #expect(peek.card.animation(forKey: "appear") != nil)
        #expect(peek.card.animation(forKey: "grow") != nil)
        #expect(peek.cursor.plan != nil)
        // The capture is the picture's size in pixels, not the window's.
        #expect(feed.pixels.width <= PeekArea.picture.width * 2)
    }

    @Test("A window in sight never starts a capture")
    func visible() {
        let screen = Screen([WindowList.Entry(id: 7, pid: 42, frame: window)])
        let (overlay, _, feeds) = overlay(screen)
        defer { overlay.clear() }
        overlay.begin(.background)
        overlay.act(click())
        for _ in 0..<5 { overlay.refresh() }
        #expect(feeds.feeds.isEmpty)
        #expect(overlay.peek == nil)
    }

    @Test("Back in sight, the capture stops and the peek closes")
    func closes() throws {
        let screen = Screen(covered)
        let (overlay, _, feeds) = overlay(screen)
        defer { overlay.clear() }
        overlay.begin(.background)
        overlay.act(click())
        overlay.refresh()
        let feed = try #require(feeds.feeds.first)
        feed.send()
        screen.windows = [WindowList.Entry(id: 7, pid: 42, frame: window)]
        overlay.refresh()
        overlay.refresh()
        #expect(!feed.stopped)
        overlay.refresh()
        #expect(feed.stopped)
        #expect(overlay.peek == nil)
    }

    @Test("The run ending or stopping stops the capture at once, before any fade")
    func ends() throws {
        for ending in [WorkOverlay.Ending.done, .stopped] {
            let screen = Screen(covered)
            let (overlay, _, feeds) = overlay(screen)
            overlay.begin(.background)
            overlay.act(click())
            overlay.refresh()
            let feed = try #require(feeds.feeds.first)
            feed.send()
            overlay.end(ending)
            #expect(feed.stopped)
            #expect(overlay.peek == nil)
            overlay.clear()
        }
    }

    @Test("A frame arriving after the stop is never shown")
    func late() throws {
        let screen = Screen(covered)
        let (overlay, _, feeds) = overlay(screen)
        overlay.begin(.background)
        overlay.act(click())
        overlay.refresh()
        let feed = try #require(feeds.feeds.first)
        let peek = try #require(overlay.peek)
        overlay.clear()
        feed.send()
        #expect(peek.picture.contents == nil)
        #expect(peek.card.superlayer == nil)
    }

    @Test("A focused password field, or one in the window, stops the capture and draws nothing")
    func password() throws {
        let screen = Screen(covered)
        let (overlay, _, feeds) = overlay(screen)
        defer { overlay.clear() }
        overlay.begin(.background)
        overlay.act(click())
        overlay.refresh()
        let feed = try #require(feeds.feeds.first)
        feed.send()
        overlay.act(.init(.type, pid: 42, window: window, password: true))
        #expect(feed.stopped)
        #expect(overlay.peek == nil)
        for _ in 0..<5 { overlay.refresh() }
        #expect(feeds.feeds.count == 1)
        // A password field anywhere in the window keeps it closed too.
        let secret = CGRect(x: 300, y: 400, width: 200, height: 24)
        overlay.act(.init(.click, point: CGPoint(x: 400, y: 300), pid: 42, window: window, secrets: [secret]))
        for _ in 0..<5 { overlay.refresh() }
        #expect(feeds.feeds.count == 1)
        // A step with neither opens it again.
        overlay.act(click())
        overlay.refresh()
        #expect(feeds.feeds.count == 2)
    }

    @Test("Drive mode never peeks: the takeover shows the whole screen")
    func drive() {
        let screen = Screen(covered)
        let (overlay, _, feeds) = overlay(screen)
        defer { overlay.clear() }
        overlay.begin(.drive)
        overlay.act(click())
        for _ in 0..<5 { overlay.refresh() }
        #expect(feeds.feeds.isEmpty)
    }

    @Test("Reduce Motion fades the card in without growing it")
    func reduced() throws {
        let screen = Screen(covered)
        let (overlay, _, feeds) = overlay(screen, reduced: true)
        defer { overlay.clear() }
        overlay.begin(.background)
        overlay.act(click())
        overlay.refresh()
        try #require(feeds.feeds.first).send()
        let peek = try #require(overlay.peek)
        #expect(peek.card.animation(forKey: "appear") != nil)
        #expect(peek.card.animation(forKey: "grow") == nil)
    }

    @Test("Every animation the peek runs takes 300 ms or less, and none repeats")
    func motion() throws {
        let screen = Screen(covered)
        let (overlay, _, feeds) = overlay(screen)
        defer { overlay.clear() }
        overlay.begin(.background)
        overlay.act(click())
        overlay.refresh()
        try #require(feeds.feeds.first).send()
        overlay.act(.init(.click, point: CGPoint(x: 700, y: 500), pid: 42, window: window))
        let peek = try #require(overlay.peek)
        func all(_ layer: CALayer) -> [CAAnimation] {
            (layer.animationKeys() ?? []).compactMap { layer.animation(forKey: $0) }
                + (layer.sublayers ?? []).flatMap(all)
        }
        let animations = all(peek.card)
        #expect(!animations.isEmpty)
        for animation in animations {
            #expect(animation.duration <= 0.3)
            #expect(animation.repeatCount == 0)
        }
    }
}
