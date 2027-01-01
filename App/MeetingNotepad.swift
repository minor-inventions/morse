import AppKit
import MorseMeetings
import SwiftUI

/// The pill and notch never take keyboard focus. Only this editor borrows it, without
/// activating Morse or switching Spaces. Ordering it out returns focus to the call.
@MainActor
final class MeetingNotepad {
    private final class Panel: NSPanel {
        override var canBecomeKey: Bool { true }
        override var canBecomeMain: Bool { false }
        let field = NoteField(frame: .zero)
        override func cancelOperation(_ sender: Any?) { field.notes?.hideNotes() }
    }

    private var panel: Panel?
    #if DEBUG
        var previewWindow: NSWindow? { panel }
    #endif
    private var expanded = false
    private var padFrame: CGRect?
    private var meeting: Meeting.ID?

    func update(_ notes: Meetings, anchor: CGRect, atTop: Bool) {
        let id = notes.recording?.id
        if meeting != id {
            close()
            meeting = id
            padFrame = nil
        }
        guard id != nil, notes.highlightEditor != .closed else { return close() }

        let wide = notes.highlightEditor == .pad
        let opening = panel == nil || expanded != wide
        if panel == nil { panel = makePanel(notes) }
        guard let panel else { return }
        if expanded { padFrame = panel.frame }
        expanded = wide
        panel.appearance = wide ? nil : NSAppearance(named: .darkAqua)
        panel.title = wide ? "Private notes" : "Quick note"
        let frame = position(anchor, atTop: atTop)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        if opening { focus() }
    }

    func focus() {
        guard let panel else { return }
        panel.makeKeyAndOrderFront(nil)
        panel.contentView?.layoutSubtreeIfNeeded()
        panel.makeFirstResponder(panel.field)
    }

    private func close() {
        guard let panel else { return }
        if expanded { padFrame = panel.frame }
        panel.orderOut(nil)
        panel.field.notes = nil
        panel.contentView = nil
        self.panel = nil
        expanded = false
    }

    private func makePanel(_ notes: Meetings) -> Panel {
        let panel = Panel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isReleasedWhenClosed = false
        panel.isRestorable = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.animationBehavior = .none
        panel.isMovable = true
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.level = .statusBar
        if !AppDefaults.snapshotting { panel.sharingType = .none }
        panel.field.notes = notes
        let host = NSHostingView(rootView: NotepadView(notes: notes, field: panel.field))
        host.sizingOptions = []
        panel.contentView = host
        return panel
    }

    private func position(_ anchor: CGRect, atTop: Bool) -> CGRect {
        let screens = NSScreen.screens
        func display(of rect: CGRect) -> NSScreen? {
            screens.first { $0.frame.contains(CGPoint(x: rect.midX, y: rect.midY)) }
        }
        let saved = expanded ? padFrame.flatMap(display) : nil
        let screen = saved ?? display(of: anchor) ?? NSScreen.main
        let bounds = screen?.visibleFrame ?? anchor
        let gap = Look.Space.x8
        let width = min(expanded ? 320 : 380, bounds.width)
        let height = min(expanded ? 280 : 94, bounds.height)
        let origin: CGPoint
        if let padFrame, saved != nil {
            origin = padFrame.origin
        } else if expanded {
            origin = CGPoint(x: bounds.maxX - width - Look.Space.x24, y: bounds.maxY - height - Look.Space.x24)
        } else {
            origin = CGPoint(x: anchor.midX - width / 2, y: atTop ? anchor.minY - height - gap : anchor.maxY + gap)
        }
        return CGRect(
            x: min(max(origin.x, bounds.minX), bounds.maxX - width),
            y: min(max(origin.y, bounds.minY), bounds.maxY - height),
            width: width, height: height)
    }
}

private struct NotepadView: View {
    let notes: Meetings
    let field: NoteField
    @Environment(\.colorScheme) private var scheme
    private var expanded: Bool { notes.highlightEditor == .pad }
    private var highlights: [MeetingHighlight] { notes.recording?.highlights ?? [] }
    private var placeholder: String {
        if let time = notes.draftTime, highlights.contains(where: { $0.time == time }) { return "Add to highlight…" }
        return "Add a note…"
    }

    var body: some View {
        VStack(spacing: Look.Space.x8) {
            header
            if expanded {
                Hairline()
                history
                Hairline()
            }
            entry
        }
        .font(Look.body)
        .padding(.horizontal, Look.Space.x16)
        .padding(.vertical, Look.Space.x12)
        .foregroundStyle(expanded ? Look.ink : Look.capsuleInk)
        .background(expanded ? Look.paper : Look.capsule, in: .rect(cornerRadius: Look.Radius.lg))
        .overlay {
            RoundedRectangle(cornerRadius: Look.Radius.lg).strokeBorder(Look.rule)
        }
    }

