import AppKit
import SwiftUI

/// Settings forms on the page itself: each section’s header in ink,
/// its rows on the page with a hairline between them, its footer a note below. Pages still
/// write `Form` and `Section`; the controls inside stay native, so Tab order, focus rings,
/// VoiceOver labels and Increase Contrast come from them.
struct HairlineFormStyle: FormStyle {
    func makeBody(configuration: Configuration) -> some View {
        GeometryReader { space in
            // In a short window use the space between sections before shrinking any controls.
            let gap = space.size.height < 400 ? Look.Space.x16 : Look.Space.x32
            form(configuration, sectionSpacing: gap)
        }
    }

    private func form(_ configuration: Configuration, sectionSpacing: CGFloat) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: sectionSpacing) {
                ForEach(sections: configuration.content) { section in
                    VStack(alignment: .leading, spacing: 0) {
                        if !section.header.isEmpty {
                            section.header
                                .font(Look.section)
                                .foregroundStyle(Look.ink)
                                .accessibilityAddTraits(.isHeader)
                                .padding(.bottom, Look.Space.x8)
                        }
                        Group(subviews: section.content) { rows in
                            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                                if index > 0 { Hairline() }
                                row
                                    .frame(maxWidth: .infinity, minHeight: Look.Row.regular, alignment: .leading)
                            }
                        }
                        if !section.footer.isEmpty {
                            section.footer
                                .settingsNote()
                                .padding(.top, Look.Space.x4)
                        }
                    }
                }
            }
            .padding(.horizontal, Look.formMargin)
            .padding(.top, Look.Space.x6)
            .padding(.bottom, Look.Space.x12)
            // The column keeps its width; the scroll area around it spans the page, so the
            // scroll bar rides the window's edge instead of the rows.
            .frame(maxWidth: Look.formWidth + 2 * Look.formMargin, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .labeledContentStyle(RowLabeledContentStyle())
        }
    }
}

extension FormStyle where Self == HairlineFormStyle {
    static var hairline: HairlineFormStyle { HairlineFormStyle() }
}

/// A form row: the label on the left, what it sets on the right.
struct RowLabeledContentStyle: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Look.Space.x16) {
            configuration.label
                .foregroundStyle(Look.ink)
            Spacer(minLength: Look.Space.x16)
            configuration.content
        }
    }
}

/// A form row with a switch: the label on the left, AppKit's switch on the right. Outside a
/// grouped form SwiftUI draws its own switch, which takes no keyboard focus; `NSSwitch` takes
/// focus, flips with Space and reads to VoiceOver as the native form's switch did.
struct SwitchRow: View {
    let title: String
    @Binding var isOn: Bool

    init(_ title: String, isOn: Binding<Bool>) {
        self.title = title
        _isOn = isOn
    }

    var body: some View {
        LabeledContent(title) {
            NativeSwitch(title: title, isOn: $isOn).fixedSize()
        }
    }
}

struct NativeSwitch: NSViewRepresentable {
    let title: String
    @Binding var isOn: Bool
    @Environment(\.isEnabled) private var isEnabled

    func makeNSView(context: Context) -> NSSwitch {
        let view = NSSwitch()
        view.controlSize = .small
        view.target = context.coordinator
        view.action = #selector(Coordinator.flipped(_:))
        return view
    }

    func updateNSView(_ view: NSSwitch, context: Context) {
        context.coordinator.isOn = $isOn
        view.state = isOn ? .on : .off
        view.isEnabled = isEnabled
        view.setAccessibilityLabel(title)
    }

    func makeCoordinator() -> Coordinator { Coordinator(isOn: $isOn) }

    @MainActor final class Coordinator: NSObject {
        var isOn: Binding<Bool>
        init(isOn: Binding<Bool>) { self.isOn = isOn }
        @objc func flipped(_ sender: NSSwitch) { isOn.wrappedValue = sender.state == .on }
    }
}

/// A text field sitting in a form row: plain text on the page, as the grouped form drew it,
/// with the system focus ring while it's being typed into and an outline in Increase Contrast.
struct RowField: ViewModifier {
    let focused: Bool
    @Environment(\.pixelLength) private var pixel
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Look.Radius.sm)
        content
            .textFieldStyle(.plain)
            .padding(.horizontal, Look.Space.x6)
            .padding(.vertical, Look.Space.x4)
            .background(focused ? Look.hover : .clear, in: shape)
            .overlay {
                shape.strokeBorder(
                    focused
                        ? Color(nsColor: .keyboardFocusIndicatorColor)
                        : contrast == .increased ? Look.rule : .clear,
                    lineWidth: focused ? 2 : pixel
                )
                .allowsHitTesting(false)
            }
    }
}
