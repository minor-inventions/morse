#if DEBUG
    import MorseCompanion
    import MorseShell
    import SwiftUI

    /// Every part of what floats, drawn by the parts themselves: `MORSE_SNAPSHOT_PARTS=1`.
    struct LitSheet: View {
        /// As with Reduce Transparency or Increase Contrast.
        let plain: Bool
        private let light = PillLight()

        var body: some View {
            VStack(alignment: .leading, spacing: Look.Space.x32) {
                if !plain {
                    row("Light", "Something is going on. Its color says how it went.") {
                        glow(.listening, "White", "almost always")
                        glow(.assistant(.ended(.done, "")), "Green", "a task is finished")
                        glow(.assistant(.ended(.failed, "")), "Amber", "a problem")
                    }
                }
                row(
                    plain ? "Buttons" : "Glass",
                    plain
                        ? "Solid. Brighter, more to press."
                        : "Dark on top, clear at the bottom. More light, more to press."
                ) {
                    named("Still", "read it") { Text("Not now").litButton(.still) }
                    named("Press", "a button") { Text("Next →").litButton() }
                    named("Ready", "press this next") { Text("Ask Morse").litButton(.ready) }
                    named("Counting down", "it presses itself") {
                        Text("Send").litInk(.ready, else: Look.capsule).frame(width: 130, height: 28)
                            .background { CountdownFill(remaining: 2) }
                    }
                    named("Field", "you write here, so it’s solid") {
                        Text("Message Morse").foregroundStyle(Look.capsuleInk.opacity(0.6))
                            .padding(.horizontal, Look.Space.x12).frame(width: 170, height: 36, alignment: .leading)
                            .background(Lit.field, in: Capsule())
                    }
                }
                row("Morse", plain ? "White." : "So full of light he’s white, until it turns green or amber.") {
                    morse(.offer, .rest, "Here")
                    morse(.listening, .listening, "Listening")
                    morse(.working, .thinking, "Working")
                    morse(.pasted, .landed, "Pasted", smiling: true)
                    morse(.assistant(.ended(.done, "")), .landed, "Done", smiling: true)
                    morse(.assistant(.ended(.failed, "")), .rest, "Problem")
                }
                row("Marks", "White, unless it’s how something went.") {
                    named("Voice") {
                        LitTrace(levels: [0.3, 0.5, 0.9, 0.6, 0.8, 0.4, 0.7], listening: true, still: true)
                            .frame(width: 120, height: 28)
                    }
                    named("Done") { PillBadge(badge: .done) }
                    named("Problem") { PillBadge(badge: .problem) }
                    named("Stopped") { PillBadge(badge: .stopped) }
                    named("Locked") { PillBadge(badge: .lock) }
                }
                row("Words", "White. Links are underlined and the best choice is bold.") {
                    VStack(alignment: .leading, spacing: Look.Space.x16) {
                        Request(text: "Which plan should I pick?", lift: false)
                        ActivityLabel(status: .waiting, targets: [])
                        ActivityLabel(status: .stopped, targets: [])
                        ActivityLabel(status: .failed, targets: [])
                    }
                    .font(Look.detailLabel).frame(width: 300, alignment: .leading)
                    RichChatAnswer(text: Self.answer, animate: false).frame(width: 520)
                    Spacer(minLength: 0)
                }
                row("Drawings", "A picture has its own colors. These are for what it points out.") {
                    swatch(Look.visualLine, "Lines", "the light’s white")
                    swatch(Look.Artwork.gold, "Look here", "the part in question")
                    swatch(Look.visualOffline, "Problem", "the part that’s broken")
                }
            }
            .padding(Look.Space.x32)
            .frame(width: 1000, alignment: .leading)
            .foregroundStyle(Look.capsuleInk)
            .background(.black)
            .environment(\.lit, scene(.offer))
            .environment(\.colorScheme, .dark)
        }

        private static let link = "https://example.com/plans"  // network-ok: only drawn, never opened
        private static let answer = """
            1. Open **Settings**
            2. Choose a plan

            I’d pick **Team**. The [plan page](\(link)) has both.

            | Plan | Price | Seats |
            | --- | ---: | ---: |
            | Solo | $8 | 1 |
            | Team | $20 | 5 |
            """

        private func scene(_ face: NotchFace) -> Lit.Scene? {
            plain ? nil : Lit.Scene(mood: PillMood(face), light: light)
        }

        private func row(_ title: String, _ rule: String, @ViewBuilder _ parts: () -> some View) -> some View {
            VStack(alignment: .leading, spacing: Look.Space.x16) {
                HStack(alignment: .firstTextBaseline, spacing: Look.Space.x12) {
                    Text(title).font(Look.section)
                    Text(rule).font(Look.reading).opacity(0.6)
                }
                HStack(alignment: .top, spacing: 0) { parts() }
            }
        }

        private func named(_ name: String, _ note: String? = nil, @ViewBuilder _ part: () -> some View) -> some View {
            VStack(spacing: Look.Space.x8) {
                part().font(Look.bodyMedium).frame(height: 44)
                Text(name).font(Look.label)
                if let note { Text(note).font(Look.callout).opacity(0.6) }
            }
            .frame(maxWidth: .infinity)
        }

        private func glow(_ face: NotchFace, _ name: String, _ note: String) -> some View {
            let size = CGSize(width: 220, height: 44), mood = PillMood(face)
            return named(name, note) {
                LitGlow(
                    size: size, corner: 22, solid: 14, lit: 1, away: 60, above: 30,
                    frame: LitFrame(mood: mood, meant: mood, light: PillLight(), still: true)
                )
                .frame(width: size.width, height: size.height, alignment: .top)
            }
            .padding(.bottom, Look.Space.x8)
        }

        private func morse(
            _ face: NotchFace, _ expression: CompanionExpression, _ name: String, smiling: Bool = false
        ) -> some View {
            var pose = CompanionPose()
            pose.smiling = smiling
            return named(name) {
                MorseFace(height: 32, expression: expression, pose: pose, reduceOverride: true)
                    .modifier(LitMorse(height: 32))
            }
            .environment(\.lit, scene(face))
        }

        private func swatch(_ color: Color, _ name: String, _ note: String) -> some View {
            named(name, note) { Capsule().fill(color).frame(width: 120, height: 6) }
        }

        @MainActor static func save(into folder: URL) -> Bool {
            [false, true].allSatisfy { plain in
                let renderer = ImageRenderer(content: LitSheet(plain: plain))
                renderer.scale = 2
                guard let image = renderer.cgImage,
                    let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
                else { return false }
                return (try? png.write(to: folder.appendingPathComponent(plain ? "parts-plain.png" : "parts.png")))
                    != nil
            }
        }
    }
#endif
