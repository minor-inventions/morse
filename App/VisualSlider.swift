import SwiftUI

struct VisualSlider: NSViewRepresentable {
    let title: String
    let range: ClosedRange<Double>
    @Binding var value: Double

    @MainActor final class Coordinator: NSObject {
        var binding: Binding<Double>
        init(_ binding: Binding<Double>) { self.binding = binding }
        @objc func change(_ slider: NSSlider) {
            binding.wrappedValue = slider.doubleValue.rounded()
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator($value) }

    func makeNSView(context: Context) -> NSSlider {
        let slider = NSSlider(
            value: value, minValue: range.lowerBound, maxValue: range.upperBound,
            target: context.coordinator, action: #selector(Coordinator.change(_:)))
        slider.isContinuous = true
        slider.trackFillColor = NSColor(Look.capsuleInk)
        slider.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return slider
    }

    func updateNSView(_ slider: NSSlider, context: Context) {
        context.coordinator.binding = $value
        slider.setAccessibilityLabel(title)
        slider.minValue = range.lowerBound
        slider.maxValue = range.upperBound
        slider.doubleValue = value
    }
}