    private var header: some View {
        HStack(spacing: Look.Space.x8) {
            if expanded {
                Label("Private notes", systemImage: "lock")
                    .font(Look.bodyStrong)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
                    .gesture(WindowDragGesture())
            } else {
                Label("Quick note", systemImage: "lock").font(Look.bodyStrong)
                time
                Spacer(minLength: 0)
            }
            Button {
                if expanded { notes.shrinkNotes() } else { notes.expandNotes() }
            } label: {
                Label(
                    expanded ? "Quick note" : "Expand",
                    systemImage: expanded
                        ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right"
                )
                .font(Look.callout)
                .padding(.horizontal, Look.Space.x8)
                .frame(height: Look.Row.compact)
                .background(Look.selected, in: .capsule)
            }
            Button {
                notes.hideNotes()
            } label: {
                Image(systemName: "xmark")
                    .frame(width: Look.hitTarget, height: Look.hitTarget)
                    .contentShape(.rect)
            }
            .accessibilityLabel("Hide notes")
            .help("Hide notes (Esc)")
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var time: some View {
        if let started = notes.recording?.started {
            TimelineView(.periodic(from: started, by: 1)) { clock in
                Text(Meeting.clock(notes.draftTime ?? max(0, clock.date.timeIntervalSince(started))))
                    .font(Look.callout, tabular: true).foregroundStyle(Look.quiet).fixedSize()
            }
        }
    }

    private var history: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Look.Space.x12) {
                    ForEach(highlights) { mark in
                        HStack(alignment: .firstTextBaseline, spacing: Look.Space.x12) {
                            Text(Meeting.clock(mark.time)).font(Look.callout, tabular: true)
                                .fixedSize()
                                .background(alignment: .bottom) {
                                    Look.setupGold.opacity(
                                        (scheme == .dark ? 0.28 : 0.65) * (0.4 + 0.6 * mark.emphasis)
                                    )
                                    .frame(height: Look.Space.x8)
                                }
                            VStack(alignment: .leading, spacing: Look.Space.x4) {
                                if !mark.note.isEmpty {
                                    Text(verbatim: mark.note).textSelection(.enabled)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                if notes.recording?.hasVoiceNote(for: mark.id) == true {
                                    Label("Voice note", systemImage: "mic").foregroundStyle(Look.quiet)
                                } else if mark.note.isEmpty {
                                    Label("Highlighted", systemImage: "highlighter").foregroundStyle(Look.quiet)
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onChange(of: highlights.last, initial: true) {
                if let last = highlights.last { proxy.scrollTo(last.id, anchor: .bottom) }
            }
            .overlay {
                if highlights.isEmpty {
                    Text("Your notes and highlights will appear here.")
                        .font(Look.callout).foregroundStyle(Look.quiet).multilineTextAlignment(.center)
                }
            }
        }
    }

    private var entry: some View {
        HStack(alignment: .top, spacing: Look.Space.x8) {
            if expanded { time.padding(.top, Look.Space.x4) }
            NoteInput(field: field, draft: notes.highlightDraft)
                .overlay(alignment: .topLeading) {
                    if notes.highlightDraft.isEmpty {
                        Text(placeholder).font(Look.reading).foregroundStyle(Look.quiet)
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
            Button {
                notes.saveNote()
                if expanded { field.window?.makeFirstResponder(field) }
            } label: {
                Image(systemName: "arrow.up").font(Look.bodyStrong)
                    .foregroundStyle(Look.onAccent)
                    .frame(width: Look.Row.compact, height: Look.Row.compact)
                    .background(Look.accent, in: .circle)
            }
            .buttonStyle(.plain)
            .disabled(notes.highlightDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityLabel("Save note")
            .help("Save note (Return)")
        }
        .frame(height: expanded ? Look.titleRow : Look.Row.compact)
    }
}

/// The same text view stays first responder while the panel changes size. It accepts
/// multi-line notes and lets an input method finish composing before handling Return.
private final class NoteField: NSTextView {
    weak var notes: Meetings?

    override func didChangeText() {
        super.didChangeText()
        notes?.highlightDraft = string
    }

    override func keyDown(with event: NSEvent) {
        if !hasMarkedText() {
            switch event.keyCode {
            case 36, 76:
                if event.modifierFlags.contains(.shift) {
                    insertNewline(nil)
                } else if !event.isARepeat, !string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    notes?.saveNote()
                    if let notes, notes.highlightDraft.isEmpty { string = "" }
                }
                return
            case 53:
                notes?.hideNotes()
                return
            default: break
            }
        }
        super.keyDown(with: event)
    }
}

private struct NoteInput: NSViewRepresentable {
    let field: NoteField
    let draft: String
    var type = ScaledType(Look.reading)

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        field.drawsBackground = false
        field.isRichText = false
        field.importsGraphics = false
        field.isVerticallyResizable = true
        field.isHorizontallyResizable = false
        field.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        field.autoresizingMask = [.width]
        field.textContainer?.widthTracksTextView = true
        field.textContainer?.lineFragmentPadding = 0
        field.textContainerInset = .zero
        field.setAccessibilityLabel("Private note")
        scroll.documentView = field
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let font = type.native()
        if field.font != font { field.font = font }
        if field.string != draft && !field.hasMarkedText() { field.string = draft }
    }
}
