import MorseShell
import SwiftUI

/// How a row looks: an app with its icon (nil keeps the icon's space empty), or a key cap.
enum PaperFace {
    case app(bundleID: String?)
    case key
    case text
}

typealias PaperFaces = (PickList.Row) -> PaperFace

/// The search field's words: "Search apps", and "No apps match “zz”".
struct PaperSearch {
    let prompt: String
    let noun: String
}

/// A trigger that opens a paper sheet to choose a value. `label` gets whether its sheet is
/// open. Pass `anchor` to line the sheet up with a bigger view than the trigger.
struct PaperPicker<Label: View>: View {
    let title: String
    let rows: [PickList.Row]
    let current: String?
    var faces: PaperFaces = { _ in .text }
    var search = PaperSearch(prompt: "Search", noun: "items")
    var edge: HorizontalEdge = .leading
    var anchor: PaperAnchor?
    /// A line under the rows, for what a choice does.
    var note: String?
    let choose: (PickList.Pick) -> Void
    @ViewBuilder let label: (Bool) -> Label
    @State private var sheet: PaperSheet?
    @State private var own = PaperAnchor()
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: toggle) { label(sheet != nil) }
            .buttonStyle(.plain)
            .background(PaperAnchorReader(anchor: own))
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Opens a list")
            .onDisappear { sheet?.close() }
            .onChange(of: isEnabled) { if !isEnabled { sheet?.close() } }
            #if DEBUG
                .onReceive(NotificationCenter.default.publisher(for: PaperSheetView.snapshotOpen)) { note in
                    guard note.object as? String == title else { return }
                    if sheet == nil { toggle() }
                    if let query = note.userInfo?["query"] as? String { sheet?.model.list.query = query }
                }
            #endif
    }

    private func toggle() {
        if let sheet { return sheet.close() }
        let list = PickList(rows: rows, current: current)
        sheet = PaperSheet(
            list: list, anchor: anchor ?? own, edge: edge, title: title, faces: faces, search: search,
            note: note, picked: choose, closed: { sheet = nil })
        sheet?.show()
    }
}

/// The trigger's own look: a quiet fill under the pointer, the selection's fill while open.
struct PaperTrigger<Content: View>: View {
    let open: Bool
    @ViewBuilder let content: Content
    @State private var hovered = false

    var body: some View {
        content
            .padding(.horizontal, Look.Space.x6)
            .frame(minHeight: Look.Row.compact)
            .background(
                open ? Look.selected : hovered ? Look.hover : Color.clear, in: .rect(cornerRadius: Look.Radius.sm)
            )
            .contentShape(.rect)
            .onHover { hovered = $0 }
    }
}

/// The sheet's float, drawn in its own click-through window behind the sheet. Under glass
/// only the shadow is drawn: the sheet's middle is cut out so the glass shows what's behind.
struct PaperShadow: View {
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.solidControls) private var solid

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Look.Radius.md)
        shape
            .fill(Look.sheet)
            .shadow(
                color: contrast == .increased ? .clear : Look.Float.color, radius: Look.Float.radius,
                y: Look.Float.y
            )
            .padding(Look.Float.room)
            .mask {
                if solid {
                    Rectangle()
                } else {
                    Rectangle().overlay { shape.padding(Look.Float.room).blendMode(.destinationOut) }
                        .compositingGroup()
                }
            }
    }
}

/// A picker sheet's surface: Liquid Glass with a paper tint, so it matches the system's menus
/// and still reads over any page. Solid paper with Reduce Transparency or Increase Contrast.
struct PaperSurface: ViewModifier {
    @Environment(\.solidControls) private var solid
    @Environment(\.colorScheme) private var scheme
    @Environment(\.pixelLength) private var pixel

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Look.Radius.md)
        if solid {
            content
                .background(Look.sheet, in: shape)
                .overlay { shape.strokeBorder(Look.rule, lineWidth: pixel).allowsHitTesting(false) }
                .clipShape(shape)
        } else if #available(macOS 26, *) {
            content
                .clipShape(shape)
                .background(Look.paper.opacity(scheme == .dark ? Look.Glass.darkTint : Look.Glass.lightTint), in: shape)
                .glassEffect(.regular, in: shape)
                .environment(\.appearsActive, true)
        } else {
            content
                .clipShape(shape)
                .background(Look.paper.opacity(scheme == .dark ? Look.Glass.darkTint : Look.Glass.lightTint), in: shape)
                .background(.regularMaterial, in: shape)
                .overlay { shape.strokeBorder(Look.rule, lineWidth: pixel).allowsHitTesting(false) }
        }
    }
}

/// What a paper sheet shows: an optional search, the rows, and a hairline before the actions.
struct PaperSheetView: View {
    static let minWidth: CGFloat = 200
    static let maxWidth: CGFloat = 280
    /// Room to read a note, and a whole account beside its model.
    static let noteWidth: CGFloat = 360
    #if DEBUG
        static let snapshotOpen = Notification.Name("MorsePaperSheetSnapshotOpen")
    #endif

