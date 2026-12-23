import MorseDesign
import SwiftUI

/// Shared parts built only from `Look`'s tokens.
struct PageTitle: View {
    let title: String

    var body: some View {
        Text(title)
            .font(Look.pageTitle)
            .lineLimit(1)
            .truncationMode(.middle)
            .foregroundStyle(Look.ink)
            .frame(minHeight: Look.headerHeight)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A single inset sidebar above the material shared by every page.
struct SidebarLayout<Sidebar: View, Page: View>: View {
    let selection: MainView.Page
    let copied: Bool
    @ViewBuilder let sidebar: Sidebar
    @ViewBuilder let page: Page
    @State private var gaze = SidebarGaze()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.appearsActive) private var active

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                MorseWordmark {
                    SidebarCompanion(gaze: gaze, selection: selection, copied: copied)
                }
                .foregroundStyle(Look.ink)
                .padding(.leading, Look.Space.x16 + Look.Space.x2)
                .frame(minHeight: Look.Row.navigation)
                .padding(.top, Look.titleRow - Look.Row.inset)
                .padding(.bottom, Look.Row.inset)
                sidebar
            }
            .frame(maxHeight: .infinity, alignment: .top)
            .sidebarGlass()
            .frame(width: Look.sidebarWidth, alignment: .leading)
            page
                .environment(gaze)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .background(WindowGlass())
        .coordinateSpace(name: SidebarGaze.space)
        .onContinuousHover { phase in
            if active && !reduceMotion { gaze.follow(phase) }
        }
        .onChange(of: active && !reduceMotion) { _, enabled in
            if !enabled { gaze.follow(.ended) }
        }
        .onDisappear { gaze.follow(.ended) }
        .ignoresSafeArea(.container, edges: .top)
        .toolbarBackground(.hidden, for: .windowToolbar)
    }
}

/// The title and its controls share the leading and trailing edges of the content.
/// A detail keeps Back next to the page name, even when the content scrolls.
struct PageBar<Controls: View>: View {
    let title: String
    let compact: Bool
    var navigation: SettingsNavigation?
    @ViewBuilder let controls: Controls

    var body: some View {
        let detail = navigation != nil
        HStack(spacing: Look.Space.x12) {
            if let navigation {
                Button {
                    navigation.back()
                } label: {
                    Image(systemName: "chevron.left").font(Look.bodyStrong)
                        .frame(width: Look.Row.compact, height: Look.Row.compact)
                        .contentShape(.circle)
                        .assistantGlass(in: Circle(), interactive: true)
                }
                .buttonStyle(.plain)
                .keyboardShortcut("[", modifiers: .command)
                .accessibilityLabel("Back to " + navigation.previous)
                .help("Back to " + navigation.previous)
            }
            Text(title)
                .tracking(Look.displayTracking)
                .font(compact ? Look.compactTitle : Look.hero)
                .foregroundStyle(Look.ink)
                .lineLimit(detail ? 2 : 1)
                .fixedSize(horizontal: !detail, vertical: true)
                .accessibilityAddTraits(.isHeader)
            controls
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, compact || detail ? 0 : Look.Row.regular)
        .frame(minHeight: compact ? Look.compactBand : detail ? Look.detailBand : Look.pageBand)
    }
}

/// A page with no toolbar items of its own keeps one invisible item, so the window's top row is
/// always the toolbar's height and the sidebar's name never moves. Only on such pages: items
/// from two levels of views get flexible space between them.
struct ToolbarSteady: ToolbarContent {
    var body: some ToolbarContent {
        if #available(macOS 26, *) {
            ToolbarItem(placement: .primaryAction) {
                Color.clear.frame(width: 1, height: 1).accessibilityHidden(true)
            }
            .sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: .primaryAction) {
                Color.clear.frame(width: 1, height: 1).accessibilityHidden(true)
            }
        }
    }
}

