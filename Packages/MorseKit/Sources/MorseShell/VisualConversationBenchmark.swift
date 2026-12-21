/// Fixed inputs only. The target is also a review hint, never injected into the pronoun turns.
public struct VisualConversationBenchmark: Sendable {
    public let category, prompt, target: String
    public var turns: [(String, VisualRoute)] {
        [
            (prompt, .draw), ("Tell me about the \(target).", .explain),
            ("Why is that one important here? Name it in your answer.", .explain),
            ("Highlight it in amber and keep everything else.", .edit),
            ("What did we just change? Name the part.", .explain),
        ]
    }

    public static let cases: [Self] = {
        var items: [Self] = []
        func group(_ category: String, _ examples: [(String, String)]) {
            for (prompt, target) in examples {
                items.append(Self(category: category, prompt: prompt, target: target))
            }
        }
        group(
            "systems",
            [
                ("Draw three servers behind a load balancer", "load balancer"),
                ("Diagram a browser, cache and origin server", "cache"),
                ("Draw a queue feeding two workers", "queue"),
                ("Map an order through payment, packing and shipping", "payment"),
                ("Draw a solar panel connected to a battery and lamp", "battery"),
                ("Sketch a simple circuit with a switch and bulb", "switch"),
                ("Diagram a router linking a laptop and a printer", "router"),
                ("Draw a request through a gateway to a database", "gateway"),
                ("Map a train line with a junction and two destinations", "junction"),
                ("Draw a loop between a sensor, controller and heater", "sensor"),
            ])
        group(
            "engineering",
            [
                ("Animate a piston driven by a crank", "piston"),
                ("Draw an airplane with arrows for lift and thrust", "wing"),
                ("Draw a 3D turbofan engine with a spinning compressor", "compressor"),
                ("Animate a pair of meshing gears", "smaller gear"),
                ("Draw a cutaway of a bicycle pump with a valve", "valve"),
                ("Illustrate a pulley lifting a crate", "pulley"),
                ("Draw the parts of a camera lens with an aperture", "aperture"),
                ("Animate a bicycle chain around two sprockets", "chain"),
                ("Draw a suspension bridge with cables", "cable"),
                ("Show a labeled diagram of a hydraulic jack", "piston"),
            ])
        group(
            "science",
            [
                ("Animate the inner planets around the sun", "Earth"),
                ("Draw a cross section of a leaf with veins", "vein"),
                ("Illustrate the water cycle with clouds", "cloud"),
                ("Draw the path of light through a prism", "prism"),
                ("Sketch an erupting volcano with a magma chamber", "magma chamber"),
                ("Animate a pendulum with an adjustable length", "bob"),
                ("Illustrate a lunar eclipse with a shadow", "shadow"),
                ("Draw a food web with grass, rabbits and foxes", "rabbit"),
                ("Show an interactive airfoil with airflow and lift", "airfoil"),
                ("Draw a beach with incoming waves and a sandbar", "sandbar"),
            ])
        group(
            "data",
            [
                ("Plot sales of 4, 9, 2 and 6 units as bars", "second bar"),
                ("Draw a line chart of 2, 5, 8, 3 kg", "peak"),
                ("Chart temperatures of -8, -4 and -2 °C", "first value"),
                ("Draw a bar chart of 12, 12, 12 seconds", "middle bar"),
                ("Plot 0.1, 0.2 and 0.15 seconds in order", "last point"),
                ("Draw a chart showing 4, 0 and -2 kg", "zero"),
                ("Create a visual calculator for 60 g of rice per serving", "serving"),
                ("Compare two 30 minute schedules in a diagram", "first schedule"),
                ("Draw a bar chart with 90, 2 and 70 km", "shortest bar"),
                ("Plot a line through 3, 1, 4, 1 and 5", "last point"),
            ])
        group(
            "design",
            [
                ("Design a jazz poster with a golden saxophone", "saxophone"),
                ("Illustrate a red sailboat at night", "sail"),
                ("Draw a blue heron standing in a pond", "heron"),
                ("Sketch a paper crane against a dark sky", "crane"),
                ("Design a neon cinema poster with a marquee", "marquee"),
                ("Draw a floor plan of a studio with a north window", "window"),
                ("Map a garden with a central pond and a gate", "pond"),
                ("Sketch a library with a desk and two exits", "desk"),
                ("Draw an isometric kitchen with an island", "island"),
                ("Illustrate a snowy ridge with a cabin at sunset", "cabin"),
            ])
        return items
    }()
}
