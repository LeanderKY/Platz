import SwiftUI

struct OverviewView: View {
    @Environment(AppModel.self) private var model
    @State private var confirmSafe = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                header
                CapacityBar(volume: model.displayVolume, kindBytes: model.kindBytes, unscanned: model.unscannedBytes, height: 26)
                    .id(model.treeVersion)
                legend
                actionCards
                if model.customRoot == nil { GrowthCard() }
                biggestFolders
                footer
            }
            .pageFrame()
        }
        .navigationTitle("Übersicht")
        .toolbar {
            ToolbarItem {
                Menu {
                    Button("Ganzen Mac scannen") { model.scanWholeMac() }
                    Button("Ordner oder Laufwerk scannen…") { model.scanFolder() }
                } label: {
                    Label("Scannen", systemImage: "externaldrive.badge.plus")
                } primaryAction: {
                    model.startScan()
                }
                .help("Neu scannen (⌘R) – oder einen anderen Ordner bzw. ein Laufwerk wählen")
            }
        }
        .sheet(isPresented: $confirmSafe) { SafeCleanSheet() }
    }

    private var header: some View {
        HStack(alignment: .lastTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text(model.customRoot.map { "\(model.displayVolume.name) · \($0.lastPathComponent)" } ?? model.volume.name)
                    .font(.headline)
                    .foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(Fmt.gb(model.displayVolume.freeImportant))
                        .font(.system(size: 52, weight: .semibold, design: .rounded).monospacedDigit())
                        .contentTransition(.numericText())
                    Text("frei von \(Fmt.gb(model.displayVolume.total))")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                if model.displayVolume.freeFraction < 0.05 {
                    Label("Fast voll", systemImage: "exclamationmark.triangle.fill")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.orange)
                }
                if let d = model.daysUntilFull, d < 120 {
                    Text(d < 1.5 ? "Bei diesem Tempo morgen voll" : "Bei diesem Tempo in ~\(Int(d.rounded())) Tagen voll")
                        .font(.callout)
                        .foregroundStyle(d < 14 ? Color.orange : Color.secondary)
                        .help("Aus dem freien Speicher deiner letzten Scans hochgerechnet")
                }
            }
        }
        .animation(.snappy, value: model.volume.freeImportant)
    }

    private var legend: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 10)], alignment: .leading, spacing: 10) {
            ForEach(Kind.allCases.filter { model.kindBytes[$0.rawValue] > 50_000_000 }.sorted { model.kindBytes[$0.rawValue] > model.kindBytes[$1.rawValue] }) { k in
                Button {
                    model.filesQuery = FileQuery.word(for: k) + " >50mb"
                    model.section = .files
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: k.symbol)
                            .foregroundStyle(k.color)
                            .frame(width: 22)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(k.title).font(.callout)
                            Text(Fmt.gb(model.kindBytes[k.rawValue])).font(.callout.weight(.semibold).monospacedDigit())
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(10)
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("\(k.title) in der Dateiliste zeigen")
            }
            if model.unscannedBytes > 1_000_000_000 {
                HStack(spacing: 10) {
                    Image(systemName: "lock").foregroundStyle(.secondary).frame(width: 22)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(model.customRoot == nil ? "System & geschützt" : "Rest des Laufwerks").font(.callout)
                        Text(Fmt.gb(model.unscannedBytes)).font(.callout.weight(.semibold).monospacedDigit())
                    }
                    Spacer(minLength: 0)
                }
                .padding(10)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .help("macOS, Schnappschüsse, Daten anderer Apps und Bereiche ohne Zugriff")
            }
        }
    }

    private var actionCards: some View {
        HStack(alignment: .top, spacing: 14) {
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    Label("Aufräumen", systemImage: "sparkles").font(.headline).foregroundStyle(.tint)
                    Text("Bis zu \(Fmt.gb(model.reclaimable))")
                        .font(.system(size: 30, weight: .semibold, design: .rounded))
                    Text("\(Fmt.gb(model.reclaimableSafe)) davon ganz ohne Risiko: Caches und Build-Daten, die sich selbst neu erstellen.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Button("Sicheres jetzt aufräumen…") { confirmSafe = true }
                            .buttonStyle(.borderedProminent)
                            .disabled(model.reclaimableSafe == 0)
                        Button("Alles ansehen") { model.section = .cleanup }
                    }
                    .padding(.top, 4)
                }
            }
            VStack(spacing: 14) {
                Card {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Label("Papierkorb", systemImage: "trash").font(.headline)
                            Text(model.trashSize > 0 ? Fmt.gb(model.trashSize) : "leer")
                                .font(.title2.weight(.semibold).monospacedDigit())
                            if model.trashSize > 0 {
                                Text("Erst beim Leeren wirklich frei").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Button("Leeren…") { confirmEmptyTrash() }
                            .disabled(model.trashSize == 0)
                    }
                }
                Card {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Label("Downloads", systemImage: "arrow.down.circle").font(.headline)
                            let n = Organizer.plan(folder: URL(fileURLWithPath: model.home + "/Downloads")).count
                            Text(n == 0 ? "aufgeräumt" : "\(n) lose Dateien")
                                .font(.title2.weight(.semibold).monospacedDigit())
                        }
                        Spacer()
                        Button("Ordnen") { model.section = .organize }
                    }
                }
            }
            .frame(width: 300)
        }
    }

    private var biggestFolders: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Grösste Ordner", subtitle: "Antippen öffnet die Karte an dieser Stelle.")
            let top = topFolders()
            let maxSize = Double(top.first?.size ?? 1)
            VStack(spacing: 0) {
                ForEach(Array(top.enumerated()), id: \.element.id) { i, n in
                    Button {
                        model.mapFocus = n
                        model.section = .map
                    } label: {
                        HStack(spacing: 12) {
                            NodeIcon(node: n, size: 22)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(n.displayName).lineLimit(1)
                                Text(Fmt.homeRelative(n.parent?.path ?? "")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            .frame(width: 260, alignment: .leading)
                            ProportionBar(fraction: Double(n.size) / maxSize, color: n.kind.color)
                            Text(Fmt.gb(n.size))
                                .font(.callout.monospacedDigit())
                                .frame(width: 70, alignment: .trailing)
                        }
                        .padding(.vertical, 8)
                        .padding(.horizontal, 12)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if i < top.count - 1 { Divider().padding(.leading, 46) }
                }
            }
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(Fmt.count(model.scannedFiles)) Dateien · \(Fmt.gb(model.scannedBytes)) · in \(String(format: "%.1f", model.scanDuration).replacingOccurrences(of: ".", with: ",")) s gescannt")
                .font(.caption)
                .foregroundStyle(.secondary)
            if let note = model.skippedNote {
                HStack(spacing: 8) {
                    Image(systemName: "lock.shield").foregroundStyle(.secondary)
                    Text(note).font(.caption).foregroundStyle(.secondary)
                    Button("Zugriff geben") { model.openFullDiskAccessSettings() }
                        .controlSize(.small)
                }
            }
        }
    }

    /// Folders two levels deep that hold the most, skipping containers that only wrap others.
    private func topFolders() -> [Node] {
        guard let root = model.root else { return [] }
        var list: [Node] = []
        for top in root.children {
            for c in top.children where c.isDirectory {
                // Library and Applications are too coarse; show what is inside.
                if c.name == "Library" || c.name == "Developer" || c.name == "Documents" {
                    list += c.children.filter { $0.isDirectory }
                } else {
                    list.append(c)
                }
            }
        }
        return Array(list.sorted { $0.size > $1.size }.prefix(10))
    }

    private func confirmEmptyTrash() {
        let alert = NSAlert()
        alert.messageText = "Papierkorb leeren?"
        alert.informativeText = "\(Fmt.gb(model.trashSize)) werden endgültig gelöscht. Das lässt sich nicht rückgängig machen."
        alert.addButton(withTitle: "Leeren")
        alert.addButton(withTitle: "Abbrechen")
        alert.buttons.first?.hasDestructiveAction = true
        if alert.runModal() == .alertFirstButtonReturn { model.emptyTrash() }
    }
}

