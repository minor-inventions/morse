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
        case .top: "Top"
        case .bottom: "Bottom"
        }
    }

    public var note: String {
        switch self {
        case .automatic: "In the notch on screens that have one, at the bottom on others."
        case .top: "At the top of every screen, tucked away until you bring the pointer up or he has something to show."
        case .bottom: "At the bottom of every screen."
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
    /// As deep as the menu bar, which reaches a little below a notch.
    public let rect: CGRect
    /// How far down the camera's own black reaches, from the top of the screen.
    public let cutout: CGFloat
    /// Whether there's a real notch there, black before Morse draws anything.
    public let camera: Bool

    /// Morse shows at rest: his face right of the camera and his dot left of it, or without a camera,
    /// his face floating below the menu bar. Otherwise he's tucked away.
    public private(set) var out = false
    public var floats: Bool { out && !camera }

    /// The air between the floating face and the menu bar.
    public static let floatGap: CGFloat = 6
    /// Room each side of the camera for the dot or bars, and the face.
    public static let side: CGFloat = 56
    /// He comes out for a pointer this close below the camera, and goes back once it's `leave`
    /// below. The gap keeps a pointer on the line from flickering him.
    static let enter: CGFloat = 80
    static let leave: CGFloat = 120

    /// `out`: there's a reason to bring him from behind the camera, a pointer nearby or an agent
    /// waiting. Without a camera there's nothing to hide behind, so he floats.
    public func presented(fullScreen: Bool, out: Bool = true) -> Self {
        var result = self
        result.out = !fullScreen && (out || !camera)
        return result
    }

    /// Whether `pointer` is close enough for him, given whether it was already. Only a pointer
    /// right below the camera brings him out: beside it are the menu bar's own items, and he'd
    /// cover the ones you're heading for.
    public func isNear(_ pointer: CGPoint, already: Bool) -> Bool {
        guard camera else { return false }
        let below = rect.minY - pointer.y
        guard already else { return rect.minX...rect.maxX ~= pointer.x && below > 0 && below <= Self.enter }
        return rect.minX - Self.side...rect.maxX + Self.side ~= pointer.x && below <= Self.leave
            && pointer.y <= rect.maxY + 1
    }

    public var restingArea: CGRect {
        if !camera {
            guard out else { return CGRect(x: rect.minX, y: rect.maxY - 2, width: rect.width, height: 4) }
            let size = IdleMorse.Head.drawn(height: 16).size
            return CGRect(
                x: idleHead.x - size.width / 2, y: idleHead.y - size.height / 2, width: size.width, height: size.height)
        }
        let side = out ? Self.side : 0
        return CGRect(x: rect.minX - side, y: rect.minY, width: rect.width + 2 * side, height: rect.height + 1)
    }

    /// The notch's own curves, measured from Apple's MacBook Air and Pro bezels (M5): its bottom
    /// corners, and the small ones where it meets the top of the screen. Shares of its height, so
    /// they hold at any display scaling.
    public var corner: CGFloat { cutout / 3 }
    public var shoulder: CGFloat { cutout / 6 }

    public static let leastHeight: CGFloat = 24
    static let width: CGFloat = 100

    public init(screen: UInt32, rect: CGRect, cutout: CGFloat? = nil, camera: Bool) {
        self.screen = screen
        self.rect = rect
        self.cutout = cutout ?? rect.height
        self.camera = camera
    }

    init(_ screen: PillScreen) {
        // 0 while the menu bar is hidden.
        let height = max(screen.notch?.height ?? Self.leastHeight, screen.menuBar)
        let width = screen.notch?.width ?? Self.width
        self.init(
            screen: screen.id,
            rect: CGRect(
                x: screen.notch?.minX ?? screen.frame.midX - width / 2, y: screen.frame.maxY - height, width: width,
                height: height),
            cutout: screen.notch?.height, camera: screen.notch != nil)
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
    /// Morse idle beside the camera, or tucked behind it unless the housing has him `out`.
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
