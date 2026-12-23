#if DEBUG
    import MorseVisuals
    import SwiftUI

    extension SnapshotDriver {
        /// Compare the actual renderer at fixed times, independent of capture or machine speed.
        func revealFrames(_ folder: URL, crank: Flow) throws {
            func decode(_ text: String) throws -> Flow {
                var stream = FlowStream()
                try stream.append(Data(text.utf8))
                return try stream.finish()
            }
            let gears = try decode(
                #"{"kind":"gears","title":"Gear train","summary":"Each gear reverses direction.","values":[16,24,32]}"#)
            let assembly = try decode(
                #"{"kind":"assembly","title":"Shaft","summary":"The shaft links the rotors.","parts":[{"shape":"rotor","label":"Fan","radius":1.2},{"shape":"disc","label":"Hub","radius":0.6},{"shape":"gear","label":"Drive","radius":0.9}]}"#
            )
            for flow in [crank, gears, assembly] {
                guard let scene = flow.scene else { throw VisualError.invalid }
                func render(_ time: Double, _ style: VisualReveal, animated: Bool = true) throws -> CGImage {
                    let surface = SceneSurface(
                        scene: scene, value: scene.initial, animate: animated,
                        frame: VisualFrame(), reveal: style)
                    guard
                        let image = ImageRenderer(content: surface.canvas(time).background(Look.visualSurface)).cgImage
                    else { throw VisualError.invalid }
                    return image
                }
                func pixels(_ image: CGImage) throws -> Data {
                    guard let bytes = image.dataProvider?.data else { throw VisualError.invalid }
                    return bytes as Data
                }
                // Allow subpixel variation in antialiasing across independent renders.
                func changed(_ a: Data, _ b: Data) -> Int {
                    zip(a, b).reduce(0) { n, pair in n + (abs(Int(pair.0) - Int(pair.1)) > 8 ? 1 : 0) }
                }
                var last: Data?
                var report = ""
                for ms in [160, 410, 710, 950] {
                    let t = Double(ms) / 1000
                    let image = try render(t, .assembly)
                    guard let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
                    else { throw VisualError.invalid }
                    try png.write(to: folder.appendingPathComponent("reveal-\(scene.kind.rawValue)-\(ms).png"))
                    let frame = try pixels(image)
                    let normal = try pixels(render(t, .immediate))
                    let delta = changed(frame, normal)
                    let still = try pixels(render(t, .assembly, animated: false))
                    let disabled = changed(still, normal)
                    let motion = last.map { changed($0, frame) } ?? frame.count
                    report += "\(ms) reveal \(delta) disabled \(disabled) motion \(motion)\n"
                    try Data(report.utf8).write(to: folder.appendingPathComponent("reveal-\(scene.kind.rawValue).txt"))
                    guard motion > 500, disabled < 100, ms == 950 ? delta < 100 : delta > 500
                    else { throw VisualError.invalid }
                    last = frame
                }
            }
        }

        func captureReveal(_ folder: URL) async throws {
            model.showPill()
            for (index, delay) in [180, 310, 520].enumerated() {
                try await Task.sleep(for: .milliseconds(delay))
                save(model.pill.window, to: folder.appendingPathComponent("reveal-chat-\(index).png"))
            }
        }
    }
#endif
