import SwiftUI

/// Settings editor for the menu bar item: saved presets, a live preview, and a
/// drag-and-drop block editor for the "with position" and "no position" layouts.
struct BarConfigurator: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var icons: IconCache

    @State private var editingPosition = true
    @State private var activeLine = 1               // where a clicked block lands: 0 = line 1, 1 = line 2
    @State private var targetedLine: Int?
    @State private var paletteTargeted = false
    @State private var naming = false
    @State private var presetName = ""
    @FocusState private var nameFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            presets
            preview
            editor
            options
        }
        .card()
    }

    // MARK: Current layout

    private var layout: BarLayout { editingPosition ? store.settings.barPosition : store.settings.barNormal }

    private func setLayout(_ l: BarLayout) {
        if editingPosition { store.settings.barPosition = l } else { store.settings.barNormal = l }
    }

    private func tokens(inLine line: Int) -> [BarToken] {
        if layout.singleLine { return line == 0 ? layout.all : [] }
        return line == 0 ? layout.top : layout.bottom
    }

    /// Moves a block into `line` (before `before`, or at the end), or removes it when `line` is nil.
    private func move(_ token: BarToken, toLine line: Int?, before: BarToken? = nil) {
        guard before != token else { return }
        var l = layout
        if l.singleLine {                       // edit the joined row, keep it in `top`
            l.top = l.all
            l.bottom = []
        }
        l.top.removeAll { $0 == token }
        l.bottom.removeAll { $0 == token }
        if let line {
            var row = (line == 0 || l.singleLine) ? l.top : l.bottom
            if let before, let i = row.firstIndex(of: before) { row.insert(token, at: i) } else { row.append(token) }
            if line == 0 || l.singleLine { l.top = row } else { l.bottom = row }
        }
        setLayout(l)
    }

    private func setSingleLine(_ single: Bool) {
        var l = layout
        guard l.singleLine != single else { return }
        if single {
            l.top = l.all
            l.bottom = []
            activeLine = 0
        }
        l.singleLine = single
        setLayout(l)
    }

    private func handleDrop(_ items: [String], line: Int?, before: BarToken? = nil) -> Bool {
        guard let raw = items.first, let token = BarToken(rawValue: raw) else { return false }
        if !editingPosition && token.needsPosition { return false }
        withAnimation(.easeOut(duration: 0.15)) { move(token, toLine: line, before: before) }
        return true
    }

    private var palette: [BarToken] {
        let used = Set(layout.all)
        return BarToken.allCases.filter { (editingPosition || !$0.needsPosition) && !used.contains($0) }
    }

    // MARK: Presets

    private var allPresets: [BarPreset] { BarPreset.builtIns + store.settings.barCustomPresets }

    private func isActive(_ p: BarPreset) -> Bool {
        p.position == store.settings.barPosition && p.normal == store.settings.barNormal
    }

    private var presets: some View {
        VStack(alignment: .leading, spacing: 7) {
            caption("Saved layouts")
            FlowLayout(spacing: 6) {
                ForEach(allPresets) { preset in
                    let active = isActive(preset)
                    let custom = store.settings.barCustomPresets.contains { $0.id == preset.id }
                    HStack(spacing: 5) {
                        Text(preset.name).font(.system(size: 11.5, weight: .semibold))
                        if custom {
                            Button {
                                store.settings.barCustomPresets.removeAll { $0.id == preset.id }
                            } label: {
                                Image(systemName: "xmark").font(.system(size: 7.5, weight: .bold))
                            }
                            .buttonStyle(.plain)
                            .help("Delete this saved layout")
                        }
                    }
                    .foregroundStyle(active ? Theme.bg : Theme.dim)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(active ? Theme.accent : Color.white.opacity(0.07)))
                    .contentShape(Capsule())
                    .onTapGesture {
                        withAnimation(.easeOut(duration: 0.15)) {
                            store.settings.barPosition = preset.position
                            store.settings.barNormal = preset.normal
                        }
                    }
                }
                if !naming && !allPresets.contains(where: isActive) {
                    Button {
                        presetName = "My layout \(store.settings.barCustomPresets.count + 1)"
                        naming = true
                        nameFocused = true
                    } label: {
                        Label("Save current", systemImage: "plus")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Capsule().strokeBorder(Theme.accent.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [3, 2])))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            if naming {
                HStack(spacing: 6) {
                    TextField("Layout name", text: $presetName)
                        .modifier(FieldStyle(focused: nameFocused))
                        .focused($nameFocused)
                        .onSubmit(savePreset)
                    Button("Save", action: savePreset)
                        .buttonStyle(AccentButtonStyle(enabled: !presetName.trimmingCharacters(in: .whitespaces).isEmpty))
                    Button("Cancel") { naming = false }
                        .buttonStyle(GhostButtonStyle())
                }
            }
        }
    }

    private func savePreset() {
        let name = presetName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        store.settings.barCustomPresets.append(
            BarPreset(name: name, position: store.settings.barPosition, normal: store.settings.barNormal))
        naming = false
    }

    // MARK: Preview

    /// A real position if there is one, otherwise sample numbers.
    private var positionContext: BarContext {
        if let p = store.positions.first { return store.barContext(for: p.coin) }
        let sample = Position(coin: "BTC", szi: 0.05, entryPx: 54_281, positionValue: 2_697.2, unrealizedPnl: -16.87,
                              returnOnEquity: -0.125, liquidationPx: 51_840, marginUsed: 134.86, leverage: 20,
                              leverageType: "cross", fundingSinceOpen: 0)
        var ctx = store.barContext(for: "BTC")
        ctx.price = ctx.price ?? 53_944
        ctx.dayChange = ctx.dayChange ?? -0.021
        ctx.funding = ctx.funding ?? 0.0000125
        ctx.volume = ctx.volume ?? 12.9e9
        ctx.position = sample
        return ctx
    }

    private var normalContext: BarContext {
        let held = Set(store.positions.map(\.coin))
        let coin = store.settings.favorites.first { !held.contains($0) } ?? (held.contains("ETH") ? "SOL" : "ETH")
        var ctx = store.barContext(for: coin)
        ctx.position = nil
        ctx.price = ctx.price ?? 1_614.4
        ctx.dayChange = ctx.dayChange ?? 0.0312
        ctx.funding = ctx.funding ?? 0.0000125
        ctx.volume = ctx.volume ?? 2.5e9
        return ctx
    }

    private func previewImage(_ ctx: BarContext) -> NSImage {
        let s = store.settings
        let content = BarContent(context: ctx, settings: s)
        return MenuBarRenderer.image(icon: s.barShowIcon ? icons.menuBarIcon(for: ctx.coin) : nil, content: content, height: 22)
    }

    private var preview: some View {
        VStack(spacing: 6) {
            previewCell("With position", positionContext, selected: editingPosition) { editingPosition = true }
            previewCell("No position", normalContext, selected: !editingPosition) { editingPosition = false }
        }
    }

    private func previewCell(_ title: String, _ ctx: BarContext, selected: Bool, action: @escaping () -> Void) -> some View {
        let image = previewImage(ctx)
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(selected ? Theme.accent : Theme.faint)
                Text("\(Int(image.size.width)) pt wide").numFont(10).foregroundStyle(Theme.faint)
            }
            .frame(width: 84, alignment: .leading)
            Image(nsImage: image)
                .frame(maxWidth: .infinity)
                .frame(height: 26)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color(white: 0.16)))
                .clipped()
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.black.opacity(0.22)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(selected ? Theme.accent.opacity(0.6) : Theme.stroke, lineWidth: 1))
        .contentShape(Rectangle())
        .onTapGesture(perform: action)
        .help("Edit this layout")
    }

    // MARK: Editor

    private var editor: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                caption(editingPosition ? "Layout with a position" : "Layout without a position")
                Spacer()
                segmented([("1 line", true), ("2 lines", false)], selection: layout.singleLine) { setSingleLine($0) }
            }

            lineZone(0)
            if !layout.singleLine { lineZone(1) }

            VStack(alignment: .leading, spacing: 6) {
                caption("Available blocks")
                FlowLayout(spacing: 5) {
                    ForEach(palette) { token in
                        chip(token, removable: false)
                            .onTapGesture {
                                withAnimation(.easeOut(duration: 0.15)) {
                                    move(token, toLine: layout.singleLine ? 0 : activeLine)
                                }
                            }
                    }
                    if palette.isEmpty {
                        Text("Every block is in use.").font(.system(size: 11)).foregroundStyle(Theme.faint)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(paletteTargeted ? 0.07 : 0.03)))
            .dropDestination(for: String.self) { items, _ in
                handleDrop(items, line: nil)
            } isTargeted: { paletteTargeted = $0 }

            Text("Drag blocks into a line, between blocks to reorder, or back here to remove. Clicking a block adds it to the highlighted line.")
                .font(.system(size: 10.5)).foregroundStyle(Theme.faint)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func lineZone(_ line: Int) -> some View {
        let row = tokens(inLine: line)
        let active = layout.singleLine || activeLine == line
        let targeted = targetedLine == line
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(layout.singleLine ? "Line" : "Line \(line + 1)")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(active ? Theme.accent : Theme.faint)
                .frame(width: 38, alignment: .leading)
            FlowLayout(spacing: 5) {
                ForEach(row) { token in
                    chip(token, removable: true)
                        .dropDestination(for: String.self) { items, _ in
                            handleDrop(items, line: line, before: token)
                        }
                }
                if row.isEmpty {
                    Text("Drop blocks here").font(.system(size: 11)).foregroundStyle(Theme.faint).padding(.vertical, 4)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.black.opacity(targeted ? 0.4 : 0.26)))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
            .strokeBorder(targeted ? Theme.accent : (active ? Theme.accent.opacity(0.45) : Theme.stroke),
                          style: StrokeStyle(lineWidth: 1, dash: row.isEmpty ? [4, 3] : [])))
        .contentShape(Rectangle())
        .onTapGesture { activeLine = line }
        .dropDestination(for: String.self) { items, _ in
            handleDrop(items, line: line)
        } isTargeted: { targetedLine = $0 ? line : (targetedLine == line ? nil : targetedLine) }
    }

    private func chip(_ token: BarToken, removable: Bool) -> some View {
        HStack(spacing: 5) {
            Image(systemName: "line.3.horizontal").font(.system(size: 7.5, weight: .bold)).opacity(0.45)
            Text(token.title).font(.system(size: 11, weight: .semibold))
            if removable {
                Button {
                    withAnimation(.easeOut(duration: 0.15)) { move(token, toLine: nil) }
                } label: {
                    Image(systemName: "xmark").font(.system(size: 7.5, weight: .bold)).opacity(0.7)
                        .frame(width: 12, height: 12)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Remove")
            }
        }
        .foregroundStyle(token.isLabel ? Theme.dim : Theme.text)
        .padding(.leading, 7)
        .padding(.trailing, removable ? 4 : 8)
        .padding(.vertical, 4)
        .background(Capsule().fill(token.isLabel ? Color.white.opacity(0.08) : Theme.accent.opacity(0.18)))
        .overlay(Capsule().strokeBorder(token.isLabel ? Theme.stroke : Theme.accent.opacity(0.3), lineWidth: 1))
        .contentShape(Capsule())
        .draggable(token.rawValue) {
            Text(token.title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.text)
                .padding(.horizontal, 9).padding(.vertical, 5)
                .background(Capsule().fill(Theme.cardHi))
        }
    }

    // MARK: Options

    private var options: some View {
        VStack(alignment: .leading, spacing: 8) {
            caption("Style")
            HStack(spacing: 14) {
                check("Coin icon", $store.settings.barShowIcon)
                check("$ sign", $store.settings.barDollarSign)
                check("Shorten (1.2K)", $store.settings.barCompact)
                check("Colors", $store.settings.barColorize)
            }
            HStack(spacing: 8) {
                Text("Text size").font(.system(size: 11.5)).foregroundStyle(Theme.dim)
                segmented(BarTextSize.allCases.map { ($0.label, $0) }, selection: store.settings.barTextSize) {
                    store.settings.barTextSize = $0
                }
                Spacer()
            }
        }
    }

    // MARK: Small pieces

    private func caption(_ text: String) -> some View {
        Text(text).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.dim)
    }

    private func check(_ title: String, _ binding: Binding<Bool>) -> some View {
        Toggle(isOn: binding) {
            Text(title).font(.system(size: 11.5)).foregroundStyle(Theme.dim).fixedSize()
        }
        .toggleStyle(.checkbox)
    }

    private func segmented<T: Equatable>(_ items: [(String, T)], selection: T, onSelect: @escaping (T) -> Void) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                let selected = item.1 == selection
                Button { onSelect(item.1) } label: {
                    Text(item.0)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(selected ? Theme.bg : Theme.dim)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(selected ? Theme.accent : .clear))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.black.opacity(0.28)))
    }
}

/// Left-to-right wrapping layout for chips.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    private func arrange(_ subviews: Subviews, maxWidth: CGFloat) -> (size: CGSize, origins: [CGPoint]) {
        var origins: [CGPoint] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, width: CGFloat = 0
        for sub in subviews {
            let size = sub.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            origins.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            width = max(width, x - spacing)
        }
        return (CGSize(width: width, height: y + rowHeight), origins)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(subviews, maxWidth: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = arrange(subviews, maxWidth: bounds.width)
        for (sub, origin) in zip(subviews, result.origins) {
            sub.place(at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y), proposal: .unspecified)
        }
    }
}
