import AppKit
import MorseShell
import SwiftUI
import UniformTypeIdentifiers

private struct SharedRequests: Transferable {
    let export: RequestExport

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { item in
            try item.export.data()
        }
        .suggestedFileName { $0.export.fileName }
    }
}

struct RequestExportSheet: View {
    let model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var items: [RequestExport.Item]
    @State private var selected: Set<String>
    @State private var failed = false

    init(model: AppModel) {
        self.model = model
        let available = RequestExport.available(in: model.recent)
        _items = State(initialValue: available)
        _selected = State(initialValue: Set(available.map(\.id)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x16) {
            Text("Export assistant requests").font(Look.section)
            Text(
                "Includes the full text of selected requests, routing details when available and any ratings you add. No dictations, replies, screenshots or action logs."
            )
            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Text("\(selected.count) of \(items.count) selected").font(Look.bodyMedium)
                Spacer()
                Button("All") { selected = Set(items.map(\.id)) }
                if items.contains(where: { $0.decision?.route == "clarify" }) {
                    Button("Clarifications") {
                        selected = Set(items.filter { $0.decision?.route == "clarify" }.map(\.id))
                    }
                }
                Button("None") { selected.removeAll() }
            }
            List($items) { $item in
                HStack(alignment: .top, spacing: Look.Space.x12) {
                    Toggle("Include request", isOn: included(item.id)).toggleStyle(.checkbox).labelsHidden()
                    VStack(alignment: .leading, spacing: Look.Space.x4) {
                        Text(verbatim: item.request).fixedSize(horizontal: false, vertical: true)
                        Text(item.decision?.summary ?? "Route unavailable").foregroundStyle(.secondary).font(.caption)
                    }
                    Spacer(minLength: 0)
                    Picker("Feedback", selection: $item.feedback) {
                        ForEach(RequestExport.Feedback.allCases, id: \.self) { feedback in
                            Text(feedback.rawValue).tag(feedback)
                        }
                    }
                    .labelsHidden().frame(width: 164).disabled(!selected.contains(item.id))
                }.padding(.vertical, Look.Space.x6)
            }
            .listStyle(.inset)
            .overlay {
                if items.isEmpty {
                    ContentUnavailableView("No recent requests", systemImage: "bubble.left")
                }
            }
            Text("Review your words for sensitive details. Ratings apply only to this export.")
                .font(.callout).foregroundStyle(.secondary)
            HStack(spacing: Look.Space.x12) {
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                if let export = RequestExport(items, selected: selected) {
                    ShareLink(item: SharedRequests(export: export), preview: SharePreview("Morse requests")) {
                        Label("Share…", systemImage: "square.and.arrow.up")
                    }
                    Button("Save JSON…") { save(export) }.keyboardShortcut(.defaultAction)
                } else {
                    Button("Save JSON…") {}.disabled(true)
                }
            }
        }
        .font(Look.body)
        .padding(Look.Space.x24)
        .frame(width: 590, height: 490)
        .onChange(of: model.recent.entries) {
            let current = Set(RequestExport.available(in: model.recent).map(\.id))
            items.removeAll { !current.contains($0.id) }
            selected.formIntersection(current)
        }
        .alert("Couldn’t save requests", isPresented: $failed) {
            Button("OK") {}
        } message: {
            Text("Try saving to another folder.")
        }
    }

    private func included(_ id: String) -> Binding<Bool> {
        Binding(get: { selected.contains(id) }) { include in
            if include { selected.insert(id) } else { selected.remove(id) }
        }
    }

    private func save(_ export: RequestExport) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = export.fileName
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                try export.save(to: url)
                NSWorkspace.shared.activateFileViewerSelecting([url])
                dismiss()
            } catch { failed = true }
        }
    }
}

private extension RequestRoute {
    var summary: String {
        let name =
            switch route {
            case "answer": "Text answer"
            case "guide": "Screen guidance"
            case "explain": "Drawing explanation"
            case "followUp": "Follow-up"
            case "review": "Screen review"
            case "act": "Assistant task"
            case "continueAction": "Continued action"
            case "local": "Local shortcut"
            case "draw": "New visual"
            case "edit": "Visual edit"
            case "clarify": "Asked for clarification"
            default: "Route unavailable"
            }
        return name + (before == nil ? "" : " after a text answer") + (source == "chat" ? " · Chat" : " · Shortcut")
    }
}
