import SwiftUI

struct OrganizeView: View {
    @Environment(AppModel.self) private var model
    @State private var folderPath = NSHomeDirectory() + "/Downloads"
    @State private var plan: [Organizer.Move] = []
    @State private var expanded: Set<String> = []
    @State private var lastBatch: [(from: URL, to: URL, size: Int64)] = []
    @State private var autoFolders: [String] = AutoOrganizer.shared.enabledFolders
    @State private var loginItem = LoginItem.isEnabled

    var groups: [(String, [Organizer.Move])] {
        Dictionary(grouping: plan, by: \.group).sorted { $0.value.count > $1.value.count }.map { ($0.key, $0.value) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Ordnen").font(.system(size: 30, weight: .semibold, design: .rounded))
                    Text("Platz sortiert lose Dateien in Unterordner nach Art: Bilder, Dokumente, Installer … Bildschirmfotos kommen nach Monat sortiert in einen eigenen Ordner. Ordner bleiben, wo sie sind, laufende Downloads werden nicht angefasst.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 10) {
                    Picker("Ordner", selection: $folderPath) {
                        Text("Downloads").tag(NSHomeDirectory() + "/Downloads")
                        Text("Schreibtisch").tag(NSHomeDirectory() + "/Desktop")
                        Text("Dokumente").tag(NSHomeDirectory() + "/Documents")
                        if ![NSHomeDirectory() + "/Downloads", NSHomeDirectory() + "/Desktop", NSHomeDirectory() + "/Documents"].contains(folderPath) {
                            Text((folderPath as NSString).lastPathComponent).tag(folderPath)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(maxWidth: 420)
                    Button("Anderer…") { pickFolder() }
                }

                if plan.isEmpty {
                    Card {
                        HStack(spacing: 14) {
                            Image(systemName: "checkmark.circle.fill").font(.largeTitle).foregroundStyle(.green)
                            VStack(alignment: .leading) {
                                Text("Alles geordnet").font(.headline)
                                Text("In „\((folderPath as NSString).lastPathComponent)“ liegen keine losen Dateien mehr.").foregroundStyle(.secondary)
                            }
                            Spacer()
                            if !lastBatch.isEmpty {
                                Button("Rückgängig") { undoLast() }
                            }
                        }
                    }
                } else {
                    HStack {
                        Text("\(plan.count) Dateien · \(groups.count) Ordner").font(.headline)
                        Spacer()
                        Button {
                            let done = Organizer.apply(plan)
                            model.recordMoves(done)
                            lastBatch = done
                            model.showToast("\(done.count) Dateien geordnet")
                            refresh()
                        } label: { Label("Jetzt ordnen", systemImage: "wand.and.stars") }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 12)], spacing: 12) {
                        ForEach(groups, id: \.0) { g in
                            groupCard(g.0, g.1)
                        }
                    }
                }

                Divider()
                VStack(alignment: .leading, spacing: 10) {
                    Toggle(isOn: Binding(get: { autoFolders.contains(folderPath) }, set: { on in
                        if on { autoFolders.append(folderPath) } else { autoFolders.removeAll { $0 == folderPath } }
                        AutoOrganizer.shared.enabledFolders = autoFolders
                    })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("„\((folderPath as NSString).lastPathComponent)“ automatisch ordnen")
                            Text("Neue Dateien werden jede Minute einsortiert, solange Platz läuft (auch nur in der Menüleiste).")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .toggleStyle(.switch)
                    Toggle(isOn: Binding(get: { UserDefaults.standard.object(forKey: "lowSpaceWarning") as? Bool ?? true },
                                         set: { UserDefaults.standard.set($0, forKey: "lowSpaceWarning") })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Warnen, wenn der Speicher knapp wird")
                            Text("Unter 8 GB frei meldet sich Platz mit einer Mitteilung (höchstens alle 3 Stunden).")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .toggleStyle(.switch)
                    Toggle(isOn: Binding(get: { loginItem }, set: { on in LoginItem.set(on); loginItem = LoginItem.isEnabled })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Platz bei der Anmeldung starten")
                            Text("Zeigt den freien Speicher in der Menüleiste und hält das automatische Ordnen am Laufen.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .toggleStyle(.switch)
                }
            }
            .pageFrame()
        }
        .navigationTitle("Ordnen")
        .onAppear(perform: refresh)
        .onChange(of: folderPath) { _, _ in lastBatch = []; refresh() }
    }

    private func groupCard(_ name: String, _ moves: [Organizer.Move]) -> some View {
        Card(padding: 14) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: Organizer.symbol(for: name)).foregroundStyle(.tint).frame(width: 22)
                    Text(name).font(.headline)
                    Spacer()
                    Text("\(moves.count)").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                }
                let shown = expanded.contains(name) ? moves : Array(moves.prefix(4))
                ForEach(shown) { m in
                    HStack(spacing: 6) {
                        Text(m.from.lastPathComponent).font(.caption).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        if name == "Bildschirmfotos" {
                            Text(m.to.deletingLastPathComponent().lastPathComponent).font(.caption2).foregroundStyle(.secondary)
                        }
                        Text(Fmt.bytes(m.size)).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
                if moves.count > 4 {
                    Button(expanded.contains(name) ? "Weniger" : "Alle \(moves.count) zeigen") {
                        if expanded.contains(name) { expanded.remove(name) } else { expanded.insert(name) }
                    }
                    .buttonStyle(.link)
                    .font(.caption)
                }
            }
        }
    }

    private func refresh() {
        plan = Organizer.plan(folder: URL(fileURLWithPath: folderPath))
        if folderPath == NSHomeDirectory() + "/Downloads" { model.looseDownloads = plan.count }
    }

    private func undoLast() {
        var back = 0
        for m in lastBatch.reversed() {
            if (try? FileManager.default.moveItem(at: m.to, to: m.from)) != nil { back += 1 }
        }
        // Remove folders that are empty again.
        let dirs = Set(lastBatch.map { $0.to.deletingLastPathComponent() })
        for d in dirs.sorted(by: { $0.path.count > $1.path.count }) {
            if let c = try? FileManager.default.contentsOfDirectory(atPath: d.path), c.filter({ $0 != ".DS_Store" }).isEmpty {
                try? FileManager.default.removeItem(at: d)
                let parent = d.deletingLastPathComponent()
                if parent.lastPathComponent == "Bildschirmfotos", let c2 = try? FileManager.default.contentsOfDirectory(atPath: parent.path), c2.filter({ $0 != ".DS_Store" }).isEmpty {
                    try? FileManager.default.removeItem(at: parent)
                }
            }
        }
        for i in model.history.indices where lastBatch.contains(where: { $0.to.path == model.history[i].newPath }) {
            model.history[i].undone = true
        }
        model.saveHistory()
        model.showToast("\(back) Dateien zurückgelegt")
        lastBatch = []
        refresh()
    }

    private func pickFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Wählen"
        if panel.runModal() == .OK, let u = panel.url { folderPath = u.path }
    }
}

