import MorseCore
import MorseInsert
import SwiftUI

/// Home in the Morse window: what you said in the last week, newest first, with the
/// history switch and Clear History under the heading.
/// Select a row for its Copy button; right-click and ⌘C copy too.
struct HomeView: View {
    @Bindable var model: AppModel
    @State private var selected: RecentDictations.Entry.ID?
    @State private var confirmingClear = false
    @FocusState private var focused: Bool

    private var entries: [RecentDictations.Entry] { model.recent.entries }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                Text("What you said")
                    .font(Look.display)
                    .tracking(Look.displayTracking)
                    .foregroundStyle(Look.ink)
                    .accessibilityAddTraits(.isHeader)
                historyControls
                if entries.isEmpty {
                    empty
                } else {
                    rows
                }
            }
            .frame(maxWidth: Look.pageWidth, alignment: .leading)
            .padding(.horizontal, Look.pageInset)
            .padding(.top, Look.pageTop)
            .padding(.bottom, 32)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Look.paper)
        .foregroundStyle(Look.ink)
        #if DEBUG
            .task { if let pick = model.snapshotHomeSelection { selected = entries[pick].id } }
        #endif
    }

    /// The switch and the button: nothing else about history is a setting.
    private var historyControls: some View {
        HStack(spacing: 16) {
            Toggle("Keep the last 7 days on this Mac", isOn: $model.keepHistory)
                .foregroundStyle(Look.quiet)
            Spacer(minLength: 0)
            Button("Clear History…") { confirmingClear = true }
                .disabled(entries.isEmpty)
        }
        .font(.system(size: 13))
        .padding(.top, -16)
        .confirmationDialog("Clear your history?", isPresented: $confirmingClear) {
            Button("Clear History", role: .destructive) {
                selected = nil
                model.clearHistory()
            }
        } message: {
            Text("Everything listed here is deleted from this Mac. This can't be undone.")
        }
    }

    private var empty: some View {
        Group {
            if let key = model.holdKey {
                Text(
                    "Nothing yet. Hold \(Text(key).fontWeight(.semibold).foregroundStyle(Look.ink)) in any app and talk. What you say shows up here too."
                )
            } else {
                Text("Nothing yet. Set a dictation key under Keys, then talk in any app.")
            }
        }
        .font(Look.reading)
        .lineSpacing(Look.readingLeading)
        .foregroundStyle(Look.quiet)
        .frame(maxWidth: 420, alignment: .leading)
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: Look.rowGap) {
            ForEach(entries) { entry in
                Row(entry: entry, selected: entry.id == selected) { copy(entry) }
                    .onTapGesture {
                        selected = entry.id
                        focused = true
                    }
                    .contextMenu { Button("Copy") { copy(entry) } }
            }
        }
        .padding(.horizontal, -16)
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(.upArrow) { move(-1) }
        .onKeyPress(.downArrow) { move(1) }
        .onCopyCommand {
            guard let entry = entries.first(where: { $0.id == selected }) else { return [] }
            return [NSItemProvider(object: entry.text as NSString)]
        }
    }

    private func move(_ step: Int) -> KeyPress.Result {
        let index = entries.firstIndex { $0.id == selected }.map { $0 + step } ?? 0
        guard entries.indices.contains(index) else { return .handled }
        selected = entries[index].id
        return .handled
    }

    private func copy(_ entry: RecentDictations.Entry) {
        Inserter.copy(entry.text)
    }
}

/// One dictation: when, what you said, and where it went.
private struct Row: View {
    let entry: RecentDictations.Entry
    let selected: Bool
    let copy: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 24) {
            Text(entry.date, format: .dateTime.hour().minute())
                .font(.system(size: 13).monospacedDigit())
                .foregroundStyle(Look.quiet)
                .frame(width: 64, alignment: .leading)
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.text)
                    .font(Look.reading)
                    .lineSpacing(Look.readingLeading)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                // A question to the assistant: its answer under it.
                if let answer = entry.answer {
                    Text(answer)
                        .font(Look.reading)
                        .foregroundStyle(Look.quiet)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(entry.app.isEmpty ? "Unknown app" : entry.app)
                    .font(.system(size: 12))
                    .foregroundStyle(Look.quiet)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 0)
            Button("Copy", action: copy)
                .opacity(selected ? 1 : 0)
                .disabled(!selected)
                .accessibilityHidden(!selected)
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 16)
        .background(selected ? Look.paper2 : .clear, in: .rect(cornerRadius: 6))
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(named: "Copy", copy)
    }
}
