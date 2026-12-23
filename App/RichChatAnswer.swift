import MorseShell
import SwiftUI

/// Only completed, non-visual answers. Never interpret progress, choices or user input.
struct RichChatAnswer: View {
    let text: String
    let animate: Bool
    @State private var destination: URL?

    var body: some View {
        let blocks = RichReply(text).blocks
        VStack(alignment: .leading, spacing: Look.Space.x12) {
            ForEach(blocks.indices, id: \.self) { i in
                switch blocks[i] {
                case .paragraph(let words):
                    ChatAnswer(text: Self.inline(words), animate: animate)
                case .heading(let heading):
                    Text(Self.inline(heading)).font(Look.readingMedium).bold()
                case .steps(let items):
                    steps(items)
                case .code(let language, let source, let output):
                    snippet(language, source, output)
                case .table(let table):
                    ReplyTable(table: table).id(table.headers)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(CardVoices.morseInk)
        .tint(CardVoices.morseInk)
        .environment(
            \.openURL,
            OpenURLAction { url in
                guard RichReply.webLink(url) else { return .discarded }
                destination = url
                return .handled
            }
        )
        .alert(
            "Open in your browser?",
            isPresented: Binding(get: { destination != nil }, set: { if !$0 { destination = nil } }),
            presenting: destination
        ) { url in
            Button("Cancel", role: .cancel) {}
            Button("Open") { NSWorkspace.shared.open(url) }
        } message: { url in
            Text(verbatim: url.absoluteString)
        }
    }

    private static func inline(_ text: String) -> AttributedString {
        guard text.utf8.count <= 16000, !text.contains("!["), !text.contains("```"),
            let result = try? AttributedString(
                markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)),
            result.runs.allSatisfy({ $0.link.map(RichReply.webLink) ?? true })
        else { return AttributedString(text) }
        // A link is ink like the words around it, and underlined.
        var linked = result
        for run in result.runs where run.link != nil { linked[run.range].underlineStyle = .single }
        return linked
    }

    private func steps(_ items: [RichReply.Step]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(items.indices, id: \.self) { i in
                let item = items[i]
                let numbered = item.marker != "•"
                HStack(alignment: .top, spacing: Look.Space.x12) {
                    Text(verbatim: item.marker)
                        .font(Look.label)
                        .frame(minWidth: Look.Space.x20, minHeight: Look.Space.x20)
                        .background(CardVoices.morseInk.opacity(numbered ? 0.14 : 0), in: Capsule())
                    VStack(alignment: .leading, spacing: Look.Space.x2) {
                        if let title = item.title {
                            HStack(alignment: .firstTextBaseline) {
                                Text(verbatim: title).font(Look.readingMedium)
                                if let time = item.time {
                                    Spacer(minLength: Look.Space.x4)
                                    Text(verbatim: time).font(Look.detailLabel).opacity(0.8)
                                }
                            }
                        }
                        Text(Self.inline(item.detail)).font(item.title == nil ? Look.reading : Look.body)
                            .opacity(item.title == nil ? 1 : 0.85)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, i == items.count - 1 ? 0 : Look.Space.x12)
                }
                .background(alignment: .leading) {
                    if numbered && i < items.count - 1 {
                        Rectangle().fill(CardVoices.morseInk.opacity(0.2)).frame(width: 1)
                            .padding(.leading, Look.Space.x20 / 2).padding(.top, Look.Space.x24).padding(
                                .bottom, Look.Space.x4)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func snippet(_ language: String, _ source: String, _ output: String?) -> some View {
        VStack(alignment: .leading, spacing: Look.Space.x8) {
            Text(verbatim: language.isEmpty ? "Code" : language).font(Look.detailLabel).opacity(0.78)
            Divider()
            ScrollView(.horizontal) {
                Text(Self.colored(source)).font(Look.Print.Page.foot)
                    .lineSpacing(Look.Space.x4).fixedSize().textSelection(.enabled)
            }
            if let output {
                Divider()
                HStack(alignment: .firstTextBaseline, spacing: Look.Space.x12) {
                    Text("Output").font(Look.detailLabel).opacity(0.78)
                    Text(
                        output.hasPrefix("`") && output.hasSuffix("`") ? Self.inline(output) : AttributedString(output)
                    ).font(Look.Print.Page.foot)
                }
                .help("Output supplied in the reply. Morse did not run this example.")
            }
        }.padding(Look.Space.x12).background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: Look.Radius.lg))
    }

    private static func colored(_ source: String) -> AttributedString {
        var result = AttributedString()
        var start = source.startIndex
        for match in source.matches(
            of: /\b(?:let|var|func|if|else|guard|return|for|in|def|const|import|class|true|false|nil|[0-9]+)\b/)
        {
            result += AttributedString(source[start..<match.range.lowerBound])
            var token = AttributedString(match.output)
            token.foregroundColor = match.output.first?.isNumber == true ? Look.Artwork.gold : Look.Artwork.sky
            result += token
            start = match.range.upperBound
        }
        result += AttributedString(source[start...])
        return result
    }
}

private struct ReplyTable: View {
    let table: RichReply.Table
    @State private var selection: Int?
    private var active: Int? { selection ?? table.bars.keys.max() }

    var body: some View {
        Group {
            if table.headers.count > 3 {
                ScrollView(.horizontal) { grid.frame(width: CGFloat(table.headers.count) * 120) }
            } else {
                grid
            }
        }
        .padding(.horizontal, Look.Space.x12)
        .padding(.vertical, Look.Space.x4)
        .background(.white.opacity(0.045), in: RoundedRectangle(cornerRadius: Look.Radius.lg))
    }

    private var grid: some View {
        VStack(spacing: Look.Space.x8) {
            HStack(spacing: Look.Space.x8) {
                ForEach(table.headers.indices, id: \.self) { column in
                    Group {
                        if table.bars[column] != nil {
                            Button {
                                selection = column
                            } label: {
                                HStack(spacing: Look.Space.x4) {
                                    if active == column { Image(systemName: "chart.bar.fill") }
                                    Text(verbatim: table.headers[column])
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("Compare this column using bars")
                            .accessibilityAddTraits(active == column ? .isSelected : [])
                        } else {
                            Text(verbatim: table.headers[column])
                        }
                    }
                    .font(Look.detailLabel).opacity(active == column ? 1 : 0.78)
                    .frame(maxWidth: .infinity, alignment: column == 0 ? .leading : .trailing)
                }
            }
            ForEach(table.rows.indices, id: \.self) { row in
                Divider()
                HStack(alignment: .center, spacing: Look.Space.x8) {
                    ForEach(table.headers.indices, id: \.self) { column in
                        HStack(spacing: Look.Space.x6) {
                            if active == column, let fractions = table.bars[column] {
                                GeometryReader { g in
                                    Capsule().fill(.white.opacity(0.1))
                                        .overlay(alignment: .leading) {
                                            Capsule().fill(
                                                row == table.recommended
                                                    ? Look.capsuleInk : Look.capsuleInk.opacity(0.45)
                                            )
                                            .frame(width: g.size.width * fractions[row])
                                        }
                                }
                                .frame(height: Look.Space.x6).accessibilityHidden(true)
                            }
                            Text(verbatim: table.rows[row][column]).fixedSize(horizontal: false, vertical: true)
                                .layoutPriority(1)
                                .accessibilityLabel(table.headers[column] + " " + table.rows[row][column])
                        }
                        .frame(maxWidth: .infinity, alignment: column == 0 ? .leading : .trailing)
                    }
                }
                .font(row == table.recommended ? Look.bodyStrong : Look.body).monospacedDigit()
                .foregroundStyle(Look.capsuleInk)
                .opacity(row == table.recommended || table.recommended == nil ? 1 : 0.78)
                .accessibilityElement(children: .combine)
            }
        }.padding(.vertical, Look.Space.x8)
    }
}
