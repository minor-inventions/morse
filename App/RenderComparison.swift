#if DEBUG
    import AppKit
    import MorseModels
    import MorseShell
    import MorseVisuals

    extension AppModel {
        /// Re-render fixed synthetic programs. Both sides get the same JPEG pass before the blind vote.
        func renderComparison(_ requests: [String], base: URL, folder: URL, planner: any Planner) async {
            let revision = assistant.selectionRevision
            var report = planner.provider + " " + planner.model + "\n"
            func note(_ line: String) {
                report += line + "\n"
                try? Data(report.utf8).write(to: folder.appendingPathComponent("live.txt"), options: .atomic)
            }
            func run(_ i: Int) async throws {
                let stem = base.appendingPathComponent("\(i)-base")
                guard
                    let data = try FileHandle(forReadingFrom: stem.appendingPathExtension("txt")).read(
                        upToCount: 24577),
                    data.count <= 24576, let source = String(data: data, encoding: .utf8),
                    source.hasPrefix("function build")
                else { throw VisualError.invalid }
                let start = Date.now
                let frames = try await SpatialHost.samples(source, review: true)
                let ms = Int(Date.now.timeIntervalSince(start) * 1000)
                let current = try SceneCritic.sheet(frames)
                let old = try Data(contentsOf: stem.appendingPathExtension("jpg"))
                try current.write(to: folder.appendingPathComponent("\(i)-new.jpg"))
                try old.write(to: folder.appendingPathComponent("\(i)-old.jpg"))
                note("\(i) rendered \(ms)")
                var vote = SceneCritic.Report()
                let pair = vote.candidateFirst ? [current, old] : [old, current]
                guard
                    let context = CGContext(
                        data: nil, width: 1440, height: 1440, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
                else { throw VisualError.invalid }
                for (n, pixels) in pair.enumerated() {
                    guard let image = NSBitmapImageRep(data: pixels)?.cgImage, image.width == 1440, image.height == 720
                    else { throw VisualError.invalid }
                    context.draw(image, in: CGRect(x: 0, y: (1 - n) * 720, width: 1440, height: 720))
                }
                guard let image = context.makeImage(),
                    let jpeg = NSBitmapImageRep(cgImage: image).representation(
                        using: .jpeg, properties: [.compressionFactor: 0.86]),
                    jpeg.count <= 900000, assistant.selectionRevision == revision, !Task.isCancelled
                else { throw VisualError.invalid }
                vote.verdict = try await SpatialReview.compare(requests[i], jpeg: jpeg, planner: planner)
                vote.status = "compared"; vote.calls = 1; vote.imageBytes = jpeg.count
                try JSONEncoder().encode(vote).write(to: folder.appendingPathComponent("\(i).json"))
                note("\(i) compared")
            }
            let tasks = (0..<5).map { lane in
                Task { @MainActor in
                    for i in stride(from: lane, to: requests.count, by: 5) {
                        do { try await run(i) } catch { note("\(i) FAIL \(type(of:error))") }
                    }
                }
            }
            for task in tasks { await task.value }
            note("done")
        }
    }
#endif
