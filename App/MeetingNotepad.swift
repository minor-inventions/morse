import AppKit
import MorseMeetings
import SwiftUI

/// The detached notepad remembers its position for the duration of this call.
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
    private var padFrame: CGRect?
    private var meeting: Meeting.ID?

    func update(_ notes: Meetings, anchor: CGRect, pill: PillPanel.Model? = nil) {
        let id = notes.recording?.id
        if meeting != id {
            close()
            meeting = id
            padFrame = nil
        }
        guard id != nil, notes.highlightEditor == .pad else { return close() }
        let opening = panel == nil
        if panel == nil { panel = makePanel(notes, pill: pill) }
        guard let panel else { return }
        if !opening { padFrame = panel.frame }
        let frame = position(anchor)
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
        padFrame = panel.frame
        panel.orderOut(nil)
        panel.field.notes = nil
        panel.contentView = nil
        self.panel = nil
    }

    private func makePanel(_ notes: Meetings, pill: PillPanel.Model?) -> Panel {
        let panel = Panel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.title = "Private notes"
        panel.isReleasedWhenClosed = false
        panel.isRestorable = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.animationBehavior = .none
        panel.isMovable = true
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.allowsToolTipsWhenApplicationIsInactive = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.level = .statusBar
        if !AppDefaults.snapshotting { panel.sharingType = .none }
        panel.field.notes = notes
        let host = NSHostingView(rootView: NotepadView(notes: notes, field: panel.field, pill: pill))
        host.sizingOptions = []
        panel.contentView = host
        return panel
    }

    private func position(_ anchor: CGRect) -> CGRect {
        let screens = NSScreen.screens
        func display(of rect: CGRect) -> NSScreen? {
            screens.first { $0.frame.contains(CGPoint(x: rect.midX, y: rect.midY)) }
        }
        let saved = padFrame.flatMap(display)
        let screen = saved ?? display(of: anchor) ?? NSScreen.main
        let bounds = screen?.visibleFrame ?? anchor
        let width = min(320, bounds.width)
        let height = min(280, bounds.height)
        let origin: CGPoint
        if let padFrame, saved != nil {
            origin = padFrame.origin
        } else {
            origin = CGPoint(x: bounds.maxX - width - Look.Space.x24, y: bounds.maxY - height - Look.Space.x24)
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
    let pill: PillPanel.Model?
    private var canShrink: Bool { !notes.noting && (pill?.canShowQuickNote ?? true) }
    @Environment(\.colorScheme) private var scheme
    private var highlights: [MeetingHighlight] { notes.recording?.highlights ?? [] }
    private var placeholder: String {
        if let time = notes.draftTime, highlights.contains(where: { $0.time == time }) { return "Add to mark…" }
        return "Add a note…"
    }

    var body: some View {
        VStack(spacing: Look.Space.x8) {
            header
            Hairline()
            history
            Hairline()
            entry
        }
        .font(Look.body)
        .padding(.horizontal, Look.Space.x16)
        .padding(.vertical, Look.Space.x12)
        .foregroundStyle(Look.ink)
        .background(Look.paper, in: .rect(cornerRadius: Look.Radius.lg))
        .overlay {
            RoundedRectangle(cornerRadius: Look.Radius.lg).strokeBorder(Look.rule)
        }
    }

    private var header: some View {
        HStack(spacing: Look.Space.x8) {
            Label("Private notes", systemImage: "lock")
                .font(Look.bodyStrong)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
                .gesture(WindowDragGesture())
            Button {
                if canShrink { notes.shrinkNotes() }
            } label: {
                Label("Quick note", systemImage: "arrow.down.right.and.arrow.up.left")
                    .font(Look.callout)
                    .padding(.horizontal, Look.Space.x8)
                    .frame(height: Look.Row.compact)
                    .background(Look.selected, in: .capsule)
            }
            .disabled(!canShrink)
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
                                    Look.markedText(mark.emphasis, in: scheme)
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
                                    Label("Marked", systemImage: "bookmark.fill").foregroundStyle(Look.quiet)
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
                    Text("Your notes and marks will appear here.")
                        .font(Look.callout).foregroundStyle(Look.quiet).multilineTextAlignment(.center)
                }
            }
        }
    }

    private var entry: some View {
        HStack(alignment: .top, spacing: Look.Space.x8) {
            time.padding(.top, Look.Space.x4)
            NoteInput(field: field, draft: notes.highlightDraft)
                .overlay(alignment: .topLeading) {
                    if notes.highlightDraft.isEmpty {
                        Text(placeholder).font(Look.reading).foregroundStyle(Look.quiet)
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
            Button {
                notes.saveNote()
                field.window?.makeFirstResponder(field)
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
        .frame(height: Look.titleRow)
    }
}

/// The same text view stays first responder while the panel changes size. It accepts
/// multi-line notes and lets an input method finish composing before handling Return.
final class NoteField: NSTextView {
    weak var notes: Meetings?
    weak var inline: PillPanel.Model?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let panel = window as? PlaceWindow, !AppDefaults.snapshotting else { return }
        panel.noteField = self
        Task { @MainActor [weak self, weak panel] in
            guard let self, let panel, panel.noteField === self, self.window === panel, panel.isVisible else { return }
            guard self.inline?.focusQuickNote == true else { return }
            self.inline?.focusQuickNote = false
            panel.makeKey()
            panel.makeFirstResponder(self)
        }
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if let panel = window as? PlaceWindow, panel.noteField === self, panel !== newWindow {
            if panel.isKeyWindow { panel.resignKey() }
            panel.noteField = nil
        }
        super.viewWillMove(toWindow: newWindow)
    }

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

struct NoteInput: NSViewRepresentable {
    let field: NoteField
    let draft: String
    var inline: PillPanel.Model?
    var type = ScaledType(Look.reading)

    func makeNSView(context: Context) -> NSScrollView {
        if let inline {
            field.notes = inline.meetingNotes
            field.inline = inline
            field.textColor = .white
            field.insertionPointColor = .white
        }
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
