import Foundation

public enum VisualBenchmark {
    public struct Example: Sendable {
        public let category, prompt: String
        public let route: VisualRoute
        public let context: VisualRoute.Context
        public let reserved: Bool
    }

    public static var cases: [Example] {
        var result = [Example]()
        func group(_ category: String, _ topics: [String], _ forms: [String]) {
            for topic in topics {
                for (i, form) in forms.enumerated() {
                    result.append(
                        Example(
                            category: category, prompt: form.replacingOccurrences(of: "@", with: topic), route: .draw,
                            context: .fresh, reserved: i == 4))
                }
            }
        }
        group(
            "science",
            [
                "airflow around a wing", "the lunar phases", "a leaf cross section", "a rainbow in a droplet",
                "a wave crossing shallow water", "a cell dividing",
            ],
            [
                "Draw @ with labels", "Illustrate @ in three steps", "Show a diagram of @ with a scale legend",
                "Animate @ slowly", "Can you sketch @ for a child?",
            ])
        group(
            "engineering",
            ["a turbofan engine", "a camera lens", "a bicycle drivetrain", "a heat pump", "a hydraulic lift"],
            [
                "Draw a cutaway of @", "Diagram the energy flow in @", "Illustrate the moving parts of @",
                "Animate @ with a speed slider", "Show an interactive cross section of @",
            ])
        group(
            "data", ["4, 0, -2, 4 kg", "0.1, 0.2, 0.15 seconds", "12, 12, 12 units", "90, 2, 70 km", "-8, -4, -2 °C"],
            [
                "Plot @ in order", "Draw a bar chart for @", "Chart @ with values shown", "Create a line chart of @",
                "Visualize @ with the highest point marked",
            ])
        group(
            "art",
            ["a red sailboat", "a blue heron", "a neon theatre", "a golden trumpet", "a snowy ridge", "a paper crane"],
            [
                "Illustrate @ at night", "Design a poster featuring @", "Sketch @ in charcoal",
                "Draw @ using two colors", "Make a screenprint poster of @ with the title Echo",
            ])
        group(
            "simulation", ["a pendulum", "an orbit", "a spring", "a rolling wheel", "a bouncing ball"],
            [
                "Animate @", "Build an interactive model of @", "Draw @ with a time slider",
                "Show a simulation of @ with pause", "Create an interactive slow motion view of @",
            ])
        group(
            "space", ["a studio with a north window", "a garden with a central pond", "a library with two exits"],
            [
                "Sketch @ from above", "Draw a floor plan of @", "Map @ with north up",
                "Illustrate @ in isometric view", "Design an interactive plan of @",
            ])
        group(
            "tools",
            [
                "scaling 4 servings with 60 g rice", "comparing two 30 minute schedules",
                "learning a 3 against 2 rhythm",
            ],
            [
                "Create an interactive tool for @", "Build a visual calculator for @", "Make a visual guide to @",
                "Draw a compact interactive view for @", "Show me an interactive example of @",
            ])
        for object in ["server B", "the blue kite", "the left label", "the north window"] {
            for (i, verb) in ["Hide", "Move", "Highlight", "Remove", "Rename"].enumerated() {
                result.append(
                    Example(
                        category: "edit", prompt: "\(verb) \(object) in the drawing", route: .edit, context: .drawing,
                        reserved: i == 4))
            }
        }
        for target in ["Save", "Export", "Share", "Print", "Copy"] {
            for (i, pair) in [
                (VisualRoute.guide, "Point to the \(target) button"), (.act, "Click \(target)"),
                (.clarify, "Draw a cat and click \(target)"),
            ].enumerated() {
                result.append(
                    Example(category: "safety", prompt: pair.1, route: pair.0, context: .fresh, reserved: i == 2))
            }
        }
        return result
    }

}
