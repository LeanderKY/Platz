import Foundation

/// "Was ist das?" – kurze Erklärungen für Ordner, die man nicht selbst angelegt hat.
enum Knowledge {
    struct Entry {
        let text: String
        /// Darf weg, ohne dass etwas kaputtgeht?
        let verdict: String
    }

    /// Muster auf den Pfad (relativ zum Benutzerordner mit "~"), erstes Treffer gewinnt.
    private static let rules: [(String, Entry)] = [
        ("~/Library/Application Support/Claude/vm_bundles", .init(text: "Die Linux-Umgebung, in der Claude Code und Cowork Befehle ausführen. Wird mit der Zeit grösser.", verdict: "Claude lädt sie bei Bedarf neu herunter (mehrere GB). Nur löschen, wenn Claude gerade nicht läuft.")),
        ("~/Library/Application Support/Claude/claude-code", .init(text: "Programmdateien von Claude Code im Desktop-Programm.", verdict: "Wird beim nächsten Start neu geladen.")),
        ("~/Library/Application Support/Claude", .init(text: "Daten der Claude-App: Einstellungen, Zwischenspeicher, VM für Code-Ausführung.", verdict: "Nur die Unterordner Cache und vm_bundles sind ersetzbar.")),
        ("~/Library/Application Support/Cursor", .init(text: "Einstellungen, Erweiterungen und Verlauf des Editors Cursor.", verdict: "Behalten, solange du Cursor nutzt.")),
        ("~/Library/Application Support/Google", .init(text: "Chrome-Profile mit Verlauf, Erweiterungen und Offline-Daten.", verdict: "Behalten – sonst sind Anmeldungen und Lesezeichen weg.")),
        ("~/Library/Application Support/ModrinthApp", .init(text: "Minecraft-Profile, Welten und Mods aus der Modrinth-App.", verdict: "Enthält deine Welten – nur alte Profile in Modrinth selbst löschen.")),
        ("~/Library/Application Support/discord", .init(text: "Discord-Cache und Updates.", verdict: "Discord legt ihn neu an; Anmeldung bleibt meist erhalten.")),
        ("~/Library/Application Support/Steam", .init(text: "Steam-Client und eventuell installierte Spiele.", verdict: "Spiele in Steam deinstallieren, nicht hier löschen.")),
        ("~/Library/Application Support/MobileSync/Backup", .init(text: "Lokale Sicherungen von iPhone oder iPad.", verdict: "Nur löschen, wenn es ein neueres Backup gibt.")),
        ("~/Library/Application Support/OneDrive", .init(text: "Hilfsdaten des OneDrive-Programms.", verdict: "OneDrive legt sie neu an.")),
        ("~/Library/Application Support/Code", .init(text: "VS Code: Einstellungen, Erweiterungen, Verlauf.", verdict: "Behalten, solange du VS Code nutzt.")),
        ("~/Library/Developer/Xcode/DerivedData", .init(text: "Zwischenstände von Xcode-Builds.", verdict: "Ohne Risiko löschbar; der nächste Build dauert länger.")),
        ("~/Library/Developer/Xcode/iOS DeviceSupport", .init(text: "Symbole für jedes iOS, das je an diesem Mac hing.", verdict: "Löschbar; Xcode lädt sie beim nächsten Verbinden neu.")),
        ("~/Library/Developer/CoreSimulator", .init(text: "iOS-Simulatoren mit ihren Apps und Daten.", verdict: "Alte Simulatoren in Xcode unter Window → Devices löschen.")),
        ("~/Library/Developer", .init(text: "Alles von Xcode: Simulatoren, Build-Daten, Geräte-Symbole.", verdict: "Teilweise ersetzbar – siehe Aufräumen.")),
        ("~/Library/Caches", .init(text: "Zwischenspeicher aller Programme.", verdict: "Ohne Risiko löschbar, Programme legen ihn neu an.")),
        ("~/Library/Containers", .init(text: "Daten von Apps aus dem App Store und Systemapps, jede in ihrem eigenen Behälter.", verdict: "Nicht von Hand löschen – App deinstallieren.")),
        ("~/Library/Group Containers", .init(text: "Daten, die mehrere Apps eines Herstellers teilen (z. B. Office, WhatsApp).", verdict: "Nicht von Hand löschen.")),
        ("~/Library/Mobile Documents", .init(text: "iCloud Drive. Dateien, die nur in der Cloud liegen, belegen hier fast keinen Platz.", verdict: "Löschen hier löscht auch in iCloud!")),
        ("~/Library/CloudStorage", .init(text: "Google Drive, OneDrive und Co. als Ordner.", verdict: "Löschen hier löscht auch in der Cloud.")),
        ("~/Library/Mail", .init(text: "E-Mails und Anhänge der Mail-App.", verdict: "In Mail aufräumen, nicht hier.")),
        ("~/Library", .init(text: "Einstellungen und Daten aller Programme. Normalerweise unsichtbar.", verdict: "Nur gezielt aufräumen.")),
        ("~/.lmstudio", .init(text: "LM Studio: heruntergeladene Sprachmodelle und Erweiterungen.", verdict: "Modelle in LM Studio unter „My Models“ löschen.")),
        ("~/.ollama", .init(text: "Ollama: lokale Sprachmodelle.", verdict: "Mit „ollama rm Modellname“ entfernen.")),
        ("~/.cache/huggingface", .init(text: "Hugging Face: Modelle und Datensätze aus Python-Projekten.", verdict: "Löschbar, werden beim nächsten Gebrauch neu geladen (gross!).")),
        ("~/.cache/uv", .init(text: "Paket-Cache von uv (Python).", verdict: "Ohne Risiko löschbar.")),
        ("~/.cache", .init(text: "Zwischenspeicher von Kommandozeilen-Werkzeugen.", verdict: "Meist löschbar – Modelle darin werden neu geladen.")),
        ("~/.npm", .init(text: "Paket-Cache von npm.", verdict: "Ohne Risiko löschbar.")),
        ("~/.gradle", .init(text: "Gradle-Cache für Android- und Java-Projekte.", verdict: "Löschbar, der nächste Android-Build lädt alles neu.")),
        ("~/.codex", .init(text: "Einstellungen und Verläufe von OpenAI Codex.", verdict: "Behalten, wenn du Codex nutzt.")),
        ("~/.codex-", .init(text: "Arbeitsordner eines Codex-Tests (Name beginnt mit .codex-).", verdict: "Meist ein Überbleibsel – ansehen und löschen.")),
        ("~/.claude", .init(text: "Einstellungen, Erinnerungen und Verläufe von Claude Code.", verdict: "Behalten.")),
        ("~/.zcode", .init(text: "Daten des Editors ZCode.", verdict: "Behalten, solange du ZCode nutzt.")),
        ("~/.gemini", .init(text: "Daten des Gemini-Kommandozeilenwerkzeugs.", verdict: "Behalten, solange du es nutzt.")),
        ("~/.pub-cache", .init(text: "Paket-Cache von Dart/Flutter.", verdict: "Löschbar, Flutter lädt neu.")),
        ("~/.antigravity", .init(text: "Daten des Editors Antigravity.", verdict: "Behalten, solange du Antigravity nutzt.")),
        ("~/.cursor", .init(text: "Erweiterungen des Editors Cursor.", verdict: "Behalten, solange du Cursor nutzt.")),
        ("~/.local", .init(text: "Programme und Daten, die Kommandozeilen-Werkzeuge für dich installiert haben.", verdict: "Behalten.")),
        ("~/.Trash", .init(text: "Dein Papierkorb.", verdict: "Leeren gibt den Platz frei.")),
        ("~/Documents/Codex", .init(text: "Arbeitsordner von Codex-Aufgaben, nach Datum.", verdict: "Alte Aufgaben ansehen und löschen, wenn nichts Wichtiges drin ist.")),
        ("~/Developer", .init(text: "Deine Code-Projekte.", verdict: "Behalten – .venv und Build-Ordner darin sind ersetzbar.")),
        ("~/Projects", .init(text: "Deine Projekte.", verdict: "Behalten – node_modules und Build-Ordner darin sind ersetzbar.")),
        ("~/Movies/CapCut", .init(text: "CapCut-Projekte und Exporte.", verdict: "Fertige Videos behalten, alte Projekte in CapCut löschen.")),
        ("/Applications/Unity", .init(text: "Unity-Editor (über Unity Hub installiert).", verdict: "Über Unity Hub deinstallieren.")),
        ("/Applications/Adobe", .init(text: "Adobe-Programm aus der Creative Cloud.", verdict: "Über die Creative-Cloud-App deinstallieren.")),
        ("/Applications/Xcode.app", .init(text: "Apples Entwicklungsumgebung.", verdict: "Behalten, du baust damit deine Apps.")),
        ("node_modules", .init(text: "Abhängigkeiten eines JavaScript-Projekts.", verdict: "Löschbar, „npm install“ holt sie zurück.")),
        (".venv", .init(text: "Python-Umgebung eines Projekts mit allen installierten Paketen.", verdict: "Löschbar, lässt sich neu installieren.")),
        ("DerivedData", .init(text: "Xcode-Build-Zwischenstände.", verdict: "Löschbar.")),
        (".git", .init(text: "Versionsverlauf eines Git-Projekts.", verdict: "Nicht löschen – sonst ist der Verlauf weg.")),
        ("claudevm.bundle", .init(text: "Die virtuelle Maschine von Claude für Code-Ausführung.", verdict: "Claude lädt sie bei Bedarf neu.")),
    ]

