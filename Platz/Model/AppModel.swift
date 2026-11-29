import Foundation
import AppKit
import Observation

struct VolumeInfo {
    var name = "Macintosh HD"
    var total: Int64 = 0
    /// Free right now, without purgeable space.
    var free: Int64 = 0
    /// Free including what macOS can purge on its own.
    var freeImportant: Int64 = 0

    static func current(path: String = NSHomeDirectory()) -> VolumeInfo {
        let url = URL(fileURLWithPath: path)
        var v = VolumeInfo()
        if let r = try? url.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityKey,
                                                     .volumeAvailableCapacityForImportantUsageKey, .volumeLocalizedNameKey]) {
            v.total = Int64(r.volumeTotalCapacity ?? 0)
            v.free = Int64(r.volumeAvailableCapacity ?? 0)
            v.freeImportant = r.volumeAvailableCapacityForImportantUsage ?? v.free
            v.name = r.volumeLocalizedName ?? v.name
        }
        return v
    }

    var used: Int64 { max(0, total - freeImportant) }
    var freeFraction: Double { total > 0 ? Double(freeImportant) / Double(total) : 0 }
}

/// One thing the app did that can be undone.
struct HistoryEntry: Identifiable, Codable, Hashable {
    enum Action: String, Codable { case trashed, moved, deleted }
    var id = UUID()
    var date = Date()
    var action: Action
    var originalPath: String
    var newPath: String?
    var size: Int64
    var batch: UUID
    var undone = false

    var canUndo: Bool { !undone && action != .deleted && newPath != nil }
}

enum Pane: String, CaseIterable, Identifiable {
    case overview, cleanup, map, files, apps, duplicates, organize, history
    var id: String { rawValue }
    var title: String {
        switch self {
        case .overview: "Übersicht"
        case .cleanup: "Aufräumen"
        case .map: "Karte"
        case .files: "Dateien"
        case .apps: "Programme"
        case .duplicates: "Duplikate"
        case .organize: "Ordnen"
        case .history: "Verlauf"
        }
    }
    var symbol: String {
        switch self {
        case .overview: "internaldrive"
        case .cleanup: "sparkles"
        case .map: "square.grid.3x3.square"
        case .files: "magnifyingglass"
        case .apps: "square.stack.3d.up"
        case .duplicates: "doc.on.doc"
        case .organize: "folder.badge.gearshape"
        case .history: "clock.arrow.circlepath"
        }
    }
}

@MainActor
@Observable
final class AppModel {
    enum Phase: Equatable { case idle, scanning, done }

    static let shared = AppModel()

    var phase: Phase = .idle
    var section: Pane = .overview
    var root: Node?
    var volume = VolumeInfo.current()
    var kindBytes = [Int64](repeating: 0, count: Kind.allCases.count)
    var scannedFiles = 0
    var scannedBytes: Int64 = 0
    var scanErrors = 0
    var currentPath = ""
    var scanStarted = Date()
    var scanDuration: TimeInterval = 0
    var lastScan: Date?
    var findings: [Finding] = []
    var apps: [AppFootprint] = []
    /// Lose Dateien in Downloads (für die Karte auf der Übersicht)
    var looseDownloads = 0
    /// Statt des ganzen Macs nur diesen Ordner oder dieses Laufwerk scannen
    var customRoot: URL?
    /// Laufwerk der aktuellen Ansicht (eigener Ordner oder der Mac)
    var displayVolume: VolumeInfo { customRoot.map { VolumeInfo.current(path: $0.path) } ?? volume }
    var history: [HistoryEntry] = []
    var trashSize: Int64 = 0
    var hasFullDiskAccess = false
    var includeCloud = false
    var skippedNote: String?
    var toast: String?
    /// Set by other views to open the map at a folder.
    var mapFocus: Node?
    /// Set by the overview to pre-filter the file list.
    var filesQuery = ""
    /// Was seit dem letzten Scan gewachsen ist
    var growth: [Growth] = []
    var growthSince: Date?
    var freeHistory: [(Date, Int64)] = []
    /// Bumped whenever the tree changes, so views recompute.
    var treeVersion = 0

    @ObservationIgnored private var progressTimer: Timer?
    @ObservationIgnored private var quietRunning = false