    @Bindable var model: PaperSheetModel
    let title: String
    let faces: PaperFaces
    let search: PaperSearch
    var note: String?
    let width: CGFloat
    let choose: (PickList.Pick) -> Void
    let resized: (CGSize) -> Void
    @AccessibilityFocusState private var spoken: String?
    @Environment(\.pixelLength) private var pixel
    @Environment(\.solidControls) private var solid

    var body: some View {
        VStack(spacing: 0) {
            if model.list.showsSearch { field }
            list
            if let note {
                Hairline()
                Text(note).font(Look.callout).foregroundStyle(Look.quiet)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Look.Row.inset).padding(.vertical, Look.Space.x8)
            }
        }
        .frame(width: width)
        .modifier(PaperSurface())
        .fixedSize()
        .onGeometryChange(for: CGSize.self) {
            $0.size
        } action: {
            resized($0)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }

    private var field: some View {
        VStack(spacing: 0) {
            HStack(spacing: Look.Space.x8) {
                Image(systemName: "magnifyingglass").foregroundStyle(Look.quiet).accessibilityHidden(true)
                // Typing reaches the query through the sheet's key monitor, as with a system
                // menu, so the window behind stays active (its switches and the companion's
                // eyes keep their active look). The caret shows where the letters go.
                HStack(spacing: 0) {
                    Text(model.list.query)
                    Rectangle().fill(Look.ink).frame(width: pixel * 2, height: Look.Space.x16)
                    if model.list.query.isEmpty {
                        Text(search.prompt).foregroundStyle(Look.quiet).padding(.leading, Look.Space.x2)
                    }
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(search.prompt)
                .accessibilityValue(model.list.query)
                .accessibilityAddTraits(.isSearchField)
            }
            .font(Look.body)
            .foregroundStyle(Look.ink)
            .padding(.horizontal, Look.Row.inset)
            .frame(height: Look.Space.x32)
            Hairline()
        }
    }

    private var list: some View {
        let rows = model.list.visible
        let actions = rows.firstIndex(where: \.isAction)
        let divider = actions.map { $0 > 0 } ?? false
        let shown = CGFloat(max(rows.count, 1)) * Look.Row.compact + (divider ? 2 * Look.Space.x4 + pixel : 0)
        let height = min(shown, Look.Row.compact * 8.5) + 2 * Look.Space.x4
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    if rows.isEmpty {
                        Text("No \(search.noun) match “\(model.list.query)”")
                            .foregroundStyle(Look.quiet)
                            .padding(.horizontal, Look.Row.inset)
                            .frame(maxWidth: .infinity, minHeight: Look.Row.compact, alignment: .leading)
                    }
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                        if divider && index == actions { Hairline().padding(.vertical, Look.Space.x4) }
                        item(row)
                    }
                }
                .font(Look.body)
                .padding(Look.Space.x4)
            }
            .scrollIndicators(shown > height ? .automatic : .never)
            .frame(height: height)
            .onAppear {
                proxy.scrollTo(model.list.highlighted, anchor: .center)
                if !model.list.showsSearch { spoken = model.list.highlighted }
            }
            .onChange(of: model.keyboardMoved) {
                proxy.scrollTo(model.list.highlighted)
                spoken = model.list.highlighted
            }
        }
    }

    private func item(_ row: PickList.Row) -> some View {
        let current = row.id == model.list.current
        let pick: PickList.Pick = row.isAction ? .action(row.id) : .choice(row.id)
        return HStack(spacing: Look.Space.x8) {
            switch faces(row) {
            case .app(let bundleID):
                if let bundleID { AppIcon(bundleID: bundleID) } else { Color.clear.frame(width: 16, height: 16) }
                Text(row.name).lineLimit(1).truncationMode(.middle)
            case .key:
                Text(row.name)
                    .padding(.horizontal, Look.Space.x6)
                    .padding(.bottom, Look.Space.x2)
                    .modifier(KeySurface())
            case .text:
                Text(row.name).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: Look.Space.x12)
            if current { Image(systemName: "checkmark").accessibilityHidden(true) }
        }
        .foregroundStyle(Look.ink)
        .padding(.horizontal, Look.Row.inset)
        .frame(height: Look.Row.compact)
        .background(
            row.id == model.list.highlighted ? (solid ? Look.selected : Look.selectedPage) : Color.clear,
            in: .rect(cornerRadius: Look.Radius.sm)
        )
        .contentShape(.rect)
        .onHover { if $0 { model.list.highlight(row.id) } }
        .onTapGesture { choose(pick) }
        .id(row.id)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.name)
        .accessibilityAddTraits(current ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { choose(pick) }
        .accessibilityFocused($spoken, equals: row.id)
    }
}
