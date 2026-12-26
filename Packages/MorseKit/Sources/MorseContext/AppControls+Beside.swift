import CoreGraphics

extension AppControls {
    /// A piece of a window's plain text and where it is, in global points.
    public struct Word: Sendable, Equatable {
        public let text: String
        public let frame: CGRect

        public init(_ text: String, frame: CGRect) { (self.text, self.frame) = (text, frame) }
    }

    /// Texts kept beside a control.
    static let besides = 2

    /// `controls`, each one that shares its name with another ("Star" on every row, "Add to cart" under
    /// every product), or that lacks one like others of its kind, with the text that's its own: what tells a person which is which.
    /// A piece of text belongs to the nearest of them, or to the one on its own line if that's about as near. It
    /// belongs to none when it's level with one and right above or below another, or when it's under one and
    /// could as well head the next: a wrong name is worse than no name. Labels come before what they label, so text
    /// under a control counts as three times as far. A control inside a named one (a tab's Close, a row's
    /// Star) is told by that name alone, and a name around several of them tells none apart.
    public static func telling(_ controls: [AppControl], by words: [Word]) -> [AppControl] {
        func name(_ control: AppControl) -> String { control.role + " " + (control.label ?? "") }
        let groups = Dictionary(grouping: controls.indices.filter { !controls[$0].secure }) { name(controls[$0]) }
        let shared = groups.filter { $0.value.count > 1 }
        let alone = Set(groups.values.filter { $0.count == 1 }.compactMap(\.first))
        let texts =
            words
            + alone.sorted().compactMap { index in
                controls[index].label.map { Word($0, frame: controls[index].frame) }
            }
        var told = controls
        for (_, group) in shared {
            let label = controls[group[0]].label
            var own: [Int: [(text: String, distance: CGFloat)]] = [:]
            var within: [Int: Word] = [:]
            for word in texts where word.text != label && !word.text.isEmpty {
                let inside = group.filter {
                    word.frame.contains(CGPoint(x: controls[$0].frame.midX, y: controls[$0].frame.midY))
                }
                if let index = inside.first {
                    if inside.count == 1, word.frame.width < within[index]?.frame.width ?? .infinity {
                        within[index] = word
                    }
                    continue
                }
                let near = group.map { ($0, distance(from: controls[$0].frame, to: word.frame)) }
                    .sorted { $0.1 < $1.1 }
                guard let nearest = near.first else { continue }
                let level = near.first { sameLine(controls[$0.0].frame, word.frame) }
                let (index, distance) = level ?? nearest
                let rival = near.contains { other, gap in
                    guard other != index else { return false }
                    let inColumn = sameColumn(controls[other].frame, word.frame)
                    return gap * 4 < distance || inColumn && gap < max(distance, 8) * 4
                }
                if level != nil, rival { continue }
                let heads = near.first { $0.0 != index && controls[$0.0].frame.minY >= word.frame.maxY }
                if word.frame.minY >= controls[index].frame.maxY, let heads, heads.1 < distance * 2.5 { continue }
                own[index, default: []].append((word.text, distance))
            }
            for (index, word) in within { told[index].beside = [word.text] }
            for (index, texts) in own where within[index] == nil {
                var kept: [String] = []
                for (text, _) in texts.sorted(by: { $0.distance < $1.distance })
                where kept.count < besides && !kept.contains(text) { kept.append(text) }
                told[index].beside = kept
            }
        }
        return told
    }

    private static func sameLine(_ control: CGRect, _ text: CGRect) -> Bool {
        control.minY < text.maxY && text.minY < control.maxY
    }

    private static func sameColumn(_ control: CGRect, _ text: CGRect) -> Bool {
        control.minX < text.maxX && text.minX < control.maxX
    }

    private static func distance(from control: CGRect, to text: CGRect) -> CGFloat {
        let across = max(0, text.minX - control.maxX, control.minX - text.maxX)
        let above = max(0, control.minY - text.maxY)
        let below = max(0, text.minY - control.maxY) * 3
        return (across * across + above * above + below * below).squareRoot()
    }
}