    /// Tage, bis die Platte bei gleichem Tempo voll ist (aus den gespeicherten Scans, mindestens 20 Stunden Verlauf)
    var daysUntilFull: Double? {
        let pts = freeHistory
        guard pts.count >= 2, let first = pts.first, let last = pts.last,
              last.0.timeIntervalSince(first.0) >= 20 * 3600 else { return nil }
        let xs = pts.map { $0.0.timeIntervalSince(first.0) / 86400 }, ys = pts.map { Double($0.1) }
        let mx = xs.reduce(0, +) / Double(xs.count), my = ys.reduce(0, +) / Double(ys.count)
        var num = 0.0, den = 0.0
        for i in xs.indices { num += (xs[i] - mx) * (ys[i] - my); den += (xs[i] - mx) * (xs[i] - mx) }
        guard den > 0 else { return nil }
        let perDay = num / den
        guard perDay < -100_000_000 else { return nil }
        return Double(volume.freeImportant) / -perDay
    }

    let home = NSHomeDirectory()

    init() {
        loadHistory()
        hasFullDiskAccess = Self.checkFullDiskAccess()
        refreshTrash()
    }

    // MARK: - Scanning

    var skipPaths: Set<String> {
        var s: Set<String> = [home + "/Library/Mail", home + "/Library/Messages", home + "/.Trash"]
        if !hasFullDiskAccess {
            // These make macOS ask for permission and block until someone answers.
            s.formUnion([home + "/Library/Containers", home + "/Library/Group Containers", home + "/Library/Safari",
                         home + "/Library/Daemon Containers", home + "/Library/Application Support/AddressBook",
                         home + "/Library/Application Support/CallHistoryDB", home + "/Library/Biome",
                         home + "/Library/Suggestions", home + "/Library/PersonalizationPortrait"])
        }
        if !includeCloud { s.insert(home + "/Library/CloudStorage") }
        return s
    }