struct HistoryView: View {
    @Environment(AppModel.self) private var model

    var batches: [(UUID, [HistoryEntry])] {
        var order: [UUID] = []
        var map: [UUID: [HistoryEntry]] = [:]
        for e in model.history {
            if map[e.batch] == nil { order.append(e.batch) }
            map[e.batch, default: []].append(e)
        }
        return order.map { ($0, map[$0]!) }
    }

    var body: some View {
        Group {
            if model.history.isEmpty {
                ContentUnavailableView("Noch nichts passiert", systemImage: "clock", description: Text("Alles, was Platz verschiebt oder in den Papierkorb legt, erscheint hier und lässt sich zurückholen."))
            } else {
                List {
                    ForEach(batches, id: \.0) { batch, entries in
                        Section {
                            ForEach(entries.prefix(50)) { e in
                                HStack(spacing: 10) {
                                    Image(systemName: icon(e.action)).foregroundStyle(e.undone ? Color.secondary : Color.accentColor).frame(width: 20)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text((e.originalPath as NSString).lastPathComponent).strikethrough(e.undone).lineLimit(1)
                                        Text(subtitle(e)).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                                    }
                                    Spacer()
                                    Text(Fmt.bytes(e.size)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                    if e.canUndo {
                                        Button("Zurück") { model.undo(e) }.controlSize(.small)
                                    } else if e.undone {
                                        Text("zurückgeholt").font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                            if entries.count > 50 { Text("… und \(entries.count - 50) weitere").font(.caption).foregroundStyle(.secondary) }
                        } header: {
                            HStack {
                                Text(header(entries))
                                Spacer()
                                if entries.contains(where: \.canUndo) && entries.count > 1 {
                                    Button("Alles zurück") { model.undoBatch(batch) }.controlSize(.small)
                                }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Verlauf")
    }

    private func icon(_ a: HistoryEntry.Action) -> String {
        switch a {
        case .trashed: "trash"
        case .moved: "folder"
        case .deleted: "xmark.bin"
        }
    }

    private func subtitle(_ e: HistoryEntry) -> String {
        switch e.action {
        case .trashed: "aus " + Fmt.homeRelative((e.originalPath as NSString).deletingLastPathComponent) + " in den Papierkorb"
        case .moved: "nach " + Fmt.homeRelative(((e.newPath ?? "") as NSString).deletingLastPathComponent)
        case .deleted: "endgültig gelöscht aus " + Fmt.homeRelative((e.originalPath as NSString).deletingLastPathComponent)
        }
    }

    private func header(_ entries: [HistoryEntry]) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_CH")
        f.dateStyle = .medium
        f.timeStyle = .short
        let size = entries.reduce(Int64(0)) { $0 + $1.size }
        return f.string(from: entries[0].date) + " · \(entries.count) Einträge · " + Fmt.bytes(size)
    }
}

struct MenuBarLabel: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let low = model.volume.freeFraction < 0.03
        Label(Fmt.gb(model.volume.freeImportant), systemImage: low ? "externaldrive.badge.exclamationmark" : "internaldrive")
            .labelStyle(.titleAndIcon)
    }
}

struct MenuBarPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text(Fmt.gb(model.volume.freeImportant))
                    .font(.system(size: 30, weight: .semibold, design: .rounded).monospacedDigit())
                Text("frei").foregroundStyle(.secondary)
                Spacer()
                Text("von \(Fmt.gb(model.volume.total))").font(.caption).foregroundStyle(.secondary)
            }
            ProportionBar(fraction: 1 - model.volume.freeFraction, color: model.volume.freeFraction < 0.05 ? .orange : .accentColor)
            if let d = model.daysUntilFull, d < 60 {
                Label(d < 1.5 ? "Bei diesem Tempo morgen voll" : "In ~\(Int(d.rounded())) Tagen voll", systemImage: "chart.line.downtrend.xyaxis")
                    .font(.callout).foregroundStyle(d < 14 ? Color.orange : Color.secondary)
            }
            if model.phase == .done, model.reclaimableSafe > 0 {
                Text("\(Fmt.gb(model.reclaimableSafe)) lassen sich ohne Risiko freimachen.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Divider()
            VStack(alignment: .leading, spacing: 6) {
                menuButton("Platz öffnen", "macwindow") { show(.overview) }
                menuButton("Aufräumen", "sparkles") { show(.cleanup) }
                if model.phase == .done, model.reclaimableSafe > 100_000_000 {
                    menuButton("Ohne Risiko aufräumen (\(Fmt.gb(model.reclaimableSafe)))", "checkmark.shield") { safeClean() }
                }
                menuButton("Downloads jetzt ordnen", "folder.badge.gearshape") {
                    let done = Organizer.apply(Organizer.plan(folder: URL(fileURLWithPath: NSHomeDirectory() + "/Downloads")))
                    model.recordMoves(done)
                    model.showToast("\(done.count) Dateien geordnet")
                }
                menuButton(model.trashSize > 0 ? "Papierkorb leeren (\(Fmt.gb(model.trashSize)))" : "Papierkorb ist leer", "trash") {
                    let alert = NSAlert()
                    alert.messageText = "Papierkorb leeren?"
                    alert.informativeText = "\(Fmt.gb(model.trashSize)) werden endgültig gelöscht."
                    alert.addButton(withTitle: "Leeren")
                    alert.addButton(withTitle: "Abbrechen")
                    if alert.runModal() == .alertFirstButtonReturn { model.emptyTrash() }
                }
                .disabled(model.trashSize == 0)
                menuButton("Neu scannen", "arrow.clockwise") { model.startScan(); show(.overview) }
            }
            Divider()
            Button("Platz beenden") { NSApp.terminate(nil) }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(width: 300)
        .onAppear { model.volume = VolumeInfo.current(); model.refreshTrash() }
    }

    private func menuButton(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, 3)
    }

    /// Caches und Build-Daten, die sich selbst neu erstellen, nach Rückfrage sofort löschen
    private func safeClean() {
        let items = model.findings.filter { $0.safety == .safe }.flatMap { f in f.items.filter { f.preselect.contains(ObjectIdentifier($0)) } }
        guard !items.isEmpty else { return }
        let size = items.reduce(Int64(0)) { $0 + $1.size }
        let alert = NSAlert()
        alert.messageText = "\(Fmt.gb(size)) ohne Risiko freimachen?"
        alert.informativeText = "Caches und Build-Daten, die Programme selbst neu anlegen, werden sofort gelöscht. Deine eigenen Dateien bleiben unberührt."
        alert.addButton(withTitle: "Aufräumen")
        alert.addButton(withTitle: "Abbrechen")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn { model.deletePermanently(items) }
    }

    private func show(_ s: Pane) {
        model.section = s
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
    }
}
