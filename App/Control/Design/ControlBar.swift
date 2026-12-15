import SwiftUI

/// A single surface anchored to the same place as dictation. The target app,
/// request and escape hatch stay put as control moves between you and Morse.
struct ControlBar: View {
    static let width: CGFloat = 478
    @Bindable var display: ControlDisplay
    var drawsSurface = true
    @Environment(\.colorScheme) private var scheme
    private var palette: ControlPalette { ControlPalette(dark: scheme == .dark) }

    var body: some View {
        HStack(spacing: 14) {
            if !display.detached { ControlMark(display: display, palette: palette) }
            VStack(alignment: .leading, spacing: 4) {
                context
                task
                    .font(.system(size: 16, weight: .medium))
                    .frame(maxWidth: .infinity, minHeight: 23, alignment: .leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 6) {
                actions
                icon("xmark", label: "Close Control (Esc)", action: .close, size: 28)
            }
        }
        .foregroundStyle(palette.ink)
        .padding(.leading, 20)
        .padding(.trailing, 12)
        .padding(.vertical, 16)
        .frame(width: Self.width)
        .background {
            if drawsSurface { ControlSurface(palette: palette).allowsHitTesting(false) }
        }
        .onExitCommand { display.send(.close) }
    }

    @ViewBuilder private var context: some View {
        if display.phase == .entry {
            Menu {
                Section("Try a command") {
                    example("Open Notes")
                    example("Scroll down")
                    example("New tab")
                    example("Show controls")
                    example("Show me ", label: "Find a control…")
                    example("Click ", label: "Click a control…")
                    example("Turn on ", label: "Turn on a setting…")
                    example("Type ", label: "Type into a field…")
                    if display.useCua {
                        example("Right click ", label: "Open a shortcut menu…")
                        example("Drag ", label: "Drag one item to another…")
                        example("Move this window to the left half")
                    }
                }
                if display.hasLocalModel {
                    Section("Other requests") {
                        Toggle("Suggest a step with Apple Intelligence", isOn: $display.useLocalModel)
                    }
                }
                if display.hasCua {
                    Section("Control this Mac with") {
                        driver(false, "macOS Accessibility")
                        driver(true, "Cua Driver + macOS")
                        if display.useCua {
                            Toggle(
                                "Use window pictures for this session",
                                isOn: Binding(
                                    get: { display.usesPictures }, set: { display.send(.pictures($0)) }
                                ))
                        }
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    caption
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
                }
                .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize(horizontal: false, vertical: true)
            .help("Try a command or change how Morse controls this app")
        } else {
            caption
        }
    }

    private func example(_ text: String, label: String? = nil) -> some View {
        Button(label ?? text) { display.send(.example(text)) }
    }

    private func driver(_ useCua: Bool, _ title: String) -> some View {
        Button {
            display.send(.driver(useCua))
        } label: {
            if display.useCua == useCua { Label(title, systemImage: "checkmark") } else { Text(title) }
        }
    }

    @ViewBuilder private var caption: some View {
        HStack(spacing: 5) {
            if let icon = display.icon {
                Image(nsImage: icon).resizable().frame(width: 16, height: 16).accessibilityHidden(true)
            }
            if !display.app.isEmpty {
                Text(display.app).fontWeight(.semibold).lineLimit(1).truncationMode(.middle)
                if !display.context.isEmpty { Text("·").accessibilityHidden(true) }
            }
            if !display.context.isEmpty {
                Text(display.context).fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.system(size: 12))
        .foregroundStyle(palette.muted)
        .frame(minHeight: 17, alignment: .leading)
    }

    @ViewBuilder private var task: some View {
        switch display.phase {
        case .entry:
            ControlCommandField(display: display, palette: palette)
                .frame(maxWidth: .infinity, minHeight: 22)
        case .listening:
            HStack(spacing: 12) {
                Text("Listening")
                ControlWave(display: display, palette: palette)
                    .foregroundStyle(palette.record)
            }
        case .choosing(let id):
            HStack(spacing: 5) {
                ForEach(Array(display.options.enumerated()), id: \.offset) { index, option in
                    let label = option.name
                    Button {
                        display.send(.choose(id, index + 1))
                    } label: {
                        ControlNumber(value: index + 1)
                    }
                    .buttonStyle(ControlPress())
                    .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: [])
                    .accessibilityLabel("Choose \(index + 1), \(label)")
                    .help(label)
                }
            }
        case .problem(.plan):
            VStack(alignment: .leading, spacing: 7) {
                message
                if display.offersPicture {
                    Toggle("Include a picture of this window", isOn: $display.sharePicture)
                        .font(.system(size: 12))
                        .toggleStyle(.checkbox)
                        .help("Share a new picture only when you ask for another step.")
                }
            }
        default: message
        }
    }

    @ViewBuilder private var message: some View {
        let text = Text(display.title)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        if display.needsExpansion && !display.expanded {
            Text(display.title).lineLimit(2).truncationMode(.tail)
        } else if display.expanded {
            ViewThatFits(in: .vertical) {
                text
                ScrollView { text }.frame(height: 180).scrollIndicators(.visible)
            }
            .frame(maxHeight: 180)
        } else {
            text
        }
    }

    @ViewBuilder private var actions: some View {
        switch display.phase {
        case .entry:
            if display.empty {
                let hint = display.shortcut.isEmpty ? "" : " (hold \(display.shortcut))"
                icon("mic.fill", label: "Speak a command" + hint, action: .speak, primary: palette.ink)
            } else {
                icon("arrow.up", label: display.submitLabel, action: .submit, primary: palette.ink)
            }
        case .listening:
            icon("stop.fill", label: "Finish speaking", action: .finish, primary: palette.record)
                .background { ControlLight(display: display, palette: palette, radius: 37) }
        case .busy:
            ProgressView().controlSize(.small).frame(width: 36, height: 36)
        case .choosing(let id):
            if display.hasPrevious || display.hasNext {
                icon("chevron.left", label: "Previous controls", action: .page(id, forward: false), size: 26)
                    .disabled(!display.hasPrevious).opacity(display.hasPrevious ? 1 : 0.35)
                icon("chevron.right", label: "More controls", action: .page(id, forward: true), size: 26)
                    .disabled(!display.hasNext).opacity(display.hasNext ? 1 : 0.35)
            }
            icon("mic.fill", label: "Say a number", action: .speak, primary: palette.ink)
        case .review(let id, let more):
            edit
            if display.needsExpansion && !display.expanded {
                primary("Read all", action: .expand)
            } else {
                primary(more ? "Run & plan" : "Run", action: .approve(id))
                    .keyboardShortcut(.return, modifiers: .command)
                    .help(
                        more && display.sharePicture
                            ? "Approve this step and share a fresh window picture to plan the next one"
                            : "Approve this step (⌘Return)")
            }
        case .checking(let id, let plan):
            primary(plan ? "Next & plan" : "Continue", action: .confirm(id))
                .help(
                    plan
                        ? (display.sharePicture
                            ? "Confirm and share a new picture for the next step"
                            : "Confirm and share fresh labels for the next step")
                        : "Confirm the result and continue the command")
        case .problem(let recovery):
            switch recovery {
            case .look:
                edit
                primary("Look", action: .look)
                    .help("Use a picture of this window on your Mac for this Control session")
            case .permission:
                edit
                primary("Allow…", action: .permission)
            case .plan:
                edit
                primary("Share & plan", action: .plan)
            case .suggest:
                edit
                primary("Suggest", action: .suggest)
            case .type: primary("Type", action: .edit)
            case .edit: primary("Edit", action: .edit)
            }
        case .point where display.canFollow:
            primary("Review", action: .follow)
                .help("Review a step for this control")
        case .notice, .success, .point:
            icon("plus", label: "New command", action: .edit, primary: palette.ink)
        }
    }

    private var edit: some View { icon("pencil", label: "Edit command", action: .edit, size: 30) }

    private func primary(_ label: String, action: ControlDisplay.Action) -> some View {
        Button {
            display.send(action)
        } label: {
            Text(label)
                .font(.system(size: 14, weight: .semibold))
                .padding(.horizontal, 16)
                .frame(minHeight: 36)
                .foregroundStyle(palette.surface)
                .background(palette.ink, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(ControlPress(light: palette.focus))
        .fixedSize()
    }

    private func icon(
        _ symbol: String, label: String, action: ControlDisplay.Action, primary: Color? = nil, size: CGFloat = 36
    ) -> some View {
        Button {
            display.send(action)
        } label: {
            Image(systemName: symbol)
                .font(.system(size: primary == nil ? 12 : 16, weight: .semibold))
                .foregroundStyle(primary == nil ? palette.muted : palette.surface)
                .frame(width: size, height: size)
                .background(primary ?? .clear, in: Circle())
                .contentShape(Circle())
        }
        .accessibilityLabel(label)
        .help(label)
        .buttonStyle(ControlPress(secondary: primary == nil, light: display.listening ? palette.record : palette.focus))
    }
}

struct ControlPress: ButtonStyle {
    var secondary = false
    var light: Color = .clear
    @State private var hovering = false
    @Environment(\.reducedControlMotion) private var reduced
    @Environment(\.solidControlBar) private var solid

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(.primary.opacity(secondary && hovering ? 0.08 : 0), in: Capsule())
            .background {
                if !secondary && !solid {
                    Capsule().fill(light).blur(radius: 7)
                        .opacity(configuration.isPressed ? 0.42 : hovering ? 0.30 : 0.15)
                        .animation(reduced ? nil : .easeInOut(duration: 0.12), value: hovering)
                        .allowsHitTesting(false)
                }
            }
            .opacity(configuration.isPressed ? 0.83 : 1)
            .scaleEffect(configuration.isPressed && !reduced ? 0.96 : 1)
            .animation(
                reduced ? nil : .timingCurve(0.23, 1, 0.32, 1, duration: configuration.isPressed ? 0.11 : 0.08),
                value: configuration.isPressed
            )
            .onHover { hovering = $0 }
    }
}