    /// quiet: im Hintergrund neu scannen, ohne die Ansicht umzuschalten (Menüleiste, alle 6 Stunden)
    func startScan(quiet: Bool = false) {
        guard phase != .scanning, !quietRunning else { return }
        UserDefaults.standard.set(true, forKey: "didScanOnce")
        hasFullDiskAccess = Self.checkFullDiskAccess()
        if quiet { quietRunning = true } else { phase = .scanning }
        _cancel = false
        scanStarted = Date()
        scannedFiles = 0
        scannedBytes = 0
        let progress = ScanProgress()
        let custom = customRoot
        let roots = custom.map { [$0] } ?? [URL(fileURLWithPath: home), URL(fileURLWithPath: "/Applications")]
        let skip = skipPaths
        progressTimer?.invalidate()
        if !quiet {
        progressTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            let s = progress.snapshot
            MainActor.assumeIsolated {
                guard let self else { return }
                self.scannedFiles = s.files
                self.scannedBytes = s.bytes
                self.currentPath = s.current
                self.kindBytes = s.kinds
            }
        }
        }
        Task.detached(priority: quiet ? .utility : .userInitiated) { [weak self] in
            let tree = Scanner.scan(roots: roots, skip: skip, progress: progress) { [weak self] in
                self?.isCancelledUnsafe ?? true
            }
            let findings = FindingsEngine.run(root: tree, home: NSHomeDirectory())
            let apps = AppFootprints.build(root: tree, home: NSHomeDirectory())
            let s = progress.snapshot
            // Verlauf nur für den ganzen Mac, nicht für einzelne Ordner
            let snap = SnapshotStore.make(root: tree, volume: VolumeInfo.current())
            let prev = custom == nil ? SnapshotStore.previous(before: snap.date) : nil
            if custom == nil { SnapshotStore.save(snap) }
            let growth = prev.map { SnapshotStore.growth(from: $0, to: snap) } ?? []
            let history = SnapshotStore.freeHistory()
            await MainActor.run {
                guard let self else { return }
                self.progressTimer?.invalidate()
                self.root = tree
                self.findings = findings
                self.apps = apps
                self.looseDownloads = Organizer.plan(folder: URL(fileURLWithPath: self.home + "/Downloads")).count
                self.growth = growth
                self.growthSince = prev?.date
                self.freeHistory = history
                self.kindBytes = s.kinds
                self.scannedFiles = s.files
                self.scannedBytes = s.bytes
                self.scanErrors = s.errors
                self.scanDuration = Date().timeIntervalSince(self.scanStarted)
                self.lastScan = Date()
                self.volume = VolumeInfo.current()
                self.phase = .done
                self.quietRunning = false
                self.treeVersion += 1
                self.skippedNote = self.hasFullDiskAccess ? nil
                    : "App-Daten anderer Programme wurden übersprungen. Mit Festplattenvollzugriff sieht Platz alles."
                self.refreshTrash()
            }
        }
    }

    @ObservationIgnored nonisolated(unsafe) private var _cancel = false
    nonisolated var isCancelledUnsafe: Bool { _cancel }

    func cancelScan() { _cancel = true }

    var homeNode: Node? { customRoot != nil ? root?.children.first : root?.children.first { $0.name == home } }

    func scanFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Scannen"
        panel.message = "Wähle einen Ordner oder ein Laufwerk (z. B. eine externe SSD)."
        panel.directoryURL = URL(fileURLWithPath: "/Volumes")
        if panel.runModal() == .OK, let url = panel.url {
            customRoot = url
            section = .overview
            startScan()
        }
    }

    func scanWholeMac() {
        customRoot = nil
        startScan()
    }

    func node(at path: String) -> Node? {
        guard let root else { return nil }
        var best: Node? = nil
        for top in root.children where path == top.name || path.hasPrefix(top.name + "/") {
            best = top
            let rest = path == top.name ? [] : path.dropFirst(top.name.count + 1).split(separator: "/").map(String.init)
            for part in rest {
                guard let next = best?.children.first(where: { $0.name == part }) else { return best }
                best = next
            }
        }
        return best
    }

    /// Bytes on the disk that the scan did not see (system, protected app data, snapshots).
    var unscannedBytes: Int64 { max(0, displayVolume.used - scannedBytes) }

    var reclaimable: Int64 { findings.reduce(0) { $0 + $1.size } }
    var reclaimableSafe: Int64 { findings.filter { $0.safety == .safe }.reduce(0) { $0 + $1.size } }

    // MARK: - Actions

    struct ActionResult { var done: Int; var bytes: Int64; var failed: [String] }

    /// Ordner, die nie weggeworfen werden dürfen (Benutzerordner, seine Standardordner, die Library und ihre Hauptordner)
    func isProtected(_ n: Node) -> Bool {
        let p = n.path
        if n.parent == nil || n.parent?.parent == nil { return true } // virtuelle Wurzel und die gescannten Startordner
        if p == home || p == "/Applications" || p == "/" { return true }
        let standard = ["Desktop", "Documents", "Downloads", "Library", "Movies", "Music", "Pictures", "Public", "Applications", "Sites", ".Trash"]
        if standard.contains(where: { p == home + "/" + $0 }) { return true }
        // Direkte Unterordner der Library (Caches, Application Support, Preferences, Keychains …), Inhalte dürfen weg
        if (p as NSString).deletingLastPathComponent == home + "/Library" { return true }
        // Diese App selbst
        if Bundle.main.bundlePath.hasPrefix(p + "/") || Bundle.main.bundlePath == p { return true }
        return false
    }

    /// Moves items to the Trash (undoable).
    @discardableResult
    func trash(_ nodes: [Node]) -> ActionResult {
        let batch = UUID()
        var res = ActionResult(done: 0, bytes: 0, failed: [])
        let blocked = nodes.filter(isProtected)
        if !blocked.isEmpty {
            showToast("„\(blocked[0].displayName)“ ist ein Systemordner und bleibt, wo er ist")
            if blocked.count == nodes.count { return res }
        }
        for n in uniqueTopmost(nodes.filter { !isProtected($0) }) {
            let url = n.url
            do {
                var out: NSURL?
                try FileManager.default.trashItem(at: url, resultingItemURL: &out)
                history.insert(HistoryEntry(action: .trashed, originalPath: url.path, newPath: (out as URL?)?.path, size: n.size, batch: batch), at: 0)
                res.done += 1
                res.bytes += n.size
                n.detach()
            } catch {
                res.failed.append(url.lastPathComponent)
            }
        }
        afterChange()
        if res.done > 0 {
            showToast("\(Fmt.bytes(res.bytes)) in den Papierkorb gelegt" + (res.failed.isEmpty ? "" : " · \(res.failed.count) ging nicht"))
        } else if !res.failed.isEmpty {
            showToast("Konnte nicht verschoben werden: \(res.failed.prefix(3).joined(separator: ", "))")
        }
        return res
    }

    /// Deletes items for good. Only offered for things that rebuild themselves. Runs in the background (big folders take seconds).
    func deletePermanently(_ nodes: [Node]) {
        let list = uniqueTopmost(nodes.filter { !isProtected($0) })
        guard !list.isEmpty else { return }
        let urls = list.map(\.url)
        let batch = UUID()
        toast = "Lösche \(list.count == 1 ? "„\(list[0].displayName)“" : "\(list.count) Einträge") …"
        Task.detached(priority: .userInitiated) {
            var removed: [Int] = []
            for (i, u) in urls.enumerated() {
                if (try? FileManager.default.removeItem(at: u)) != nil { removed.append(i) }
            }
            let ok = removed
            await MainActor.run {
                var bytes: Int64 = 0
                for i in ok {
                    let n = list[i]
                    self.history.insert(HistoryEntry(action: .deleted, originalPath: urls[i].path, newPath: nil, size: n.size, batch: batch), at: 0)
                    bytes += n.size
                    n.detach()
                }
                self.afterChange()
                let failed = urls.count - ok.count
                self.showToast(ok.isEmpty ? "Löschen ging nicht" : "\(Fmt.bytes(bytes)) freigemacht" + (failed > 0 ? " · \(failed) ging nicht" : ""))
            }
        }
    }

    func move(_ nodes: [Node], to folder: URL) -> ActionResult {
        let batch = UUID()
        var res = ActionResult(done: 0, bytes: 0, failed: [])
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for n in uniqueTopmost(nodes.filter { !isProtected($0) }) {
            let src = n.url
            let dst = Organizer.freeName(in: folder, for: src.lastPathComponent)
            do {
                try FileManager.default.moveItem(at: src, to: dst)
                history.insert(HistoryEntry(action: .moved, originalPath: src.path, newPath: dst.path, size: n.size, batch: batch), at: 0)
                res.done += 1
                res.bytes += n.size
            } catch {
                res.failed.append(src.lastPathComponent)
            }
        }
        saveHistory()
        showToast("\(res.done) verschoben nach „\(folder.lastPathComponent)“")
        return res
    }

    func recordMoves(_ moves: [(from: URL, to: URL, size: Int64)]) {
        let batch = UUID()
        for m in moves {
            history.insert(HistoryEntry(action: .moved, originalPath: m.from.path, newPath: m.to.path, size: m.size, batch: batch), at: 0)
        }
        saveHistory()
    }

    func undo(_ entry: HistoryEntry) {
        guard entry.canUndo, let newPath = entry.newPath else { return }
        do {
            let dst = URL(fileURLWithPath: entry.originalPath)
            try FileManager.default.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: URL(fileURLWithPath: newPath), to: dst)
            if let i = history.firstIndex(where: { $0.id == entry.id }) { history[i].undone = true }
            saveHistory()
            refreshTrash()
            showToast("„\(dst.lastPathComponent)“ ist zurück")
        } catch {
            showToast("Rückgängig ging nicht: \(error.localizedDescription)")
        }
    }

    func undoBatch(_ batch: UUID) {
        for e in history where e.batch == batch && e.canUndo { undo(e) }
    }

    func reveal(_ nodes: [Node]) {
        NSWorkspace.shared.activateFileViewerSelecting(nodes.map(\.url))
    }

    func open(_ node: Node) {
        NSWorkspace.shared.open(node.url)
    }

    func emptyTrash() {
        let script = NSAppleScript(source: "tell application \"Finder\" to empty trash")
        var err: NSDictionary?
        script?.executeAndReturnError(&err)
        if err == nil {
            showToast("Papierkorb geleert")
        } else {
            NSWorkspace.shared.open(URL(fileURLWithPath: home + "/.Trash"))
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            self?.refreshTrash()
            self?.volume = VolumeInfo.current()
        }
    }

    func refreshTrash() {
        let path = home + "/.Trash"
        Task.detached(priority: .utility) {
            let size = Self.folderSize(path)
            await MainActor.run { self.trashSize = size }
        }
    }

    nonisolated static func folderSize(_ path: String) -> Int64 {
        let p = ScanProgress()
        let t = Scanner.scan(roots: [URL(fileURLWithPath: path)], progress: p) { false }
        return t.size
    }

    private func afterChange() {
        if let root {
            findings = FindingsEngine.run(root: root, home: home)
            apps = AppFootprints.build(root: root, home: home)
        }
        treeVersion += 1
        saveHistory()
        refreshTrash()
        volume = VolumeInfo.current()
    }

    private func uniqueTopmost(_ nodes: [Node]) -> [Node] {
        let set = Set(nodes)
        return nodes.filter { n in !set.contains { $0 !== n && $0.isAncestor(of: n) } }
            .reduce(into: [Node]()) { acc, n in if !acc.contains(n) { acc.append(n) } }
    }

    func showToast(_ text: String) {
        toast = text
        let t = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            if self?.toast == t { self?.toast = nil }
        }
    }

    // MARK: - Persistence

    private var supportDir: URL {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Platz")
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    private func loadHistory() {
        if let d = try? Data(contentsOf: supportDir.appendingPathComponent("history.json")),
           let h = try? JSONDecoder().decode([HistoryEntry].self, from: d) {
            history = h
        }
    }

    func saveHistory() {
        if let d = try? JSONEncoder().encode(Array(history.prefix(5000))) {
            try? d.write(to: supportDir.appendingPathComponent("history.json"))
        }
    }

    // MARK: - Permissions

    static func checkFullDiskAccess() -> Bool {
        let probe = NSHomeDirectory() + "/Library/Safari"
        guard let d = opendir(probe) else { return false }
        closedir(d)
        return true
    }

    func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }
}
