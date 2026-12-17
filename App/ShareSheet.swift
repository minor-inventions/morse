import AppKit
import MorseCore
import SwiftUI
import UniformTypeIdentifiers

/// Share… on the Insights page (spec #251, board P6). Nothing leaves the Mac from here: the
/// card goes only to the clipboard or the file the user picks. Not shown before the first
/// word this week, when there's no week to put on a card.
struct InsightsShareButton: View {
    let totals: DailyTotals
    @State private var sharing = false

    var body: some View {
        if let card = ShareCard(totals) {
            Button {
                sharing = true
            } label: {
                Label("Share…", systemImage: "square.and.arrow.up")
            }
            .sheet(isPresented: $sharing) { ShareSheet(card: card) }
            #if DEBUG
                .onChange(of: ShareSnapshot.shared.open, initial: true) { _, open in sharing = open }
            #endif
        }
    }
}

/// The preview of the Terminal card, the privacy line, Save Image… and Copy Image. Return
/// copies, Esc closes.
struct ShareSheet: View {
    let card: ShareCard
    @State private var image: Data?
    @Environment(\.dismiss) private var dismiss

    private typealias Card = Look.Print.Card

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if let image, let preview = NSImage(data: image) {
                    Image(nsImage: preview).resizable().interpolation(.high)
                } else {
                    Card.ground
                }
            }
            .frame(width: Card.preview.width, height: Card.preview.height)
            .clipShape(.rect(cornerRadius: Card.previewRadius))
            .overlay { RoundedRectangle(cornerRadius: Card.previewRadius).stroke(Look.rule) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spoken)
            .accessibilityAddTraits(.isImage)
            Text("These numbers stay on this Mac. Clearing Morse history clears them.")
                .font(Card.privacy)
                .foregroundStyle(Look.quiet)
                .padding(.top, Look.Space.x12)
            HStack(spacing: Look.Space.x12) {
                Button("Save Image…", action: save)
                Spacer()
                Button("Copy Image", action: copy).keyboardShortcut(.defaultAction)
            }
            .disabled(image == nil)
            .padding(.top, Look.Space.x20)
            // Esc closes: P6 draws no Cancel button, so this one isn't seen.
            Button("Close") { dismiss() }
                .keyboardShortcut(.cancelAction)
                .frame(width: 0, height: 0)
                .opacity(0)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, Look.Space.x24)
        .padding(.vertical, Look.Space.x20)
        .frame(width: Card.sheetWidth)
        .task { image = ShareImage.png(card) }
    }

    /// What VoiceOver reads for the preview: the card's words, in order.
    private var spoken: String {
        let printout = card.printout()
        let facts = printout.facts.map { "\($0.number) \($0.text)" }
        return
            (["Terminal card", printout.range, "\(printout.hero) \(printout.heroLabel)"] + facts
            + ["\(printout.since), \(printout.total) \(printout.talked)"]).joined(separator: ", ")
    }

    private func copy() {
        guard let image else { return }
        let board = NSPasteboard.general
        board.clearContents()
        board.setData(image, forType: .png)
        NSAccessibility.post(
            element: NSApp as Any, notification: .announcementRequested,
            userInfo: [.announcement: "Image copied", .priority: NSAccessibilityPriorityLevel.high.rawValue])
        dismiss()
    }

    private func save() {
        guard let image else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "Morse stats.png"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                try image.write(to: url, options: .atomic)
                dismiss()
            } catch {
                NSAlert(error: error).runModal()
            }
        }
    }
}

#if DEBUG
    /// Snapshots only: opens the share sheet over the Insights page.
    @MainActor @Observable final class ShareSnapshot {
        static let shared = ShareSnapshot()
        var open = false
    }
#endif
