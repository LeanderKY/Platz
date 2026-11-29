import SwiftUI

struct Tile: Identifiable {
    let id: Int
    let node: Node?
    let rect: CGRect
    let size: Int64
    let label: String
    let level: Int
    let color: Color
    let isRest: Bool
}

enum Treemap {
    /// Squarified treemap (Bruls et al.). Returns rects in the same order as `values`.
    static func layout(_ values: [Double], in rect: CGRect) -> [CGRect] {
        var out = [CGRect](repeating: .zero, count: values.count)
        let total = values.reduce(0, +)
        guard total > 0, rect.width > 0, rect.height > 0 else { return out }
        let scale = Double(rect.width * rect.height) / total
        var areas = values.map { $0 * scale }
        var remaining = rect
        var start = 0
        while start < areas.count {
            let short = Double(min(remaining.width, remaining.height))
            var end = start + 1
            var best = worst(areas[start..<end], short)
            while end < areas.count {
                let w = worst(areas[start...end], short)
                if w > best { break }
                best = w
                end += 1
            }
            let row = areas[start..<end]
            let rowArea = row.reduce(0, +)
            let horizontal = remaining.width >= remaining.height
            if horizontal {
                let w = CGFloat(rowArea / Double(remaining.height))
                var y = remaining.minY
                for i in start..<end {
                    let h = CGFloat(areas[i]) / w
                    out[i] = CGRect(x: remaining.minX, y: y, width: w, height: h)
                    y += h
                }
                remaining = CGRect(x: remaining.minX + w, y: remaining.minY, width: remaining.width - w, height: remaining.height)
            } else {
                let h = CGFloat(rowArea / Double(remaining.width))
                var x = remaining.minX
                for i in start..<end {
                    let w = CGFloat(areas[i]) / h
                    out[i] = CGRect(x: x, y: remaining.minY, width: w, height: h)
                    x += w
                }
                remaining = CGRect(x: remaining.minX, y: remaining.minY + h, width: remaining.width, height: remaining.height - h)
            }
            start = end
        }
        areas.removeAll()
        return out
    }

    private static func worst<C: Collection>(_ row: C, _ side: Double) -> Double where C.Element == Double {
        let s = row.reduce(0, +)
        guard let mx = row.max(), let mn = row.min(), s > 0, mn > 0 else { return .infinity }
        let s2 = s * s, w2 = side * side
        return max(w2 * mx / s2, s2 / (w2 * mn))
    }

    /// Two levels of tiles for a folder.
    static func tiles(for folder: Node, in rect: CGRect) -> [Tile] {
        var tiles: [Tile] = []
        var nextID = 0
        func entries(_ n: Node, limit: Int) -> [(Node?, Int64, String)] {
            var list: [(Node?, Int64, String)] = n.sortedChildren.filter { $0.size > 0 }.map { ($0, $0.size, $0.displayName) }
            if n.smallSize > 0 { list.append((nil, n.smallSize, "\(Fmt.count(n.smallCount)) kleine Dateien")) }
            list.sort { $0.1 > $1.1 }
            if list.count > limit {
                let rest = list[limit...].reduce(Int64(0)) { $0 + $1.1 }
                list = Array(list.prefix(limit)) + [(nil, rest, "\(list.count - limit) weitere")]
            }
            return list
        }
        func place(_ n: Node, in r: CGRect, level: Int) {
            let list = entries(n, limit: level == 0 ? 90 : 40)
            let rects = layout(list.map { Double($0.1) }, in: r)
            for (i, e) in list.enumerated() {
                let rr = rects[i]
                guard rr.width >= 2, rr.height >= 2 else { continue }
                let color = e.0?.kind.color ?? Color.gray
                tiles.append(Tile(id: nextID, node: e.0, rect: rr, size: e.1, label: e.2, level: level, color: color, isRest: e.0 == nil))
                nextID += 1
                if level == 0, let child = e.0, child.isDirectory, !child.children.isEmpty, rr.width > 110, rr.height > 70 {
                    let inner = CGRect(x: rr.minX + 4, y: rr.minY + 22, width: rr.width - 8, height: rr.height - 26)
                    place(child, in: inner, level: 1)
                }
            }
        }
        place(folder, in: rect, level: 0)
        return tiles
    }
}

struct MapView: View {
    @Environment(AppModel.self) private var model
    @State private var current: Node?
    @State private var hovered: Tile?
    @State private var trashCandidate: Node?

    var folder: Node? { current ?? model.homeNode ?? model.root }

