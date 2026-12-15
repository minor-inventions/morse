import AppKit
import SwiftUI

/// No real desktop is involved. The compositor samples the simulated editor
/// behind the production bar in this process's offscreen window.
struct ControlStage: View {
    let display: ControlDisplay
    let motion: CompanionMotion

    init(display: ControlDisplay, pose: CompanionPose = .awake) {
        self.display = display
        motion = CompanionMotion()
        motion.pose = pose
    }

    @Environment(\.colorScheme) private var scheme
    private var dark: Bool { scheme == .dark }
    private var completed: Bool { display.phase == .success }
    private var pointing: Bool {
        switch display.phase {
        case .point, .review: true
        default: false
        }
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            wallpaper
            editor
                .padding(.bottom, 78)
            Image(systemName: "cursorarrow").font(.system(size: 18, weight: .bold))
                .foregroundStyle(.black).shadow(color: .white, radius: 1)
                .position(x: display.busy ? 426 : 469, y: 211)
            ControlCompanion(display: display, motion: motion)
                .position(
                    x: pointing || completed ? 267 : 521, y: pointing || completed ? 162 : 184)
            ControlDock(display: display)
                .shadow(color: .black.opacity(dark ? 0.30 : 0.16), radius: 13, y: 7)
                .frame(height: 76)
                .padding(.bottom, 17)
        }
        .frame(width: 650, height: 343)
    }

    private var wallpaper: some View {
        ZStack {
            LinearGradient(
                colors: dark
                    ? [Color(red: 0.1, green: 0.12, blue: 0.25), Color(red: 0.23, green: 0.3, blue: 0.59)]
                    : [Color(red: 0.65, green: 0.77, blue: 0.96), Color(red: 0.64, green: 0.64, blue: 0.89)],
                startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(
                colors: [dark ? Color.indigo : Color(red: 0.93, green: 0.8, blue: 0.86), .clear],
                center: UnitPoint(x: 0.75, y: 0.1), startRadius: 4, endRadius: 380)
            Ellipse()
                .fill(
                    LinearGradient(
                        colors: dark
                            ? [.cyan.opacity(0.45), .blue.opacity(0.05)]
                            : [.white.opacity(0.85), .mint.opacity(0.1)], startPoint: .top, endPoint: .bottom)
                )
                .frame(width: 970, height: 345)
                .rotationEffect(.degrees(-16)).offset(x: 50, y: 260)
            Ellipse()
                .fill(
                    LinearGradient(
                        colors: dark
                            ? [.blue.opacity(0.42), .indigo.opacity(0.3)]
                            : [.white.opacity(0.65), .blue.opacity(0.12)], startPoint: .top, endPoint: .bottom)
                )
                .frame(width: 710, height: 400)
                .rotationEffect(.degrees(24)).offset(x: -190, y: 290)
        }
        .frame(width: 650, height: 343)
        .clipped()
    }

    private var editor: some View {
        VStack(spacing: 0) {
            Text("Editor Settings")
                .font(.system(size: 13, weight: .semibold))
                .frame(maxWidth: .infinity, minHeight: 42)
                .overlay(alignment: .leading) {
                    HStack(spacing: 7) {
                        ForEach([Color.red, .orange, .green], id: \.self) { color in
                            Circle().fill(color.opacity(0.82)).frame(width: 11, height: 11)
                        }
                    }.padding(.leading, 17)
                }
            Divider()
            HStack(alignment: .top, spacing: 144) {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Display").font(.system(size: 13, weight: .semibold))
                    Toggle("Line Numbers", isOn: .constant(completed))
                        .overlay { if pointing { ControlOutline().padding(.horizontal, -9).padding(.vertical, -7) } }
                    Toggle("Wrap Lines", isOn: .constant(false))
                }
                .toggleStyle(.checkbox)
                .font(.system(size: 13))
                .frame(width: 141, alignment: .leading)
                VStack(alignment: .leading, spacing: 9) {
                    line(1) {
                        let keyword = Text("let").foregroundStyle(dark ? Color.pink : .purple)
                        let greeting = Text("\"Hello, Morse!\"").foregroundStyle(dark ? Color.orange : .red)
                        Text("\(keyword) greeting = \(greeting)")
                    }
                    line(2) {
                        let function = Text("print").foregroundStyle(dark ? Color.cyan : .blue)
                        Text("\(function)(greeting)")
                    }
                    line(3) { Text("") }
                }
                .font(.system(size: 12, design: .monospaced))
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(dark ? .black.opacity(0.22) : .white.opacity(0.95), in: RoundedRectangle(cornerRadius: 10))
                .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.primary.opacity(0.09), lineWidth: 1) }
            }
            .padding(.horizontal, 30)
            .padding(.top, 28)
            Spacer(minLength: 0)
        }
        .frame(width: 604, height: 232)
        .background(dark ? Color(white: 0.16) : Color(white: 0.97), in: RoundedRectangle(cornerRadius: 20))
        .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(.white.opacity(0.22), lineWidth: 1) }
        .compositingGroup()
        .shadow(color: .black.opacity(0.16), radius: 18, y: 10)
    }

    private func line(_ number: Int, @ViewBuilder code: () -> some View) -> some View {
        HStack(spacing: 12) {
            if completed { Text(String(number)).foregroundStyle(.secondary) }
            code()
        }
        .padding(.leading, 15)
    }
}
