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

/// The name at the top of a sidebar: a title, with room above and below it.
struct SidebarTitle: View {
    var title = "Morse"
    var showsMark = true

    var body: some View {
        HStack(spacing: Look.Space.x8) {
            if showsMark {
                Mark.idle.view(height: 17).accessibilityHidden(true)
            }
            Text(title).font(Look.display).tracking(Look.displayTracking)
        }
        .foregroundStyle(Look.ink)
        .frame(minHeight: Look.headerHeight)
        .accessibilityAddTraits(.isHeader)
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
