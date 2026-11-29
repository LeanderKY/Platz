import SwiftUI
import UniformTypeIdentifiers
import QuickLook

struct FileRow: Identifiable {
    let id: ObjectIdentifier
    let node: Node
    let name: String
    let size: Int64
    let modified: Date
    let kind: String
    let location: String
}

struct FilesView: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var rows: [FileRow] = []
    @State private var total: Int64 = 0
    @State private var matchCount = 0
    @State private var selection = Set<ObjectIdentifier>()
    @State private var sortOrder = [KeyPathComparator(\FileRow.size, order: .reverse)]
    @State private var showHelp = false
    @State private var preview: URL?

    static let presets: [(String, String)] = [
        ("Grösser als 1 GB", ">1gb"),
        ("Videos", "video >100mb"),
        ("Installer & Archive", "archive >20mb"),
        ("Alt und gross", ">200mb alt:1j"),
        ("Downloads", "in:downloads >10mb"),
        ("Schreibtisch", "in:desktop"),
        ("KI-Modelle", "ki >500mb"),
        ("Neu diese Woche", "neu:7 >50mb"),
    ]

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Self.presets, id: \.1) { p in
                        Button(p.0) { query = p.1 }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .tint(query == p.1 ? .accentColor : nil)
                    }
                    Button { showHelp.toggle() } label: { Image(systemName: "questionmark.circle") }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .popover(isPresented: $showHelp) { QueryHelp().padding(18).frame(width: 340) }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
            Divider()
            Table(rows, selection: $selection, sortOrder: $sortOrder) {
                TableColumn("Name", value: \.name) { r in
                    HStack(spacing: 8) {
                        NodeIcon(node: r.node, size: 18)
                        Text(r.name).lineLimit(1)
                    }
                }
                .width(min: 220, ideal: 320)
                TableColumn("Grösse", value: \.size) { r in
                    Text(Fmt.bytes(r.size)).monospacedDigit()
                }
                .width(min: 80, ideal: 90)
                TableColumn("Art", value: \.kind) { r in
                    Text(r.kind).foregroundStyle(r.node.kind.color)
                }
                .width(min: 90, ideal: 120)
                TableColumn("Geändert", value: \.modified) { r in
                    Text(Fmt.age(r.modified)).foregroundStyle(.secondary)
                }
                .width(min: 80, ideal: 100)
                TableColumn("Ort", value: \.location) { r in
                    Text(r.location).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
                }
            }
            .contextMenu(forSelectionType: ObjectIdentifier.self) { ids in
                let nodes = rows.filter { ids.contains($0.id) }.map(\.node)
                if !nodes.isEmpty {
                    Button("Im Finder zeigen") { model.reveal(nodes) }
                    if nodes.count == 1 {
                        Button("Vorschau (Leertaste)") { preview = nodes[0].url }
                        Button("Öffnen") { model.open(nodes[0]) }
                    }
                    Button("In neuen Ordner verschieben…") { moveToFolder(nodes) }
                    Divider()
                    Button("In den Papierkorb") { model.trash(nodes); recompute() }
                }
            } primaryAction: { ids in
                let nodes = rows.filter { ids.contains($0.id) }.map(\.node)
                model.reveal(nodes)
            }
            .onChange(of: sortOrder) { _, o in rows.sort(using: o) }
            .onKeyPress(.space) {
                guard let first = selectedNodes.first else { return .ignored }
                preview = preview == nil ? first.url : nil
                return .handled
            }
            .quickLookPreview($preview)
            Divider()
            HStack(spacing: 12) {
                Text(matchCount > rows.count ? "\(Fmt.count(rows.count)) von \(Fmt.count(matchCount)) Treffern · \(Fmt.gb(total))" : "\(Fmt.count(matchCount)) Treffer · \(Fmt.gb(total))")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                if !selection.isEmpty {
                    let nodes = selectedNodes
                    Text("\(nodes.count) ausgewählt · \(Fmt.bytes(nodes.reduce(0) { $0 + $1.size }))").font(.callout)
                    Button("Im Finder") { model.reveal(nodes) }
                    Button("In Ordner…") { moveToFolder(nodes) }
                    Button("In den Papierkorb") { model.trash(nodes); selection.removeAll(); recompute() }
                        .buttonStyle(.borderedProminent)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .searchable(text: $query, placement: .toolbar, prompt: "Suchen, z. B. video >1gb alt:6m")
        .navigationTitle("Dateien")
        .onAppear {
            if !model.filesQuery.isEmpty { query = model.filesQuery; model.filesQuery = "" }
            recompute()
        }
        .onChange(of: query) { _, _ in recompute() }
        .onChange(of: model.treeVersion) { _, _ in recompute() }
        .onChange(of: model.filesQuery) { _, q in if !q.isEmpty { query = q; model.filesQuery = "" } }
    }

    private var selectedNodes: [Node] { rows.filter { selection.contains($0.id) }.map(\.node) }

    private func recompute() {
        guard let root = model.root else { return }
        let q = FileQuery(query.isEmpty ? ">100mb" : query)
        let now = Date()
        var hits: [Node] = []
        root.forEachNode { n in
            if n.parent != nil, n.depth > 1, q.matches(n, now: now) { hits.append(n) }
        }
        // Packages count as one item; drop files inside a matched package.
        let packages = Set(hits.filter { $0.isPackage }.map(ObjectIdentifier.init))
        if !packages.isEmpty {
            hits = hits.filter { n in
                var p = n.parent
                while let cur = p { if packages.contains(ObjectIdentifier(cur)) { return false }; p = cur.parent }
                return true
            }
        }
        matchCount = hits.count
        total = hits.reduce(0) { $0 + $1.size }
        hits.sort { $0.size > $1.size }
        rows = hits.prefix(3000).map { n in
            FileRow(id: ObjectIdentifier(n), node: n, name: n.displayName, size: n.size, modified: n.modified, kind: n.kind.title,
                    location: Fmt.homeRelative(n.parent?.path ?? ""))
        }
        rows.sort(using: sortOrder)
        selection = selection.intersection(Set(rows.map(\.id)))
    }

    private func moveToFolder(_ nodes: [Node]) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Hierhin verschieben"
        panel.message = "Wähle einen Ordner oder lege einen neuen an."
        panel.directoryURL = nodes.first?.parent?.url
        if panel.runModal() == .OK, let url = panel.url {
            _ = model.move(nodes, to: url)
            model.startScan()
        }
    }
}

struct QueryHelp: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("So suchst du").font(.headline)
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                row("rechnung", "Name enthält „rechnung“")
                row(">1gb  <50mb", "Grösser bzw. kleiner als")
                row("video  bilder  dokumente", "Art der Datei")
                row(".pdf  typ:zip", "Dateiendung")
                row("alt:6m  alt:1j", "Älter als 6 Monate / 1 Jahr")
                row("neu:7", "In den letzten 7 Tagen geändert")
                row("in:downloads", "Liegt in einem Ordner mit diesem Namen")
                row("ordner", "Auch Ordner zeigen")
            }
            Text("Alles lässt sich kombinieren: video >500mb alt:1j in:desktop")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
    private func row(_ a: String, _ b: String) -> some View {
        GridRow {
            Text(a).font(.callout.monospaced())
            Text(b).font(.callout).foregroundStyle(.secondary)
        }
    }
}