/// One click for everything that rebuilds itself.
struct SafeCleanSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var permanently = true

    var safeFindings: [Finding] { model.findings.filter { $0.safety == .safe } }
    var items: [Node] { safeFindings.flatMap { f in f.items.filter { f.preselect.contains(ObjectIdentifier($0)) } } }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Sicheres aufräumen").font(.title2.weight(.semibold))
            Text("Diese Daten legen Programme selbst wieder an. Deine eigenen Dateien bleiben unberührt.")
                .foregroundStyle(.secondary)
            VStack(spacing: 0) {
                ForEach(safeFindings) { f in
                    let sel = f.items.filter { f.preselect.contains(ObjectIdentifier($0)) }
                    if !sel.isEmpty {
                        HStack {
                            Image(systemName: f.symbol).frame(width: 22).foregroundStyle(.tint)
                            Text(f.title)
                            Spacer()
                            Text(Fmt.gb(sel.reduce(0) { $0 + $1.size })).monospacedDigit()
                        }
                        .padding(.vertical, 8)
                        Divider()
                    }
                }
            }
            Toggle("Sofort löschen statt in den Papierkorb", isOn: $permanently)
            Text(permanently ? "Der Platz ist sofort frei." : "Der Platz wird erst frei, wenn du den Papierkorb leerst.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Abbrechen") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("\(Fmt.gb(items.reduce(0) { $0 + $1.size })) aufräumen") {
                    let list = items
                    if permanently { model.deletePermanently(list) } else { model.trash(list) }
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(items.isEmpty)
            }
        }
        .padding(24)
        .frame(width: 480)
    }
}

