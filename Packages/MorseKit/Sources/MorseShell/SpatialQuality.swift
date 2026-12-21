import Foundation

/// Fixed repair messages only. Never reflect arbitrary worker output into a planner request.
public enum SpatialQuality: String, Codable, Error, Sendable {
    case control, stages, visibility, motion, slider, assembly, joint, rewind

    public var guidance: String {
        switch self {
        case .control:
            "Restore the original slider name, units and behavior. Show the requested change at the default setting."
        case .stages:
            "Give every stage a distinct short name followed by a colon and explanation. Match each name to a visible userData.label at the part center. Keep every anchor in frame across time and slider extremes. Pull back the camera if needed."
        case .assembly:
            "Each stage needs visible geometry. Assign userData.part matching the stage name to its complete mesh group, including moving children. Check visibility in isolation."
        case .joint:
            "Each userData.joint must occur exactly twice on distinct bodies. Keep each marker fixed in local space on its own moving body. Move the bodies so their markers coincide at all times and slider settings."
        case .visibility:
            "Keep the entire moving assembly in frame throughout its travel. Center the camera on the full range of motion and maintain contrast against the background."
        case .rewind:
            "Rewinding must reproduce the original image. Create all objects and random data once in build. Set absolute transforms, opacity and colors from time and sliders every frame. Never accumulate changes."
        case .motion: "Make the moving parts clearly visible at the default setting. Increase their size or contrast."
        case .slider: "Make the slider visibly affect the subject at 35% versus 100%, even in a short animation."
        }
    }

    public static func retainedControl(_ control: String?, request: String) -> String? {
        let text = request.lowercased().split(whereSeparator: { !$0.isLetter }).joined(separator: " ")
        let changes = ["replace", "rename", "switch", "repurpose", "add"]
        for noun in ["slider", "knob", "control to", "control for", "control from"] {
            if changes.contains(where: { verb in
                [" ", " the ", " a ", " this "].contains { text.contains(verb + $0 + noun) }
            }) {
                return nil
            }
        }
        if [
            "slider instead", "slider to ", "slider from ", "slider control ", "slider adjust ", "knob to ",
            "control to ", "let me control", "let me adjust",
        ].contains(where: text.contains) {
            return nil
        }
        return control
    }

    public static func check(control: String, retained: String?, stages: [String]) throws -> [String] {
        if let retained, retained.caseInsensitiveCompare(control) != .orderedSame { throw Self.control }
        var labels = [String]()
        for line in stages {
            let parts = line.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            let label = parts[0].trimmingCharacters(in: .whitespaces)
            guard parts.count == 2, (1...24).contains(label.count), !labels.contains(label),
                !parts[1].allSatisfy(\.isWhitespace)
            else { throw Self.stages }
            labels.append(label)
        }
        return labels
    }
}
