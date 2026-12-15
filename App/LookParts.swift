import SwiftUI

/// Shared parts built only from `Look`'s tokens (ADR 0061).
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

/// A window's sidebar and page on one surface, split by a hairline that runs the full height
/// (ADR 0063). The main window reserves its own line for the wordmark.
struct SidebarLayout<Sidebar: View, Page: View>: View {
    /// The page's name, or nil for a page that draws its own `PageBar` with controls.
    let title: String?
    let appName: String
    var showsMark = false
    @ViewBuilder let sidebar: Sidebar
    @ViewBuilder let page: Page

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: Look.Space.x6) {
                    if showsMark { Mark.idle.view(height: Look.Space.x16).accessibilityHidden(true) }
                    Text(appName).font(showsMark ? Look.display : Look.barTitle)
                }
                .foregroundStyle(Look.ink)
                .padding(.leading, showsMark ? Look.Space.x20 : Look.windowButtonsWidth)
                .frame(height: showsMark ? Look.Space.x32 : Look.titleRow)
                .padding(.top, showsMark ? Look.titleRow : 0)
                .padding(.bottom, showsMark ? Look.Space.x12 : 0)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                sidebar
            }
            .frame(width: Look.sidebarWidth, alignment: .leading)
            .frame(maxHeight: .infinity, alignment: .top)
            VerticalHairline()
            page
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .overlay(alignment: .topLeading) {
                    if let title {
                        GeometryReader { space in
                            PageBar(title: title, leading: Look.inset(for: space.size.width)) { EmptyView() }
                        }
                        .frame(height: Look.titleRow)
                        .allowsHitTesting(false)
                    }
                }
        }
        .background(Look.surface)
        .ignoresSafeArea(.container, edges: .top)
        .toolbarBackground(.hidden, for: .windowToolbar)
    }
}

/// The page's top row: its name, then the page's own small controls, as quiet icons.
struct PageBar<Controls: View>: View {
    let title: String
    let leading: CGFloat
    @ViewBuilder let controls: Controls

    var body: some View {
        HStack(spacing: Look.Space.x4) {
            Text(title)
                .font(Look.barTitle)
                .foregroundStyle(Look.ink)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
                .padding(.trailing, Look.Space.x4)
            controls
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .menuStyle(.button)
                .foregroundStyle(Look.quiet)
                .frame(minWidth: Look.hitTarget, minHeight: Look.hitTarget)
        }
        .padding(.leading, leading)
        .frame(height: Look.titleRow)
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
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Label {
                Text(title).lineLimit(1)
            } icon: {
                Image(systemName: symbol).frame(width: Look.Space.x16 + Look.Space.x2)
            }
            .fontWeight(selected ? .medium : .regular)
            .foregroundStyle(selected ? Look.ink : Look.quiet)
            .padding(.horizontal, Look.Space.x8)
            .frame(maxWidth: .infinity, minHeight: Look.Row.navigation, alignment: .leading)
            .background(
                selected ? Look.selected : hovered ? Look.hover : Color.clear,
                in: .rect(cornerRadius: Look.Radius.sm)
            )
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
    init(_ title: String) { text = Text(title) }

    var body: some View {
        HStack(spacing: Look.Space.x8) {
            text
                .font(Look.sectionLabel)
                .foregroundStyle(Look.quiet)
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
        font(.callout)
            .lineSpacing(2)
            .foregroundStyle(Look.quiet)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A section's heading over a group of rows, lined up with the rows' text as a grouped
/// Form does.
struct SectionTitle: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .font(Look.section)
            .foregroundStyle(Look.ink)
            .padding(.leading, Look.Row.inset)
            .accessibilityAddTraits(.isHeader)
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
    @Environment(\.pixelLength) private var pixel
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        Text(label)
            .padding(.horizontal, Look.Space.x8)
            .padding(.vertical, 1)  // the cap hugs the text, like a key
            .background(Look.paper2, in: .rect(cornerRadius: Look.Radius.sm))
            .overlay {
                RoundedRectangle(cornerRadius: Look.Radius.sm)
                    .strokeBorder(contrast == .increased ? Look.quiet : Look.rule, lineWidth: pixel)
            }
            .overlay(alignment: .bottom) {
                // The key's front edge.
                UnevenRoundedRectangle(bottomLeadingRadius: Look.Radius.sm, bottomTrailingRadius: Look.Radius.sm)
                    .fill(Look.rule)
                    .frame(height: 2)
            }
            .accessibilityLabel(label)
    }
}
