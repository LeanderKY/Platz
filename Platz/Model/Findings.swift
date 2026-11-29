import Foundation
import CoreServices

enum Safety: Int, Comparable {
    case safe, check, personal
    static func < (a: Safety, b: Safety) -> Bool { a.rawValue < b.rawValue }

    var label: String {
        switch self {
        case .safe: "Ohne Risiko"
        case .check: "Kurz prüfen"
        case .personal: "Deine Dateien"
        }
    }
    var symbol: String {
        switch self {
        case .safe: "checkmark.shield"
        case .check: "eye"
        case .personal: "person.crop.circle"
        }
    }
}

/// A group of things that can probably go, with a reason.
struct Finding: Identifiable {
    let id: String
    let title: String
    let detail: String
    let safety: Safety
    let symbol: String
    var items: [Node]
    /// Extra text per item, e.g. "seit 8 Monaten nicht geöffnet".
    var notes: [ObjectIdentifier: String] = [:]
    /// Items preselected when the user opens the finding.
    var preselect: Set<ObjectIdentifier> = []

    var size: Int64 { items.reduce(0) { $0 + $1.size } }

    func note(for n: Node) -> String? { notes[ObjectIdentifier(n)] }
}

enum FindingsEngine {
    static func run(root: Node, home h: String) -> [Finding] {
        var used = Set<ObjectIdentifier>()
        var out: [Finding] = []

        func node(_ path: String) -> Node? {
            for top in root.children where path == top.name || path.hasPrefix(top.name + "/") {
                var cur: Node? = top
                let rest = path == top.name ? [] : path.dropFirst(top.name.count + 1).split(separator: "/").map(String.init)
                for part in rest {
                    cur = cur?.children.first { $0.name == part }
                    if cur == nil { return nil }
                }
                return cur
            }
            return nil
        }

        func take(_ nodes: [Node], min: Int64 = 1) -> [Node] {
            var res: [Node] = []
            // Shallow first, so a folder wins over the files inside it.
            for n in nodes.sorted(by: { $0.depth < $1.depth }) where n.size >= min && !used.contains(ObjectIdentifier(n)) {
                var p = n.parent
                var inside = false
                while let cur = p {
                    if used.contains(ObjectIdentifier(cur)) { inside = true; break }
                    p = cur.parent
                }
                if inside { continue }
                res.append(n)
                used.insert(ObjectIdentifier(n))
            }
            return res.sorted { $0.size > $1.size }
        }

        func add(_ id: String, _ title: String, _ detail: String, _ safety: Safety, _ symbol: String, _ items: [Node],
                 notes: [ObjectIdentifier: String] = [:], preselectAll: Bool? = nil) {
            guard !items.isEmpty else { return }
            var f = Finding(id: id, title: title, detail: detail, safety: safety, symbol: symbol, items: items, notes: notes)
            if preselectAll ?? (safety == .safe) { f.preselect = Set(items.map(ObjectIdentifier.init)) }
            out.append(f)
        }

        let MB: Int64 = 1_000_000

        // 1. Xcode build data
        if let dd = node(h + "/Library/Developer/Xcode/DerivedData") {
            add("derived", "Xcode-Build-Daten", "Zwischenstände von Xcode-Builds. Xcode erstellt sie beim nächsten Build neu, der erste Build dauert dann etwas länger.",
                .safe, "hammer", take(dd.children.isEmpty ? [dd] : dd.children, min: MB))
        }
        var devSupport: [Node] = []
        for name in ["iOS DeviceSupport", "watchOS DeviceSupport", "tvOS DeviceSupport", "visionOS DeviceSupport"] {
            if let n = node(h + "/Library/Developer/Xcode/" + name) { devSupport += n.children }
        }
        let ds = take(devSupport, min: 10 * MB)
        if !ds.isEmpty {
            var f = Finding(id: "devsupport", title: "Geräte-Symbole von Xcode",
                            detail: "Xcode lädt diese Dateien beim nächsten Verbinden eines iPhones automatisch wieder herunter (dauert ein paar Minuten).",
                            safety: .safe, symbol: "iphone", items: ds)
            let newest = ds.max { $0.modified < $1.modified }
            for n in ds where n !== newest { f.preselect.insert(ObjectIdentifier(n)) }
            if let newest { f.notes[ObjectIdentifier(newest)] = "Aktuelles iPhone-System, wird beim nächsten Verbinden neu geladen" }
            out.append(f)
        }
        if let n = node(h + "/Library/Developer/CoreSimulator/Caches") {
            add("simcache", "Simulator-Caches", "Zwischenspeicher der iOS-Simulatoren. Werden bei Bedarf neu erstellt.", .safe, "ipad.and.iphone", take([n], min: 10 * MB))
        }
        if let n = node(h + "/Library/Developer/Xcode/Archives") {
            add("archives", "Xcode-Archive", "Alte App-Archive (für den App Store oder Ad-hoc). Nur behalten, wenn du alte Versionen noch brauchst.",
                .check, "archivebox", take(n.children, min: 5 * MB), preselectAll: false)
        }

        // 2. Caches of apps and dev tools
        var caches: [Node] = []
        if let c = node(h + "/Library/Caches") { caches += c.children.filter { $0.isDirectory } }
        for p in ["/.npm/_cacache", "/.npm/_npx", "/.cache/uv", "/.cache/pip", "/.cache/yarn", "/.gradle/caches", "/.cargo/registry", "/.pnpm-store",
                  "/Library/pnpm/store", "/.cache/node-gyp", "/.cache/puppeteer", "/.cache/ms-playwright", "/.bun/install/cache",
                  "/.cocoapods/repos", "/Library/Caches/Homebrew"] {
            if let n = node(h + p) { caches.append(n) }
        }
        caches = caches.filter { FileManager.default.isDeletableFile(atPath: $0.path) }
        add("caches", "Caches von Apps und Tools", "Zwischenspeicher, den Programme selbst neu anlegen (Browser, npm, pip, Homebrew …). Apps sind danach beim ersten Start minimal langsamer.",
            .safe, "clock.arrow.circlepath", take(caches, min: 20 * MB))

        // 3. Rebuildable project folders
        var nodeModules: [Node] = []
        var venvs: [Node] = []
        var builds: [Node] = []
        let library = node(h + "/Library")
        func walk(_ n: Node) {
            for c in n.children where c.isDirectory {
                if c === library || c.name.hasPrefix(".") && !["node_modules", ".venv", ".build", ".next", ".expo"].contains(c.name) { continue }
                switch c.name {
                case "node_modules": nodeModules.append(c); continue
                case ".venv", "venv", ".conda-env": venvs.append(c); continue
                case "build", ".build", "DerivedData", "dist", "target", ".next", ".expo", "Pods":
                    if c.size >= 50 * MB && looksLikeProjectOutput(c) { builds.append(c); continue }
                default: break
                }
                if !c.isPackage { walk(c) }
            }
        }
        // Bei einem eigenen Ordner (z. B. externe SSD) dort suchen
        if let home = node(h) ?? root.children.first { walk(home) }
        let nm = take(nodeModules, min: 20 * MB)
        var nmNotes: [ObjectIdentifier: String] = [:]
        for n in nm { nmNotes[ObjectIdentifier(n)] = "Projekt " + (n.parent?.name ?? "") + " · zuletzt " + Fmt.age(n.parent?.modified ?? n.modified) }
        add("node_modules", "node_modules in Projekten", "Abhängigkeiten von JavaScript-Projekten. Ein „npm install“ im Projekt holt sie jederzeit zurück.",
            .check, "shippingbox", nm, notes: nmNotes, preselectAll: false)
        let vv = take(venvs, min: 50 * MB)
        var vNotes: [ObjectIdentifier: String] = [:]
        for n in vv { vNotes[ObjectIdentifier(n)] = "Projekt " + (n.parent?.name ?? "") + " · zuletzt " + Fmt.age(n.modified) }
        add("venv", "Python-Umgebungen", "Installierte Python-Pakete eines Projekts. Lassen sich mit pip oder uv neu installieren, große KI-Pakete brauchen aber Zeit zum Herunterladen.",
            .check, "terminal", vv, notes: vNotes, preselectAll: false)
        let bb = take(builds, min: 50 * MB)
        var bNotes: [ObjectIdentifier: String] = [:]
        for n in bb { bNotes[ObjectIdentifier(n)] = "Projekt " + (n.parent?.name ?? "") }
        add("builds", "Build-Ordner in Projekten", "Fertig gebaute Apps und Zwischenstände. Entstehen beim nächsten Build neu.",
            .check, "wrench.and.screwdriver", bb, notes: bNotes, preselectAll: false)

        // 4. Installers and archives lying around
        var installers: [Node] = []
        for folder in ["/Downloads", "/Desktop", "/Documents"] {
            node(h + folder)?.forEachFile { f in
                if ["dmg", "pkg", "iso", "xip", "zip", "rar", "7z", "msi", "exe", "ipa", "apk"].contains(f.ext), f.size >= 20 * MB {
                    installers.append(f)
                }
            }
        }
        let inst = take(installers)
        var iNotes: [ObjectIdentifier: String] = [:]
        for n in inst { iNotes[ObjectIdentifier(n)] = Fmt.homeRelative(n.parent?.path ?? "") + " · " + Fmt.age(n.modified) }
        add("installers", "Installer und Archive", "Installationsdateien und ZIPs. Nach dem Installieren oder Entpacken meist überflüssig.",
            .check, "shippingbox.and.arrow.backward", inst, notes: iNotes,
            preselectAll: false)

        // 5. Duplicate app versions (e.g. Adobe 2025 next to 2026)
        if let apps = node("/Applications") {
            var families: [String: [Node]] = [:]
            for a in apps.children where a.isDirectory {
                let base = a.name.replacingOccurrences(of: ".app", with: "")
                    .replacingOccurrences(of: #"\s*(20\d\d|\d+(\.\d+)*)$"#, with: "", options: .regularExpression)
                if base != a.name.replacingOccurrences(of: ".app", with: "") { families[base, default: []].append(a) }
            }
            var old: [Node] = []
            var oNotes: [ObjectIdentifier: String] = [:]
            for (base, list) in families where list.count > 1 {
                let sorted = list.sorted { $0.name.localizedStandardCompare($1.name) == .orderedDescending }
                for o in sorted.dropFirst() {
                    old.append(o)
                    oNotes[ObjectIdentifier(o)] = "Neuer: \(sorted[0].name) · \(base)"
                }
            }
            add("oldversions", "Ältere Programmversionen", "Mehrere Versionen desselben Programms. Meist reicht die neuste. Adobe-Programme am besten über die Creative-Cloud-App deinstallieren.",
                .check, "square.stack.3d.up", take(old), notes: oNotes, preselectAll: false)
        }

        // 6. Apps not opened for a long time
        var unused: [Node] = []
        var uNotes: [ObjectIdentifier: String] = [:]
        let cutoff = Date().addingTimeInterval(-120 * 86400)
        var appNodes: [Node] = []
        if let apps = node("/Applications") {
            for a in apps.children where a.isDirectory {
                if a.ext == "app" { appNodes.append(a) } else { appNodes += a.children.filter { $0.ext == "app" } }
            }
        }
        for a in appNodes where a.size >= 200 * MB && !used.contains(ObjectIdentifier(a)) {
            if a.path.hasPrefix("/Applications/Xcode") || a.name == "Safari.app" { continue }
            let last = lastUsed(a.url)
            if let last, last < cutoff {
                unused.append(a)
                uNotes[ObjectIdentifier(a)] = "Zuletzt benutzt " + Fmt.age(last)
            }
        }
        add("unused", "Lange nicht benutzte Programme", "Programme, die du seit über vier Monaten nicht geöffnet hast. Sie lassen sich jederzeit neu laden.",
            .check, "moon.zzz", take(unused), notes: uNotes, preselectAll: false)

        // 7. AI models
        var models: [Node] = []
        for p in ["/.lmstudio/models", "/.cache/lm-studio/models", "/.ollama/models/blobs", "/.cache/huggingface/hub", "/.cache/torch"] {
            if let n = node(h + p) {
                // LM Studio groups by publisher, one level deeper.
                if p.contains("lmstudio") || p.contains("lm-studio") { for pub in n.children { models += pub.children } } else { models += n.children }
            }
        }
        root.forEachFile { f in
            if ["safetensors", "gguf", "ckpt", "pth", "pt", "onnx"].contains(f.ext), f.size >= 500 * MB { models.append(f) }
        }
        let mm = take(models, min: 200 * MB)
        var mNotes: [ObjectIdentifier: String] = [:]
        for n in mm { mNotes[ObjectIdentifier(n)] = Fmt.homeRelative(n.parent?.path ?? "") + " · " + Fmt.age(n.modified) }
        add("models", "KI-Modelle", "Heruntergeladene Modelle (LM Studio, Ollama, Hugging Face, eigene Checkpoints). Gross, aber oft nur einmal ausprobiert.",
            .personal, "cpu", mm, notes: mNotes, preselectAll: false)

        // 8. iPhone backups
        if let n = node(h + "/Library/Application Support/MobileSync/Backup") {
            add("backups", "iPhone-Backups", "Lokale Sicherungen von iPhone oder iPad. Nur löschen, wenn du ein neueres Backup (z. B. in iCloud) hast.",
                .check, "iphone.gen3", take(n.children, min: 100 * MB), preselectAll: false)
        }

        // 9. Big videos
        var videos: [Node] = []
        if let home = node(h) ?? root.children.first {
            home.forEachFile { f in
                if ["mov", "mp4", "m4v", "mkv", "avi", "webm"].contains(f.ext), f.size >= 300 * MB, !f.path.contains("/Library/") { videos.append(f) }
            }
        }
        let vids = take(videos)
        var vidNotes: [ObjectIdentifier: String] = [:]
        for n in vids { vidNotes[ObjectIdentifier(n)] = Fmt.homeRelative(n.parent?.path ?? "") + " · " + Fmt.age(n.modified) }
        add("videos", "Grosse Videos", "Videos über 300 MB ausserhalb der Fotos-Mediathek. Bildschirmaufnahmen und Exporte sind oft doppelt vorhanden.",
            .personal, "film", vids, notes: vidNotes, preselectAll: false)

        // 10. Old big downloads
        var oldDl: [Node] = []
        let dlCut = Date().addingTimeInterval(-60 * 86400)
        node(h + "/Downloads")?.children.forEach { c in
            if c.size >= 100 * MB && c.modified < dlCut { oldDl.append(c) }
        }
        let od = take(oldDl)
        var odNotes: [ObjectIdentifier: String] = [:]
        for n in od { odNotes[ObjectIdentifier(n)] = Fmt.age(n.modified) }
        add("olddownloads", "Alte grosse Downloads", "Über 100 MB und seit mehr als zwei Monaten unverändert im Downloads-Ordner.",
            .personal, "arrow.down.circle", od, notes: odNotes, preselectAll: false)

        // 10b. Alte Bildschirmfotos und -aufnahmen (Schreibtisch, Downloads, Dokumente)
        var shots: [Node] = []
        let shotCut = Date().addingTimeInterval(-30 * 86400)
        for folder in ["/Desktop", "/Downloads", "/Documents"] {
            node(h + folder)?.forEachFile { f in
                if Organizer.screenshotPrefixes.contains(where: { f.name.hasPrefix($0) }), f.modified < shotCut { shots.append(f) }
            }
        }
        let ss = take(shots)
        var sNotes: [ObjectIdentifier: String] = [:]
        for n in ss { sNotes[ObjectIdentifier(n)] = Fmt.homeRelative(n.parent?.path ?? "") + " · " + Fmt.age(n.modified) }
        add("screenshots", "Alte Bildschirmfotos", "Bildschirmfotos und -aufnahmen, älter als einen Monat. Meist nur kurz gebraucht – oder unter Ordnen nach Monat einsortieren.",
            .personal, "camera.viewfinder", ss, notes: sNotes, preselectAll: false)

        // 11. Leftover hidden folders in the home folder
        var hidden: [Node] = []
        let known: Set<String> = [".Trash", ".cache", ".npm", ".lmstudio", ".ollama", ".gradle", ".cargo", ".rustup", ".conda", ".pyenv",
                                  ".nvm", ".android", ".vscode", ".cursor", ".claude", ".config", ".local", ".swiftpm", ".bun",
                                  ".docker", ".m2", ".codex", ".ssh", ".gnupg", ".zsh_sessions", ".cocoapods", ".pnpm-store", ".dotnet"]
        node(h)?.children.forEach { c in
            if c.isDirectory, c.name.hasPrefix("."), !known.contains(c.name), c.size >= 300 * MB { hidden.append(c) }
        }
        let hh = take(hidden)
        var hNotes: [ObjectIdentifier: String] = [:]
        for n in hh { hNotes[ObjectIdentifier(n)] = "Versteckt im Benutzerordner · " + Fmt.age(n.modified) }
        add("hidden", "Versteckte Ordner", "Unsichtbare Ordner im Benutzerordner, die keinem bekannten Werkzeug gehören, oft Reste von Tests oder Installationen. Vor dem Löschen kurz ansehen.",
            .check, "eye.slash", hh, notes: hNotes, preselectAll: false)

        return out.sorted { a, b in
            if a.safety != b.safety { return a.safety < b.safety }
            return a.size > b.size
        }
    }

    /// `build` alone is a common name; only count it when it sits inside something that looks like a code project.
    private static func looksLikeProjectOutput(_ n: Node) -> Bool {
        if ["DerivedData", ".build", ".next", "target", "Pods", ".expo"].contains(n.name) { return true }
        guard let p = n.parent else { return false }
        let path = p.path
        return path.contains("/Projects/") || path.contains("/Developer/") || path.contains("/Projekte/") || path.contains("/Desktop/")
            || p.children.contains { $0.ext == "xcodeproj" || $0.name == "node_modules" || $0.name == "src" || $0.name == "Sources" }
    }

    /// Wann ein Programm zuletzt benutzt wurde: Spotlight kennt das oft nicht, deshalb zusätzlich die Zugriffszeit der Programmdatei.
    /// Beides kann eher zu neu sein (Virenscanner lesen Programme auch), nie zu alt – Aussagen über "lange nicht benutzt" bleiben vorsichtig.
    static func lastUsed(_ url: URL) -> Date? {
        var dates: [Date] = []
        if let item = MDItemCreateWithURL(nil, url as CFURL), let d = MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date { dates.append(d) }
        if let info = NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist")),
           let exe = info["CFBundleExecutable"] as? String {
            var st = stat()
            if stat(url.appendingPathComponent("Contents/MacOS/" + exe).path, &st) == 0 {
                dates.append(Date(timeIntervalSince1970: TimeInterval(st.st_atimespec.tv_sec)))
            }
        }
        return dates.max()
    }
}
