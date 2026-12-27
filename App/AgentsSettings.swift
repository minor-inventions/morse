import AppKit
import MorseShell
import SwiftUI

/// Settings → Coding agents: Connect and Remove for Claude Code's and Codex's hooks, which
/// tell Morse a session is done or needs you (`AgentHookSetup`; ADR 0093). Only the tools on
/// this Mac show, and Other tools copies the helper's command.
struct AgentsSettings: View {
    @Bindable var setup: AgentHookSetup
    @State private var copied = false

    var body: some View {
        Text(
            "Your agents tell Morse when a session finishes or needs an answer. Only the tool, the session and its folder reach Morse."
        ).settingsNote()
        VStack(alignment: .leading, spacing: 0) {
            Hairline()
            ForEach(setup.visible, id: \.tool) { state in
                AgentHookRow(state: state, problem: setup.problem?.tool == state.tool ? setup.problem?.text : nil) {
                    setup.perform($0, state.tool)
                }
            }
            other
        }
        .onAppear { setup.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            setup.refresh()
        }
        .confirmationDialog(
            setup.question?.title ?? "",
            isPresented: Binding(get: { setup.question != nil }, set: { if !$0 { setup.question = nil } }),
            titleVisibility: .visible, presenting: setup.question
        ) { question in
            Button(question.button, role: question.action == .remove ? .destructive : nil) { setup.answer(question) }
        } message: { question in
            Text(question.message)
        }
    }

    private var other: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Look.Space.x12) {
                VStack(alignment: .leading, spacing: Look.Space.x4) {
                    Text("Other tools").font(Look.rowTitle)
                    Text("Anything that can run a command when it stops").font(Look.callout)
                        .foregroundStyle(Look.windowHint)
                }
                Spacer(minLength: Look.Space.x8)
                Button(copied ? "Copied" : "Copy Command") {
                    let board = NSPasteboard.general
                    board.clearContents()
                    board.setString(
                        "\(AgentHooks.shellQuoted(setup.files.helper)) --tool cursor --state done", forType: .string)
                    copied = true
                }
                .morseButton()
            }
            .padding(.vertical, Look.Space.x12)
            .frame(minHeight: Look.Row.regular)
            Hairline()
        }
    }
}

private struct AgentHookRow: View {
    let state: AgentHookFiles.State
    let problem: String?
    let act: (AgentHookSetup.Action) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x8) {
            HStack(spacing: Look.Space.x12) {
                VStack(alignment: .leading, spacing: Look.Space.x4) {
                    Text(state.tool.name).font(Look.rowTitle)
                    Text(detail).font(Look.callout).foregroundStyle(Look.windowHint)
                }
                Spacer(minLength: Look.Space.x8)
                Text(label).font(Look.body).foregroundStyle(tone).multilineTextAlignment(.trailing)
                if offersConnect { Button("Connect") { act(.connect) }.morseButton() }
                if offersRemove { Button("Remove") { act(.remove) }.morseButton() }
            }
            if let note { Text(note).settingsNote() }
            if let problem { Text(problem).font(Look.callout).foregroundStyle(Look.danger) }
        }
        .padding(.vertical, Look.Space.x12)
        .frame(minHeight: Look.Row.regular)
        .accessibilityElement(children: .contain)
        Hairline()
    }

    private var detail: String {
        state.tool == .claude ? "Also Claude sessions in T3 Code" : "The CLI and the app"
    }

    private var needsTrust: Bool { state.trust == .needsTrust }

    private var label: String {
        switch state.status {
        case .notConnected: "Not connected"
        case .connected: needsTrust ? "Needs trust in Codex" : "Connected"
        case .outdated(let moved): moved ? "Set up for another copy of Morse" : "Out of date"
        case .changedByYou: "Changed by you"
        case .unreadable: "Can’t read its settings"
        }
    }

    private var tone: Color {
        switch state.status {
        case .connected: needsTrust ? Look.warning : Look.success
        case .outdated: Look.warning
        case .unreadable: Look.danger
        case .notConnected, .changedByYou: Look.windowHint
        }
    }

    private var offersConnect: Bool {
        switch state.status {
        case .notConnected, .outdated, .changedByYou: true
        case .connected, .unreadable: false
        }
    }

    private var offersRemove: Bool {
        switch state.status {
        case .connected, .outdated, .changedByYou: true
        case .notConnected, .unreadable: false
        }
    }

    private var note: String? {
        switch state.status {
        case .connected where needsTrust:
            "Codex runs a new hook only once you trust it: type /hooks in Codex, or open Settings → Hooks in the Codex app, and trust Morse’s."
        case .outdated(true): "Connect points them at this copy."
        case .changedByYou: "Morse’s hooks in ~/\(state.tool.file) were edited. Connect asks before replacing them."
        case .unreadable(let reason): "~/\(state.tool.file): \(reason) Morse leaves it as it is."
        default: nil
        }
    }
}
