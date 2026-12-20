import MorseDesign
import SwiftUI

public struct MorseMark: View {
    let height: CGFloat
    let expression: CompanionExpression
    let beat: CompanionBeat
    let levels: VoiceLevels?

    public init(
        height: CGFloat = MorseBrand.head.height, expression: CompanionExpression = .rest,
        beat: CompanionBeat = CompanionBeat(), levels: VoiceLevels? = nil
    ) {
        self.height = height
        self.expression = expression
        self.beat = beat
        self.levels = levels
    }

    public var body: some View {
        let scale = height / MorseBrand.head.height
        HStack(spacing: MorseBrand.gap * scale) {
            if let levels {
                VoiceBars(levels: levels)
            } else {
                Circle()
                    .frame(width: MorseBrand.dot * scale, height: MorseBrand.dot * scale)
                    .offset(y: beat.dot * scale)
            }
            MorseFace(height: height, expression: expression, beat: beat, blinks: expression == .rest)
        }
    }
}

public struct VoiceBars: View {
    private nonisolated static let resting: CGFloat = 5.5
    private nonisolated static let middleRange: CGFloat = 14
    public nonisolated static let peakHeight = resting + middleRange

    let levels: VoiceLevels

    public init(levels: VoiceLevels) {
        self.levels = levels
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public var body: some View {
        HStack(spacing: 2.5) {
            bar(levels.first, range: 10)
            bar(levels.middle, range: Self.middleRange)
            bar(levels.last, range: 10)
        }
        .frame(height: Self.peakHeight.rounded(.up))
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.13), value: levels)
        .accessibilityHidden(true)
    }

    private func bar(_ level: UInt8, range: CGFloat) -> some View {
        MeterBar(width: 3.5, resting: Self.resting, range: range, level: CGFloat(level) / 10)
    }
}