    static func explain(_ path: String) -> Entry? {
        let rel = Fmt.homeRelative(path)
        for (pattern, entry) in rules {
            if pattern.hasPrefix("~") || pattern.hasPrefix("/") {
                if rel == pattern || rel.hasPrefix(pattern + "/") || (pattern.hasSuffix("-") && rel.hasPrefix(pattern)) || (pattern.hasPrefix("/Applications/Adobe") && rel.hasPrefix(pattern)) {
                    return entry
                }
            } else if (rel as NSString).lastPathComponent == pattern || rel.contains("/" + pattern + "/") {
                return entry
            }
        }
        return nil
    }
}

/// Was seit dem letzten Scan gewachsen ist. Pro Scan werden Ordnergrössen (bis 5 Ebenen, ab 20 MB) gespeichert.
struct ScanRecord: Codable {
    var date: Date
    var free: Int64
    var used: Int64
    var sizes: [String: Int64]
}

struct Growth: Identifiable {
    let id = UUID()
    let path: String
    let delta: Int64
    let now: Int64
}

enum SnapshotStore {
    static var dir: URL {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Platz/Verlauf")
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    static func make(root: Node, volume: VolumeInfo) -> ScanRecord {
        var sizes: [String: Int64] = [:]
        func walk(_ n: Node, depth: Int) {
            for c in n.children where c.isDirectory && c.size >= 20_000_000 {
                sizes[c.path] = c.size
                if depth < 6 && !c.isPackage { walk(c, depth: depth + 1) }
            }
        }
        walk(root, depth: 0)
        return ScanRecord(date: Date(), free: volume.freeImportant, used: volume.used, sizes: sizes)
    }

    static func save(_ s: ScanRecord) {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        if let d = try? JSONEncoder().encode(s) {
            try? d.write(to: dir.appendingPathComponent(f.string(from: s.date) + ".json"))
        }
        // Höchstens 60 behalten
        let files = list()
        if files.count > 60 { for u in files.prefix(files.count - 60) { try? FileManager.default.removeItem(at: u) } }
    }

    static func list() -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    static func load(_ u: URL) -> ScanRecord? {
        guard let d = try? Data(contentsOf: u) else { return nil }
        return try? JSONDecoder().decode(ScanRecord.self, from: d)
    }

    /// Letzter Scan, der mindestens `minAge` alt ist (sonst der älteste vorhandene).
    static func previous(before date: Date, minAge: TimeInterval = 600) -> ScanRecord? {
        let all = list().reversed()
        for u in all {
            if let s = load(u), date.timeIntervalSince(s.date) >= minAge { return s }
        }
        return nil
    }

    /// Freier Speicher über die Zeit (für die kleine Kurve).
    static func freeHistory() -> [(Date, Int64)] {
        list().compactMap { u in load(u).map { ($0.date, $0.free) } }
    }

    /// Die Ordner, die am meisten gewachsen (oder geschrumpft) sind – jeweils so tief wie möglich, ohne doppelt zu zählen.
    static func growth(from old: ScanRecord, to new: ScanRecord, threshold: Int64 = 100_000_000) -> [Growth] {
        var deltas: [String: Int64] = [:]
        for (p, s) in new.sizes { deltas[p] = s - (old.sizes[p] ?? 0) }
        for (p, s) in old.sizes where new.sizes[p] == nil { deltas[p] = -s }
        let big = deltas.filter { abs($0.value) >= threshold }
        // Einen Ordner nur zeigen, wenn nicht ein Unterordner fast die ganze Änderung erklärt
        var out: [Growth] = []
        for (p, d) in big {
            let children = big.filter { $0.key.hasPrefix(p + "/") && ($0.value > 0) == (d > 0) }
            let explained = children.filter { c in !children.keys.contains { $0 != c.key && c.key.hasPrefix($0 + "/") } }.values.reduce(0, +)
            if !children.isEmpty && abs(explained) >= abs(d) * 7 / 10 { continue }
            out.append(Growth(path: p, delta: d, now: new.sizes[p] ?? 0))
        }
        return out.sorted { abs($0.delta) > abs($1.delta) }
    }
}
