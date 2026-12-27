import SwiftUI

/// The newest voice level, read here so that 20 levels a second redraw only what's inside, not the view around it.
struct Heard<Content: View>: View {
    let model: PillPanel.Model
    @ViewBuilder let content: (Double) -> Content

    var body: some View { content(model.levels.last ?? 0) }
}
