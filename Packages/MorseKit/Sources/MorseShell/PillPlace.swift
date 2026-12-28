import CoreGraphics
import MorseDictation

/// Where Morse shows, as picked in Settings.
public enum PillPosition: String, CaseIterable, Sendable {
    /// In the notch on a screen that has one, at the bottom of any other.
    case automatic
    case top
    case bottom

    public static let key = "pillPosition"

    public var title: String {
        switch self {
        case .automatic: "Automatic"
        case .top: "Top of every screen"
        case .bottom: "Bottom of every screen"
        }
    }

    public func place(on screen: PillScreen) -> PillPlace {
        switch self {
        case .automatic: screen.notch == nil ? .bottom : .top(PillHousing(screen))
        case .top: .top(PillHousing(screen))
        case .bottom: .bottom
        }
    }
}

/// What the choice needs to know about a screen, in AppKit coordinates (y grows upward).
/// The screen says whether it has a notch: a model name can't, and a MacBook may be
/// driving a monitor.
public struct PillScreen: Equatable, Sendable {
    public let id: UInt32
    public let frame: CGRect
    public let notch: CGRect?
    /// 0 while the menu bar is hidden.
    public let menuBar: CGFloat

    public init(id: UInt32, frame: CGRect, notch: CGRect?, menuBar: CGFloat) {
        self.id = id
        self.frame = frame
        self.notch = notch
        self.menuBar = menuBar
    }
}

public enum PillPlace: Equatable, Sendable {
    case bottom
    case top(PillHousing)
}

/// What Morse grows out of at the top of a screen: the camera's notch, or on a screen
/// without one, a stretch of the top edge.
public struct PillHousing: Equatable, Sendable {
    public let screen: UInt32
    public let rect: CGRect
    /// Whether there's a real notch there, black before Morse draws anything.
    public let camera: Bool

    /// Height of the resting face including its vertical padding. Zero hides it in full screen.
    public private(set) var idleDepth: CGFloat = 0

    /// Leave air between the floating face and the menu bar.
    public var idleGap: CGFloat { camera || idleDepth == 0 ? 0 : 4 }

    public func presented(fullScreen: Bool, desktop: Bool) -> Self {
        var result = self
        // Match the 16 pt active face when floating, plus the same padding as the tab.
        let depth: CGFloat = camera ? (desktop ? 18 : 16) : 16 + 4.5
        result.idleDepth = fullScreen ? 0 : depth
        return result
    }

    public var restingArea: CGRect {
        if !camera {
            guard idleDepth > 0 else { return CGRect(x: rect.minX, y: rect.maxY - 2, width: rect.width, height: 4) }
            let size = IdleMorse.Head.tab(depth: idleDepth).size
            return CGRect(
                x: idleHead.x - size.width / 2, y: idleHead.y - size.height / 2, width: size.width, height: size.height)
        }
        return CGRect(x: rect.minX, y: rect.minY - idleDepth, width: rect.width, height: rect.height + idleDepth + 1)
    }

    public static let leastHeight: CGFloat = 24
    static let width: CGFloat = 100

    public init(screen: UInt32, rect: CGRect, camera: Bool) {
        self.screen = screen
        self.rect = rect
        self.camera = camera
    }

    init(_ screen: PillScreen) {
        let height = max(Self.leastHeight, screen.menuBar)
        self.init(
            screen: screen.id,
            rect: screen.notch
                ?? CGRect(
                    x: screen.frame.midX - Self.width / 2, y: screen.frame.maxY - height, width: Self.width,
                    height: height),
            camera: screen.notch != nil)
    }
}

/// Follows the screen you're working on, but a take that began in the notch stays there:
/// changing apps mid-sentence must not make it jump. One that began in the bottom pill stays
/// a bottom pill, on whichever screen you're on.
public struct PillPlacement: Sendable {
    private var held: PillPlace?

    public init() {}

    public mutating func update(
        _ position: PillPosition, on screen: PillScreen, of screens: [PillScreen], busy: Bool
    ) -> PillPlace {
        let place = (busy ? held.flatMap { Self.current($0, on: screens) } : nil) ?? position.place(on: screen)
        held = busy ? place : nil
        return place
    }

    /// The same place on the screens as they are now, or nil if its screen is gone.
    private static func current(_ place: PillPlace, on screens: [PillScreen]) -> PillPlace? {
        guard case .top(let housing) = place else { return place }
        return screens.first { $0.id == housing.screen }.map { .top(PillHousing($0)) }
    }
}

/// What the notch shows. Everything the bottom pill can say has a face here, so Morse is
/// only ever in one place.
public enum NotchFace: Equatable, Sendable {
    /// The idle face below the camera, tucked away when the housing has no idle depth.
    case resting
    /// The pointer is on the resting notch: what a click does.
    case offer
    /// The front app keeps Morse's key from it. Hovering says why.
    case locked(String?, explains: Bool)
    case hint(String)
    case download(Pill.Download)
    case problem(Problem)
    case listening
    /// Finish shows while the pointer is over it.
    case handsFree(finish: Bool)
    case working
    case cleaning(String)
    case pasted
    case copied(String, revision: Bool)
    case assistant(Pill.Assist)
    /// The conversation, over what the pill shows: the composer, a problem, or nothing more
    /// while a request runs without one.
    case chat(Pill)

    /// `camera`: there's a real notch. Without one a small lock would sit over the menu bar for
    /// as long as an app holds the keyboard, so it shows only once the pointer asks.
    public init(_ stage: PillStage, chat: Bool = false, camera: Bool = true) {
        if chat {
            self = .chat(stage.pill)
            return
        }
        switch stage.pill {
        case .idle: self = stage.landed ? .pasted : stage.hovering ? .offer : .resting
        case .locked(let app): self = stage.hovering || camera ? .locked(app, explains: stage.hovering) : .resting
        case .hint(let key): self = .hint(key)
        case .download(let download): self = .download(download)
        case .problem(let problem): self = .problem(problem)
        case .listening: self = .listening
        case .handsFree: self = .handsFree(finish: stage.showsFinish)
        case .working: self = .working
        case .cleaning(let provider): self = .cleaning(provider)
        case .copied(let text, let revision): self = .copied(text, revision: revision)
        case .assistant(let assist): self = .assistant(assist)
        case .chat: self = .chat(stage.pill)
        }
    }

    /// Pausing the pointer here opens the offer or explains the lock.
    public var opens: Bool {
        switch self {
        case .resting, .locked(_, explains: false): true
        default: false
        }
    }

    /// Something is under way, so the notch keeps it until it ends. The rest follows you.
    public var holdsPlace: Bool {
        switch self {
        case .resting, .offer, .locked, .hint, .download, .problem: false
        case .listening, .handsFree, .working, .cleaning, .pasted, .copied, .assistant, .chat: true
        }
    }
}
