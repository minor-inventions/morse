import ActivityKit
import AppIntents
import MorseCompanion
import MorseDesign
import SwiftUI
import WidgetKit

@main
struct MorseLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: MorseActivity.self) { context in
            let status = context.isStale ? MorseActivity.ContentState.stopped : context.state
            ActivityStatus(status: status)
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                .activityBackgroundTint(MorsePalette.activity)
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let status = context.isStale ? MorseActivity.ContentState.stopped : context.state
            let island = DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) {
                    ActivityStatus(status: status)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                }
            } compactLeading: {
                IslandFace(status: status, folds: context.attributes.folds)
            } compactTrailing: {
                VoiceBars(levels: status.levels).foregroundStyle(MorsePalette.capsuleInk)
            } minimal: {
                IslandFace(status: status, folds: context.attributes.folds, minimal: true)
            }
            return context.attributes.folds ? island.contentMargins(.all, 0, for: .compactLeading) : island
        }
    }
}

/// Only the compact side Island turns the face upright. In either minimal circle,
/// let iOS center the horizontal face at its natural size.
private struct IslandFace: View {
    let status: MorseActivity.ContentState
    let folds: Bool
    var minimal = false

    var body: some View {
        if minimal {
            face(vertical: false, height: 15)
        } else if #available(iOS 27, *), folds {
            SideReader { side in
                // Along the top he shares a shorter Island with the bars, so he's smaller than on other iPhones. Its
                // round end cuts off this region's leading edge, so he sits past the middle.
                face(vertical: side, height: side ? nil : 16).offset(x: side ? 0 : 4)
            }
        } else {
            face(vertical: false)
        }
    }

    private func face(vertical: Bool, height: CGFloat? = nil) -> some View {
        let usual = MorseFace.height(matchingMeter: VoiceBars.peakHeight, vertical: vertical)
        return MorseFace(height: height ?? usual, vertical: vertical, expression: status.expression)
            .environment(\.companionGesturesEnabled, false)
            .foregroundStyle(MorsePalette.capsuleInk)
            .accessibilityElement()
            .accessibilityLabel("Morse, \(status.label)")
    }
}

/// Whether a Duo's Island is on the side. isDynamicIslandLimitedInWidth is true along the top too, so this goes by the
/// points iOS gives: 42 by 35 on the side and 35 by 42 along the top.
@available(iOS 27, *)
private struct SideReader<Content: View>: View {
    @Environment(\.isDynamicIslandLimitedInWidth) private var narrow
    @ViewBuilder let content: (Bool) -> Content

    var body: some View {
        if !narrow {
            content(false)
        } else {
            GeometryReader { space in
                content(space.size.width > space.size.height)
                    .frame(width: space.size.width, height: space.size.height)
            }
        }
    }
}

private struct ActivityStatus: View {
    let status: MorseActivity.ContentState

    var body: some View {
        HStack(spacing: 16) {
            MorseMark(height: 36, expression: status.expression, levels: status.levels)
                .environment(\.companionGesturesEnabled, false)
                .accessibilityHidden(true)
            Text(status.label).font(.headline).lineLimit(3).minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity, alignment: .leading)
            if !status.ended {
                Button(intent: StopMorse()) {
                    Image(systemName: "stop.fill").font(.system(size: 15, weight: .semibold))
                        .frame(width: 40, height: 40)
                        .background(MorsePalette.capsuleInk.opacity(0.16), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Stop")
            }
        }
        .foregroundStyle(MorsePalette.capsuleInk)
    }
}

private extension MorseActivity.ContentState {
    var label: String {
        switch self {
        case .listening: "Listening…"
        case .processing: "Finishing…"
        case .thinking: "Thinking…"
        case .working(let text), .done(let text), .review(let text): text
        case .stopped: "Return to Morse"
        }
    }

    var expression: CompanionExpression {
        switch self {
        case .listening: .listening
        case .processing: .processing
        case .thinking: .thinking
        case .working: .working
        case .done: .landed
        case .stopped, .review: .rest
        }
    }
}
