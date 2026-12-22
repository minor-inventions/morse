import MorseCompanion
import MorseShell
import SwiftUI

/// Keep the pill footprint fixed while the companion takes a breath or nods.
struct PillCompanion: View {
    let expression: CompanionExpression
    var reduceOverride: Bool?

    var body: some View {
        MorseFace(height: 11, expression: expression, reduceOverride: reduceOverride)
            .frame(width: 14.5)
            .accessibilityHidden(true)
    }
}