    var body: some View {
        VStack(spacing: 0) {
            breadcrumbs
            Divider()
            GeometryReader { geo in
                if let folder {
                    let rect = CGRect(origin: .zero, size: geo.size).insetBy(dx: 10, dy: 10)
                    let tiles = Treemap.tiles(for: folder, in: rect)
                    ZStack(alignment: .topLeading) {
                        ForEach(tiles) { t in
                            TileView(tile: t, isHovered: hovered?.id == t.id || (hovered?.node != nil && hovered?.node?.parent === t.node && t.level == 0))
                                .frame(width: t.rect.width, height: t.rect.height)
                                .offset(x: t.rect.minX, y: t.rect.minY)
                                .onHover { inside in if inside { hovered = t } else if hovered?.id == t.id { hovered = nil } }
                                .onTapGesture(count: 2) { if let n = t.node, !n.isDirectory || n.isPackage { model.reveal([n]) } }
                                .onTapGesture { open(t) }
                                .contextMenu { menu(for: t) }
                        }
                    }
                    .id(folder.id.uuidString + "\(model.treeVersion)")
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
                }
            }
            .animation(.easeInOut(duration: 0.25), value: folder?.id)
            Divider()
            infoBar
        }
        .navigationTitle("Karte")
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button { up() } label: { Label("Zurück", systemImage: "chevron.left") }
                    .disabled(folder?.parent == nil)
                    .keyboardShortcut(.upArrow, modifiers: .command)
            }
        }
        .onAppear {
            if let f = model.mapFocus { current = f; model.mapFocus = nil }
        }
        .onChange(of: model.mapFocus) { _, f in
            if let f { current = f; model.mapFocus = nil }
        }
        .confirmationDialog("„\(trashCandidate?.displayName ?? "")“ in den Papierkorb legen?", isPresented: Binding(get: { trashCandidate != nil }, set: { if !$0 { trashCandidate = nil } })) {
            Button("In den Papierkorb (\(Fmt.bytes(trashCandidate?.size ?? 0)))", role: .destructive) {
                if let n = trashCandidate { model.trash([n]) }
                trashCandidate = nil
            }
        } message: {
            Text(trashCandidate.map { Fmt.homeRelative($0.path) } ?? "")
        }
    }

    private var breadcrumbs: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(chain(), id: \.id) { n in
                    Button(n.parent == nil ? "Mac" : n.displayName == model.home ? "Benutzerordner" : (n.name.hasPrefix("/") ? (n.name as NSString).lastPathComponent : n.name)) {
                        current = n
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(n === folder ? .primary : .secondary)
                    .fontWeight(n === folder ? .semibold : .regular)
                    if n !== folder { Image(systemName: "chevron.compact.right").foregroundStyle(.tertiary) }
                }
                Spacer()
                if let folder {
                    Text(Fmt.gb(folder.size)).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
    }

    private var infoBar: some View {
        HStack(spacing: 12) {
            if let t = hovered {
                if let n = t.node { NodeIcon(node: n, size: 20) } else { Image(systemName: "square.stack").frame(width: 20) }
                VStack(alignment: .leading, spacing: 1) {
                    Text(t.label).font(.callout.weight(.medium)).lineLimit(1)
                    if let n = t.node {
                        if let k = Knowledge.explain(n.path) {
                            Text(k.text + " " + k.verdict).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
                        } else {
                            Text(Fmt.homeRelative(n.path)).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        }
                    }
                }
                Spacer()
                if let n = t.node {
                    if n.isDirectory { Text("\(Fmt.count(n.fileCount)) Dateien").font(.caption).foregroundStyle(.secondary) }
                    Text("geändert " + Fmt.age(n.modified)).font(.caption).foregroundStyle(.secondary)
                    Text(n.kind.title).font(.caption).foregroundStyle(n.kind.color)
                }
                Text(Fmt.bytes(t.size)).font(.callout.weight(.semibold).monospacedDigit())
            } else {
                Text("Klicken öffnet einen Ordner, Rechtsklick für mehr. Doppelklick auf eine Datei zeigt sie im Finder.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 46)
    }

    private func chain() -> [Node] {
        var list: [Node] = []
        var n = folder
        while let cur = n { list.append(cur); n = cur.parent }
        return list.reversed()
    }

    private func open(_ t: Tile) {
        guard let n = t.node else { return }
        if n.isDirectory && !n.children.isEmpty {
            current = n
            hovered = nil
        } else if let p = n.parent, t.level == 1, p !== folder {
            current = p
        }
    }

    private func up() {
        if let p = folder?.parent { current = p }
    }

    @ViewBuilder
    private func menu(for t: Tile) -> some View {
        if let n = t.node {
            Button("Im Finder zeigen") { model.reveal([n]) }
            if !n.isDirectory || n.isPackage { Button("Öffnen") { model.open(n) } }
            if n.isDirectory && !n.children.isEmpty { Button("Hineinzoomen") { current = n } }
            if !model.isProtected(n) {
                Divider()
                Button("In den Papierkorb…") { trashCandidate = n }
            }
        }
    }
}

struct TileView: View {
    let tile: Tile
    let isHovered: Bool

    var body: some View {
        let r = tile.rect
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: tile.level == 0 ? 6 : 3, style: .continuous)
                .fill(fill)
            RoundedRectangle(cornerRadius: tile.level == 0 ? 6 : 3, style: .continuous)
                .strokeBorder(Color.white.opacity(isHovered ? 0.9 : (tile.level == 0 ? 0.18 : 0.12)), lineWidth: isHovered ? 2 : 1)
            if r.width > 54 && r.height > 18 {
                Group {
                    if tile.level == 0 {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(tile.label).font(.callout.weight(.semibold)).lineLimit(1).layoutPriority(1)
                            if r.width > 120 { Text(Fmt.bytes(tile.size)).font(.caption.monospacedDigit()).opacity(0.8).lineLimit(1) }
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(tile.label).font(.caption).lineLimit(1)
                            if r.height > 32 && r.width > 70 {
                                Text(Fmt.bytes(tile.size)).font(.caption2.monospacedDigit()).opacity(0.8)
                            }
                        }
                    }
                }
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.25), radius: 1, y: 0.5)
                .padding(.horizontal, 6)
                .padding(.vertical, tile.level == 0 ? 4 : 3)
                .frame(maxWidth: r.width, alignment: .leading)
            }
        }
        .contentShape(Rectangle())
        .animation(.easeOut(duration: 0.12), value: isHovered)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(tile.label), \(Fmt.bytes(tile.size))")
        .accessibilityHint(tile.node?.isDirectory == true ? "Öffnet den Ordner" : "")
        .accessibilityAddTraits(.isButton)
    }

    private var fill: some ShapeStyle {
        let base = tile.isRest ? Color.gray : tile.color
        let opacity: Double = tile.level == 0 ? 0.92 : 0.75
        return base.opacity(isHovered ? 1 : opacity).gradient
    }
}
