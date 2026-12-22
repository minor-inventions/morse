import ImageIO
import MorseVisuals
import SwiftUI
import UniformTypeIdentifiers

struct VisualMenu: View {
    let flow: Flow
    var value: Double? = nil
    var state = VisualFrame()
    var host: SpatialHost? = nil
    var inline = false
    var onExport: () -> Void = {}
    @State private var exporting = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var problem = false
    var body: some View {
        HStack(spacing: Look.Space.x8) {
            if inline {
                Button {
                    export(copy: true)
                } label: {
                    Image(systemName: "doc.on.doc")
                }.help("Copy image").accessibilityLabel("Copy image")
                Button {
                    export(copy: false)
                } label: {
                    Image(systemName: "arrow.down.to.line")
                }.help("Save PNG to Desktop").accessibilityLabel("Save PNG to Desktop")
            }
            if !inline || (flow.scene?.hasMotion == true && value != nil) {
                options
            }
        }
        .disabled(exporting)
        .alert("Couldn’t export the drawing", isPresented: $problem) {
            Button("OK") {}
        } message: {
            Text("Try copying the image or check Desktop access.")
        }
    }
    private var options: some View {
        Menu {
            if flow.scene?.hasMotion == true && value != nil {
                Button("Save 6-second GIF to Desktop") { export(copy: false, gif: true) }
            }
            Button("Copy Image") { export(copy: true) }
            Button("Save PNG to Desktop") { export(copy: false) }
        } label: {
            Image(systemName: "ellipsis").frame(width: Look.hitTarget, height: Look.hitTarget)
        }
        .disabled(exporting)
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Image options")
        .accessibilityLabel("Image options")
    }

    private func export(copy: Bool, gif: Bool = false) {
        onExport()
        exporting = true
        var frozen = state
        frozen.paused = state.paused ?? (reduced ? 0 : state.seconds(.now))
        Task { @MainActor in
            defer { exporting = false }
            do {
                if gif {
                    let data = try await Self.gif(flow, value: value, frame: frozen, host: host)
                    let desktop = try FileManager.default.url(
                        for: .desktopDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
                    try VisualFile.save(data, title: flow.title, in: desktop, format: .gif)
                    return
                }
                let image = try await host?.capture(frozen.paused ?? 0)
                guard let png = Self.png(flow, value: value, frame: frozen, snapshot: image) else {
                    throw VisualError.invalid
                }
                write(png, copy: copy)
            } catch { problem = true }
        }
    }
    static func gif(_ flow: Flow, value: Double?, frame: VisualFrame, host: SpatialHost?) async throws -> Data {
        let output = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(output, UTType.gif.identifier as CFString, 60, nil) else {
            throw VisualError.invalid
        }
        let start = frame.paused ?? 0
        for i in 0..<60 {
            try Task.checkCancellation()
            var f = frame
            let t = start + Double(i) * frame.speed / 10
            f.paused = t
            let image = try await host?.capture(t)
            try autoreleasepool {
                let view = Group {
                    if let image {
                        Image(nsImage: image).resizable()
                    } else {
                        VisualDrawing(flow, animated: false, value: value, frame: f)
                    }
                }.frame(width: 720, height: 360).background(Look.visualSurface).environment(\.colorScheme, .dark)
                guard let cg = ImageRenderer(content: view).cgImage else { throw VisualError.invalid }
                CGImageDestinationAddImage(
                    dest, cg, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.1]] as CFDictionary)
            }
            await Task.yield()
        }
        guard CGImageDestinationFinalize(dest) else { throw VisualError.invalid }
        return output as Data
    }
    private func write(_ png: Data, copy: Bool) {
        if copy {
            NSPasteboard.general.clearContents()
            problem = !NSPasteboard.general.setData(png, forType: .png)
        } else {
            do {
                let desktop = try FileManager.default.url(
                    for: .desktopDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
                try VisualFile.save(png, title: flow.title, in: desktop)
            } catch { problem = true }
        }
    }

    /// Render the entire document offscreen. No window pixels or animation frames.
    static func png(_ flow: Flow, value: Double? = nil, frame: VisualFrame = VisualFrame(), snapshot: NSImage? = nil)
        -> Data?
    {
        let drawing = VisualDrawing(flow, animated: false, value: value, frame: frame)
        let size = drawing.size
        let factor = min(1.15, 3000 / max(size.width, size.height))
        let bounds = CGSize(width: max(680, size.width * factor), height: size.height * factor)
        let content = VStack(alignment: .leading, spacing: Look.Space.x20) {
            Text(verbatim: flow.title).font(Look.compactTitle)
            if let snapshot {
                Image(nsImage: snapshot).resizable().frame(width: bounds.width, height: bounds.height)
            } else {
                drawing.fitted(in: bounds)
            }
            Text(verbatim: flow.scene?.kind == .engine ? VisualScene.stages[Int(value ?? 2) - 1] : flow.summary).font(
                Look.section)
        }
        .frame(width: bounds.width, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(Look.Space.x32)
        .foregroundStyle(Look.capsuleInk)
        .background(Look.visualSurface)
        .environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: content)
        renderer.scale = min(3, 4000 / (max(bounds.width, bounds.height) + 500))
        guard let image = renderer.cgImage else { return nil }
        return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    }
}
