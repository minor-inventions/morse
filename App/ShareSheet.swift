import AppKit
import MorseShell
import SwiftUI
import UniformTypeIdentifiers

/// Share… on the Insights page and in Home's column (spec #251, board P6). Nothing leaves the
/// Mac from here unless the user pastes the card, saves it or picks a share target. Not shown
/// before the first word this week, when there's no week to put on a card.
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
            .morseButton()
            .sheet(isPresented: $sharing) { ShareSheet(card: card) }
            #if DEBUG
                .onChange(of: ShareSnapshot.shared.open, initial: true) { _, open in sharing = open }
            #endif
        }
    }
}

/// Two thumbnails, Terminal (first) and Paper, the chosen card's preview, the privacy line,
/// Save Image…, Share (the Mac's menu) and Copy Image. Return copies, Esc closes, ← and →
/// switch cards.
struct ShareSheet: View {
    let card: ShareCard
    @State private var style = ShareCard.Style.terminal
    @State private var images: [ShareCard.Style: Data] = [:]
    @Environment(\.dismiss) private var dismiss

    private typealias Card = Look.Print.Card
    private var image: Data? { images[style] }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Card.thumbGap) {
                ForEach(ShareCard.Style.allCases, id: \.self) { thumbnail($0) }
            }
            picture(image)
                .frame(width: Card.preview.width, height: Card.preview.height)
                .clipShape(.rect(cornerRadius: Card.previewRadius))
                .overlay { RoundedRectangle(cornerRadius: Card.previewRadius).stroke(Look.rule) }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(spoken)
                .accessibilityAddTraits(.isImage)
                .padding(.top, Card.previewTop)
            Text("These numbers stay on this Mac. Clearing Morse history clears them.")
                .font(Card.privacy)
                .foregroundStyle(Look.quiet)
                .padding(.top, Look.Space.x12)
            HStack(spacing: Look.Space.x12) {
                Button("Save Image…", action: save).morseButton()
                Spacer()
                ShareMenuButton(file: shareFile, copy: copy, save: save).morseButton()
                Button("Copy Image", action: copy).morseButton(primary: true).keyboardShortcut(.defaultAction)
            }
            .disabled(image == nil)
            .padding(.top, Look.Space.x20)
            // Esc closes and the arrows switch cards: P6 draws no buttons for them, so these
            // aren't seen.
            ZStack {
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Previous card") { style = .terminal }.keyboardShortcut(.leftArrow, modifiers: [])
                Button("Next card") { style = .paper }.keyboardShortcut(.rightArrow, modifiers: [])
            }
            .frame(width: 0, height: 0)
            .opacity(0)
            .accessibilityHidden(true)
        }
        .padding(.horizontal, Look.Space.x24)
        .padding(.vertical, Look.Space.x20)
        .frame(width: Card.sheetWidth)
        .task {
            for style in ShareCard.Style.allCases { images[style] = ShareImage.png(card, style: style) }
        }
        #if DEBUG
            .onChange(of: ShareSnapshot.shared.style, initial: true) { _, chosen in style = chosen }
        #endif
    }

    @ViewBuilder private func picture(_ data: Data?) -> some View {
        if let data, let picture = NSImage(data: data) {
            Image(nsImage: picture).resizable().interpolation(.high)
        } else {
            Card.ground
        }
    }

    /// A card to pick: its picture at 1/8 and its name, ringed in the accent when chosen.
    private func thumbnail(_ choice: ShareCard.Style) -> some View {
        let chosen = style == choice
        return Button {
            style = choice
        } label: {
            VStack(spacing: Card.thumbLabelGap) {
                picture(images[choice])
                    .frame(width: Card.thumb.width, height: Card.thumb.height)
                    .clipShape(.rect(cornerRadius: Card.thumbRadius))
                    .overlay { RoundedRectangle(cornerRadius: Card.thumbRadius).stroke(Look.rule) }
                    .padding(Card.ringGap)
                    .overlay {
                        if chosen {
                            RoundedRectangle(cornerRadius: Card.thumbRadius + Card.ringGap + Card.ring / 2)
                                .strokeBorder(Look.accent, lineWidth: Card.ring)
                                .padding(-Card.ring)
                        }
                    }
                Text(choice.name).font(chosen ? Card.thumbNameOn : Card.thumbName)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(choice.name) card")
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    /// What VoiceOver reads for the preview: the card's words, in order.
    private var spoken: String {
        let printout = card.printout(style)
        let facts = printout.facts.map { "\($0.number) \($0.text)" }
        return
            (["\(style.name) card", printout.title, printout.range, "\(printout.hero) \(printout.heroLabel)"] + facts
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

    /// The chosen card as a file for the share menu, in this Mac's temporary folder.
    private func shareFile() -> URL? {
        guard let image else { return nil }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let file = folder.appendingPathComponent("Morse stats.png")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try image.write(to: file, options: .atomic)
            return file
        } catch {
            return nil
        }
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
        var style = ShareCard.Style.terminal
    }
#endif
