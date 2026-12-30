import MorseDesign
import SwiftUI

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
    /// The practice sheet and the examples on the welcome screen share the same paper.
    enum SetupStyle {
        static let mint = Color(red: 0.89, green: 0.94, blue: 0.91)
        static let pine = Color(red: 0.14, green: 0.44, blue: 0.34)
        static let lavender = Color(red: 0.93, green: 0.91, blue: 0.97)
        static let iris = Color(red: 0.36, green: 0.32, blue: 0.68)
        static let paperRadius: CGFloat = 22
        static let optionRadius: CGFloat = 16
        static let paperInset = Space.x32 + Space.x4
        static let sectionGap = Space.x24 + Space.x4
        static let contentGap = Space.x16 + Space.x2
        static let actionInset = Space.x20 + Space.x2
        static let actionWidth: CGFloat = 164
        static let actionHeight: CGFloat = 48
        static let optionIcon = Font.system(size: 18)
        static let previewIcon = Font.system(size: 20)
    }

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