/// One page in a sidebar: a plain row, a soft fill when it's the page you're on.
struct SidebarButton: View {
    let title: String
    let symbol: String
    let selected: Bool
    var shortcut: String?
    let action: () -> Void
    @State private var hovered = false
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        Button(action: action) {
            HStack(spacing: Look.Space.x12) {
                Image(systemName: symbol)
                    .font(selected ? Look.readingMedium : Look.reading)
                    .frame(width: Look.Space.x16 + Look.Space.x2)
                    .accessibilityHidden(true)
                Text(title).lineLimit(1)
                if let shortcut {
                    Spacer(minLength: 0)
                    Text(shortcut).font(Look.callout).foregroundStyle(Look.windowHint).accessibilityHidden(true)
                }
            }
            .font(selected ? Look.currentPage : Look.navigation)
            .foregroundStyle(selected ? Look.ink : Look.windowHint)
            .padding(.horizontal, Look.Space.x12)
            .frame(maxWidth: .infinity, minHeight: Look.Row.navigation, alignment: .leading)
            .background(selected ? Look.selectedPage : hovered ? Look.hover : Color.clear, in: Capsule())
            .overlay {
                if selected && contrast == .increased {
                    Capsule().strokeBorder(Look.quiet).allowsHitTesting(false)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A small gray label with a hairline running out from it, over a group of rows.
struct SectionLabel: View {
    let text: Text

    init(_ text: Text) { self.text = text }

    var body: some View {
        HStack(spacing: Look.Space.x8) {
            text
                .font(Look.label)
                .foregroundStyle(Look.windowHint)
                .accessibilityAddTraits(.isHeader)
            Hairline()
        }
    }
}

/// A hairline that runs top to bottom.
struct VerticalHairline: View {
    @Environment(\.pixelLength) private var pixel

    var body: some View {
        Rectangle()
            .fill(Look.rule)
            .transaction { $0.animation = nil }
            .frame(width: pixel)
            .accessibilityHidden(true)
    }
}

extension View {
    /// AppKit dims even a tinted placeholder. Keep the field's label and draw its hint at full contrast.
    func fieldPrompt(
        _ prompt: LocalizedStringKey, compact: LocalizedStringKey? = nil, label: LocalizedStringKey? = nil,
        when empty: Bool
    ) -> some View {
        // A stable, full label even when the hint shrinks or disappears as the user types.
        accessibilityLabel(Text(label ?? prompt))
            .overlay(alignment: .leading) {
                if empty {
                    ViewThatFits(in: .horizontal) {
                        Text(prompt)
                        if let compact { Text(compact) }
                    }
                    .lineLimit(1)
                    .foregroundStyle(Look.quiet)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
    }

    /// Native form footers default to trailing alignment on the Mac.
    func settingsNote() -> some View {
        font(Look.callout)
            .lineSpacing(2)
            .foregroundStyle(Look.windowHint)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A choice in a Settings list: a radio mark, its name and one line about it.
struct RadioLabel: View {
    let title: String
    let detail: String
    let selected: Bool

    var body: some View {
        HStack(spacing: Look.Space.x12) {
            Image(systemName: selected ? "circle.inset.filled" : "circle")
                .font(Look.reading).foregroundStyle(selected ? Look.ink : Look.windowHint)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Look.Space.x2) {
                Text(title).font(Look.rowTitle)
                if !detail.isEmpty { Text(detail).font(Look.callout).foregroundStyle(Look.windowHint) }
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: detail.isEmpty ? Look.Row.regular : Look.titleRow)
        .contentShape(.rect)
    }
}

struct Hairline: View {
    @Environment(\.pixelLength) private var pixel

    var body: some View {
        Rectangle()
            .fill(Look.rule)
            .transaction { $0.animation = nil }
            .frame(height: pixel)
            .accessibilityHidden(true)
    }
}

/// A single outline around an editable surface, including its leading and trailing controls.
struct EditingSurface: ViewModifier {
    let focused: Bool
    var compact = false
    @Environment(\.pixelLength) private var pixel
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: compact ? Look.Radius.sm : Look.Radius.md)
        content
            .background(compact ? Look.hover : Look.paper2, in: shape)
            .overlay {
                shape.strokeBorder(
                    focused
                        ? Color(nsColor: .keyboardFocusIndicatorColor)
                        : compact && contrast != .increased ? .clear : Look.rule,
                    lineWidth: focused ? 2 : pixel
                )
                .allowsHitTesting(false)
            }
    }
}

/// A key drawn like the key on the keyboard, sitting in a line of text.
struct KeyCap: View {
    let label: String

    var body: some View {
        Text(label)
            .padding(.horizontal, Look.Row.inset)
            .padding(.top, Look.Space.x2)
            .padding(.bottom, Look.Space.x4)
            .modifier(KeySurface())
    }
}

struct KeySurface: ViewModifier {
    var highlighted = false
    @Environment(\.pixelLength) private var pixel
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        content
            .background(Look.paper2, in: .rect(cornerRadius: Look.Radius.sm))
            .overlay {
                RoundedRectangle(cornerRadius: Look.Radius.sm)
                    .strokeBorder(
                        highlighted ? Look.accentText : (contrast == .increased ? Look.quiet : Look.rule),
                        lineWidth: highlighted ? Look.Space.x2 : pixel
                    )
                    .allowsHitTesting(false)
            }
            .overlay(alignment: .bottom) {
                // The key's front edge.
                UnevenRoundedRectangle(bottomLeadingRadius: Look.Radius.sm, bottomTrailingRadius: Look.Radius.sm)
                    .fill(highlighted ? Look.accentText : Look.rule)
                    .frame(height: Look.Space.x2)
                    .allowsHitTesting(false)
            }
    }
}

/// Morse's text buttons, one shape and size. `primary` is the one action on a screen that moves
/// you forward: a `Look.accent` fill with `Look.onAccent` words. The rest are neutral: a faint
/// fill inside a hairline, which turns solid with Increase Contrast.
struct MorseButtonStyle: ButtonStyle {
    let primary: Bool
    @Environment(\.isEnabled) private var enabled
    @Environment(\.pixelLength) private var pixel

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Look.bodyMedium)
            .foregroundStyle(primary ? Look.onAccent : Look.ink)
            .padding(.horizontal, Look.Space.x12)
            .padding(.vertical, Look.Space.x6)
            .background(primary ? Look.accent : Look.hover, in: Capsule())
            .overlay {
                if !primary { Capsule().strokeBorder(Look.rule, lineWidth: pixel).allowsHitTesting(false) }
            }
            .opacity(enabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
            .contentShape(Capsule())
    }
}

extension View {
    func morseButton(primary: Bool = false) -> some View {
        buttonStyle(MorseButtonStyle(primary: primary))
    }
}

extension Look {
    static let setupPaper = Color(
        nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                ? NSColor(srgbRed: 0.13, green: 0.13, blue: 0.12, alpha: 1)
                : NSColor(srgbRed: 0.98, green: 0.97, blue: 0.94, alpha: 1)
        })
    static let setupGold = Color(red: 0.94, green: 0.79, blue: 0.47)
    static let setupBody = TypeStyle(.title3, 18)
    static let setupButton = TypeStyle(.headline, 16, .semibold)
    static func setupTitle(_ compact: Bool) -> Font {
        .custom("Georgia", size: compact ? 32 : 46, relativeTo: .largeTitle)
    }
}

// Fixed illustration inks in the exported coordinate space, independent of window appearance.
extension Look {
    static let drawingGround = Color(red: 0.09, green: 0.125, blue: 0.208)
    static let drawingSky = Color(red: 0.318, green: 0.616, blue: 0.824)
    static let drawingDusk = Color(red: 0.82, green: 0.506, blue: 0.596)
    static let visualSurface = Color(white: 0.105)
    /// The light's own white. Green would say done.
    static let visualLine = Color(red: 0.84, green: 0.9, blue: 1)
    static let visualOffline = Color(red: 1, green: 0.702, blue: 0.545)

    enum Artwork {
        static let sky = Color(red: 0.53, green: 0.77, blue: 1)
        static let sea = Color(red: 0.39, green: 0.9, blue: 0.78)
        static let gold = Color(red: 1, green: 0.72, blue: 0.36)
        static let airflow = Color(red: 0.4, green: 0.72, blue: 1)
        static let shade = Color(red: 0.22, green: 0.37, blue: 0.52)
        static let wing = Color(white: 0.94)
        static let graphite = Color(white: 0.1)
        static let night = Color(white: 0.07)
        static let oak = Color(red: 0.58, green: 0.43, blue: 0.32)
        static let paper = Color(red: 0.85, green: 0.8, blue: 0.73)
        static let water = Color.teal
        static let rod = Color.brown
        static let flame = Color.orange
        static let posters = [
            [0x102542, 0xff7644, 0xfff0c8], [0xf1dec4, 0xb63232, 0x191f32], [0x222524, 0xb6d762, 0xfdf7de],
            [0x2b1648, 0xff88b8, 0xffe08c],
        ]
        static func rgb(_ n: Int) -> Color {
            Color(red: Double(n >> 16) / 255, green: Double(n >> 8 & 255) / 255, blue: Double(n & 255) / 255)
        }
        static func font(_ size: CGFloat, weight: Font.Weight) -> Font {
            .system(size: size, weight: weight, design: .rounded)
        }
    }
}
