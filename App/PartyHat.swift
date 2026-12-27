import AppKit
import MorseShell
import SwiftUI

/// Which special day it is on this Mac (`MorseShell.SpecialDay`), and whether it's the
/// `LateHours`. Looked at once at launch and again when macOS says the day, the clock or the time
/// zone changed, or the Mac woke; the late hours also by one timer set for the next 23:00 or
/// 05:00. Nothing polls.
@MainActor @Observable
final class SpecialDays {
    static let shared = SpecialDays()
    private(set) var today: SpecialDay?
    private(set) var lateNight = false
    @ObservationIgnored private var boundary: Timer?

    private init() {
        refresh()
        let center = NotificationCenter.default
        for name in [Notification.Name.NSCalendarDayChanged, .NSSystemClockDidChange, .NSSystemTimeZoneDidChange] {
            center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { SpecialDays.shared.refresh() }
            }
        }
        // A timer doesn't fire while the Mac sleeps; look again on waking.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { SpecialDays.shared.refresh() }
        }
    }

    private func refresh() {
        let now = Date()
        let day = Self.look(now)
        if day != today { today = day }
        let late = Self.late(now)
        if late != lateNight { lateNight = late }
        boundary?.invalidate()
        let timer = Timer(fire: LateHours.next(after: now), interval: 0, repeats: false) { _ in
            MainActor.assumeIsolated { SpecialDays.shared.refresh() }
        }
        // Exactly on the hour, give or take a second.
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        boundary = timer
    }

    private static func look(_ now: Date) -> SpecialDay? {
        #if DEBUG
            // `just run MORSE_SPECIAL_DAY=newYear`: dress up today, for screenshots.
            if let forced = forced { return forced }
        #endif
        return SpecialDay.on(now)
    }

    private static func late(_ now: Date) -> Bool {
        #if DEBUG
            // `just run MORSE_LATE_NIGHT=1` (or `0`): late hours on (or off) whatever the time.
            if let forcedLate { return forcedLate }
        #endif
        return LateHours.covers(now)
    }

    #if DEBUG
        /// Snapshots set these; they win over the env vars and the real date while they're set.
        static var forced: SpecialDay? = ProcessInfo.processInfo.environment["MORSE_SPECIAL_DAY"]
            .flatMap(SpecialDay.init(rawValue:))
        static var forcedLate: Bool? = ProcessInfo.processInfo.environment["MORSE_LATE_NIGHT"].map { $0 == "1" }
        func force(_ day: SpecialDay?) {
            Self.forced = day
            refresh()
        }
        func forceLate(_ late: Bool?) {
            Self.forcedLate = late
            refresh()
        }
    #endif
}

extension View {
    /// Morse's head wearing what the day calls for. Goes on a `MorseFace` whose frame is the head.
    /// The hat hangs outside that frame, so nothing around it moves.
    func dressed(_ on: Bool = true) -> some View {
        overlay { if on, SpecialDays.shared.today == .newYear { PartyHat() } }
    }
}

/// A small party hat on Morse's head, tipped toward his right. Drawn from the head's size, so
/// it's the same hat on the notch's 11½ pt head and the pill's 15 pt one. Leaning over, low on his
/// side, keeps it inside the notch's idle tab, which has only 2¼ pt of black above the head.
struct PartyHat: View {
    static let accent = Color(red: 0xF0 / 255, green: 0x54 / 255, blue: 0x29 / 255)
    static let pale = Color(red: 1, green: 0.93, blue: 0.85)
    /// From upright, toward his right.
    static let tilt = 45.0
    /// Where on the round end it sits, up from level. Low enough that the pom stays 0.4 pt
    /// under the camera in the notch's tab.
    static let seat = 25.0

    var body: some View {
        GeometryReader { proxy in
            let head = proxy.size
            Canvas { context, size in
                Self.draw(head: head, in: &context, middle: CGPoint(x: size.width / 2, y: size.height / 2))
            }
            .frame(width: head.width * 3, height: head.height * 3)
            .position(x: head.width / 2, y: head.height / 2)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private static func draw(head: CGSize, in context: inout GraphicsContext, middle: CGPoint) {
        let height = head.height
        // Its brim sits on the round right end of the head, a little into it.
        let end = CGPoint(x: middle.x + head.width / 2 - height / 2, y: middle.y)
        let normal = seat * .pi / 180
        let reach = height / 2 - 0.06 * height
        context.translateBy(x: end.x + reach * cos(normal), y: end.y - reach * sin(normal))
        context.rotate(by: .degrees(tilt))
        let brim = 0.5 * height, tall = 0.56 * height
        var cone = Path()
        cone.move(to: CGPoint(x: -brim / 2, y: 0))
        cone.addLine(to: CGPoint(x: 0, y: -tall))
        cone.addLine(to: CGPoint(x: brim / 2, y: 0))
        cone.addQuadCurve(to: CGPoint(x: -brim / 2, y: 0), control: CGPoint(x: 0, y: 0.06 * height))
        cone.closeSubpath()
        context.fill(cone, with: .color(accent))
        // One pale band across the middle, and a pom on the tip.
        var band = context
        band.clip(to: cone)
        band.fill(Path(CGRect(x: -brim, y: -tall * 0.52, width: 2 * brim, height: 0.16 * height)), with: .color(pale))
        let pom = 0.1 * height
        context.fill(
            Path(ellipseIn: CGRect(x: -pom, y: -tall - pom * 0.6, width: 2 * pom, height: 2 * pom)),
            with: .color(pale))
    }
}