extension FileQuery {
    static func word(for k: Kind) -> String {
        switch k {
        case .apps: "apps"
        case .dev: "dev"
        case .ai: "ki"
        case .media: "medien"
        case .audio: "audio"
        case .documents: "dokumente"
        case .archives: "archive"
        case .caches: "caches"
        case .mail, .other: ""
        }
    }
}

/// Was seit dem letzten Scan dazugekommen ist – damit man sieht, was den Mac immer wieder füllt.
struct GrowthCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                SectionHeader(title: "Was ist gewachsen?", subtitle: subtitle)
                Spacer()
                if model.freeHistory.count >= 2 { FreeSparkline(points: model.freeHistory).frame(width: 180, height: 38) }
            }
            if model.growthSince == nil {
                Card {
                    Label("Ab jetzt merkt sich Platz bei jedem Scan die Ordnergrössen. Beim nächsten Mal siehst du hier, was dazugekommen ist – zum Beispiel ein Programm, das heimlich Gigabytes anlegt.", systemImage: "clock.badge.checkmark")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            } else if model.growth.isEmpty {
                Card {
                    Label("Seit dem letzten Scan hat sich nichts Grosses verändert.", systemImage: "checkmark.circle")
                        .foregroundStyle(.secondary)
                }
            } else {
                VStack(spacing: 0) {
                    let list = Array(model.growth.prefix(6))
                    ForEach(Array(list.enumerated()), id: \.element.id) { i, g in
                        Button {
                            if let n = model.node(at: g.path) {
                                model.mapFocus = n.isDirectory ? n : n.parent
                                model.section = .map
                            }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: g.delta > 0 ? "arrow.up.right" : "arrow.down.right")
                                    .foregroundStyle(g.delta > 0 ? Color.orange : Color.green)
                                    .frame(width: 20)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text((g.path as NSString).lastPathComponent).lineLimit(1)
                                    Text(Knowledge.explain(g.path)?.text ?? Fmt.homeRelative((g.path as NSString).deletingLastPathComponent))
                                        .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                                }
                                Spacer()
                                Text((g.delta > 0 ? "+" : "−") + Fmt.bytes(abs(g.delta)))
                                    .font(.callout.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(g.delta > 0 ? Color.orange : Color.green)
                                Text("jetzt " + Fmt.bytes(g.now)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                    .frame(width: 90, alignment: .trailing)
                            }
                            .padding(.vertical, 8).padding(.horizontal, 12)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if i < list.count - 1 { Divider().padding(.leading, 44) }
                    }
                }
                .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
    }

    private var subtitle: String {
        guard let d = model.growthSince else { return "Vergleicht jeden Scan mit dem letzten." }
        let net = model.growth.reduce(Int64(0)) { $0 + $1.delta }
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: "de_CH")
        let when = f.localizedString(for: d, relativeTo: Date())
        if net == 0 { return "Seit dem Scan \(when)." }
        return "Seit dem Scan \(when): " + (net > 0 ? "+" : "−") + Fmt.bytes(abs(net)) + " in diesen Ordnern."
    }
}

/// Freier Speicher über die letzten Scans
struct FreeSparkline: View {
    let points: [(Date, Int64)]
    var body: some View {
        GeometryReader { g in
            let vals = points.map { Double($0.1) }
            let lo = vals.min() ?? 0, hi = max((vals.max() ?? 1), lo + 1)
            Path { p in
                for (i, v) in vals.enumerated() {
                    let x = g.size.width * CGFloat(i) / CGFloat(max(1, vals.count - 1))
                    let y = g.size.height * (1 - CGFloat((v - lo) / (hi - lo)))
                    if i == 0 { p.move(to: .init(x: x, y: y)) } else { p.addLine(to: .init(x: x, y: y)) }
                }
            }
            .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
        .help("Freier Speicher bei den letzten \(points.count) Scans")
    }
}
