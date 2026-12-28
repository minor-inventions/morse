import MorseShell
import SwiftUI

/// Where Morse shows, picked from pictures of him on a display. Automatic depends on the screen, so it
/// shows a MacBook beside one. `PillPosition.place` decides, as it does on the real screens, so a picture can't promise otherwise.
struct PositionChoice: View {
    @Binding var position: PillPosition

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x8) {
            Text("Show Morse").font(Look.rowTitle).accessibilityHidden(true)
            // A narrow window stacks them.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Look.Space.x12) { cards }
                VStack(spacing: Look.Space.x12) { cards }
            }
            Text(position.note).settingsNote().accessibilityHidden(true)
        }
        .padding(.vertical, Look.Space.x12)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Show Morse")
    }

    private var cards: some View {
        ForEach(PillPosition.allCases, id: \.self) { choice in
            PositionCard(choice: choice, picked: choice == position) { position = choice }
        }
    }
}

private struct PositionCard: View {
    let choice: PillPosition
    let picked: Bool
    let pick: () -> Void
    @State private var hovered = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Look.Radius.md, style: .continuous)
        Button(action: pick) {
            VStack(spacing: Look.Space.x6) {
                HStack(alignment: .bottom, spacing: Look.Space.x8) {
                    if choice == .automatic { laptop }
                    display
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, Look.Space.x8)
                .padding(.vertical, Look.Space.x16)
                .background(hovered && !picked ? Look.hover : Look.paper2, in: shape)
                .overlay {
                    shape.strokeBorder(picked ? Look.ink : Look.rule, lineWidth: picked ? 2 : 1)
                }
                Text(choice.title).font(picked ? Look.bodyMedium : Look.body)
                    .foregroundStyle(picked ? Look.ink : Look.quiet)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .accessibilityLabel(choice.title)
        .accessibilityHint(choice.note)
        .accessibilityAddTraits(picked ? .isSelected : [])
    }

    /// The lid over a wider base.
    private var laptop: some View {
        VStack(spacing: 0) {
            MiniScreen(screen: MiniScreen.laptop, position: choice).frame(width: 60, height: 40)
            Capsule().fill(MiniScreen.edge).frame(width: 72, height: 4)
        }
    }

    /// The screen on its stand.
    private var display: some View {
        VStack(spacing: 0) {
            MiniScreen(screen: MiniScreen.monitor, position: choice).frame(width: 80, height: 48)
            Rectangle().fill(MiniScreen.edge).frame(width: 8, height: 4)
            Capsule().fill(MiniScreen.edge).frame(width: 24, height: 2)
        }
    }
}

/// A screen a few points across: its menu bar and Morse, who covers the notch if it has one.
private struct MiniScreen: View {
    static let laptop = PillScreen(
        id: 1, frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
        notch: CGRect(x: 663, y: 950, width: 185, height: 32), menuBar: 33)
    static let monitor = PillScreen(
        id: 2, frame: CGRect(x: 0, y: 0, width: 1920, height: 1080), notch: nil, menuBar: 30)

    static let edge = Look.quiet.opacity(0.5)
    /// The menu bar's depth, and so the notch's and his: he's never deeper than the menu bar at rest.
    private static let menuBar = Look.Space.x6

    let screen: PillScreen
    let position: PillPosition

    /// What he grows out of at the top, or nil at the bottom.
    private var housing: PillHousing? {
        if case .top(let housing) = position.place(on: screen) { housing } else { nil }
    }

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Look.Radius.xs, style: .continuous)
        ZStack(alignment: .top) {
            // Dark paper is as black as he is.
            colorScheme == .dark ? Look.quiet.opacity(0.4) : Look.paper
            Look.selected.frame(height: Self.menuBar)
        }
        .overlay { shape.strokeBorder(Self.edge, lineWidth: 1) }
        // Over the outline, so his black reaches the edge of the screen like the notch's.
        .overlay(alignment: .top) {
            if let housing {
                if housing.camera {
                    morse.frame(width: 28, height: Self.menuBar).background { hanging }
                } else {
                    floating.padding(.top, Self.menuBar + Look.Space.x2)
                }
            }
        }
        .overlay(alignment: .bottom) {
            if housing == nil {
                morse.frame(width: 24, height: 8).background(Look.capsule, in: .capsule)
                    .padding(.bottom, Look.Space.x4)
            }
        }
        .clipShape(shape)
        .accessibilityHidden(true)
    }

    /// Black hanging from the top edge, like the notch.
    private var hanging: some View {
        UnevenRoundedRectangle(
            bottomLeadingRadius: Look.Radius.xs, bottomTrailingRadius: Look.Radius.xs, style: .continuous
        )
        .fill(Look.capsule)
    }

    /// Without a notch, his black face alone, just below the menu bar.
    private var floating: some View {
        HStack(spacing: Look.Space.x2) {
            Capsule().frame(width: 1, height: 2)
            Capsule().frame(width: 1, height: 2)
        }
        .foregroundStyle(Look.capsuleInk)
        .frame(width: 8, height: Self.menuBar)
        .background(Look.capsule, in: .capsule)
    }

    /// His dot and his dash.
    private var morse: some View {
        HStack(spacing: Look.Space.x4) {
            Circle().frame(width: 2, height: 2)
            Capsule().frame(width: 6, height: 4)
        }
        .foregroundStyle(Look.capsuleInk)
    }
}
