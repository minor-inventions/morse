import AppKit
import MorseShell
import SwiftUI

/// Share in the share sheet: the Mac's share menu (`NSSharingServicePicker`) for the chosen
/// card, with Copy Image and Save Image… added at its top. Targets that take text get the card
/// and a line with Morse's link (`ShareCard.shareText`), since the link printed on the picture
/// can't be clicked; the rest (Add to Photos) get the card alone. Both go only to the target
/// the user picks there.
struct ShareMenuButton: View {
    /// The card as a PNG file, written when the menu opens.
    let file: () -> URL?
    let copy: () -> Void
    let save: () -> Void
    @State private var anchor = ShareAnchor()

    var body: some View {
        Button {
            guard let file = file(), let view = anchor.view else { return }
            anchor.show(file, text: ShareCard.shareText, from: view, copy: copy, save: save)
        } label: {
            HStack(spacing: Look.Space.x6) {
                Image(systemName: "square.and.arrow.up")
                Text("Share")
                Image(systemName: "chevron.down").imageScale(.small)
            }
        }
        .background(ShareAnchorView(anchor: anchor))
        .accessibilityLabel("Share")
        .help("Share with an app on this Mac")
    }
}

/// Keeps the picker and its delegate alive while the menu is open, and the button's view to
/// show it under.
@MainActor final class ShareAnchor: NSObject, NSSharingServicePickerDelegate {
    weak var view: NSView?
    private var picker: NSSharingServicePicker?
    /// Set on the main actor before the picker shows, which is when AppKit reads it.
    nonisolated(unsafe) private var added: [NSSharingService] = []
    /// What a target that takes text gets: the line, then the card.
    nonisolated(unsafe) private var withText: [Any] = []

    /// The picker is made for the card alone, so targets that only take an image (Add to Photos)
    /// stay in the menu; the delegate hands the others the line as well.
    func show(
        _ file: URL, text: String, from view: NSView, copy: @escaping () -> Void, save: @escaping () -> Void
    ) {
        withText = [text, file]
        added = [
            NSSharingService(
                title: "Copy Image",
                image: NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: nil) ?? NSImage(),
                alternateImage: nil, handler: copy),
            NSSharingService(
                title: "Save Image…",
                image: NSImage(systemSymbolName: "square.and.arrow.down", accessibilityDescription: nil) ?? NSImage(),
                alternateImage: nil, handler: save),
        ]
        let picker = NSSharingServicePicker(items: [file])
        picker.delegate = self
        self.picker = picker
        picker.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
    }

    nonisolated func sharingServicePicker(
        _ picker: NSSharingServicePicker, sharingServicesForItems items: [Any],
        proposedSharingServices proposed: [NSSharingService]
    ) -> [NSSharingService] {
        let withText = withText
        return added
            + proposed.map { service in
                guard service.canPerform(withItems: withText) else { return service }
                return NSSharingService(
                    title: service.title, image: service.image, alternateImage: service.alternateImage
                ) { service.perform(withItems: withText) }
            }
    }

    nonisolated func sharingServicePicker(
        _ picker: NSSharingServicePicker, didChoose service: NSSharingService?
    ) {
        MainActor.assumeIsolated { self.picker = nil }
    }
}

private struct ShareAnchorView: NSViewRepresentable {
    let anchor: ShareAnchor

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        anchor.view = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) { anchor.view = view }
}
