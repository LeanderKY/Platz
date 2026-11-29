import Foundation
import CryptoKit

struct DuplicateGroup: Identifiable {
    let id = UUID()
    let size: Int64
    var files: [Node]
    /// What could be freed by keeping one copy.
    var wasted: Int64 { size * Int64(max(0, files.count - 1)) }
}

enum Duplicates {
    /// Finds identical files (≥ minSize) under `root`. Compares size, then a sample hash, then the full content.
    static func find(in root: Node, minSize: Int64 = 1_000_000, progress: @escaping (Double, String) -> Void, cancelled: () -> Bool) -> [DuplicateGroup] {
        var bySize: [Int64: [Node]] = [:]
        root.forEachFile { f in
            guard f.size >= minSize else { return }
            let p = f.path
            guard isUserContent(f) else { return }
            bySize[f.size, default: []].append(f)
        }
        let candidates = bySize.values.filter { $0.count > 1 }
        let total = max(1, candidates.reduce(0) { $0 + $1.count })
        var done = 0
        var groups: [DuplicateGroup] = []

        for list in candidates {
            if cancelled() { break }
            var bySample: [String: [Node]] = [:]
            for f in list {
                done += 1
                if done % 20 == 0 { progress(Double(done) / Double(total) * 0.6, f.name) }
                if let h = sampleHash(f.url) { bySample[h, default: []].append(f) }
            }
            for same in bySample.values where same.count > 1 {
                var byFull: [String: [Node]] = [:]
                for f in same {
                    if cancelled() { break }
                    progress(min(0.99, 0.6 + Double(done) / Double(total) * 0.4), f.name)
                    if let h = fullHash(f.url) { byFull[h, default: []].append(f) }
                }
                for g in byFull.values where g.count > 1 {
                    groups.append(DuplicateGroup(size: g[0].size, files: g.sorted { $0.modified < $1.modified }))
                }
            }
        }
        progress(1, "")
        return groups.sorted { $0.wasted > $1.wasted }
    }

    /// Nur eigene Dateien: Videos, Fotos, Musik, Dokumente, Archive – nicht in Programmen, versteckten Ordnern,
    /// Bibliotheken oder Build-Ordnern (dort gehören gleiche Dateien zusammen, z. B. server.jar in zwei Minecraft-Servern).
    static func isUserContent(_ f: Node) -> Bool {
        guard let kind = Kind.forExtension(f.ext), [.media, .audio, .documents, .archives].contains(kind) else { return false }
        let p = f.path
        let blocked = [".app/", "/Library/", "/node_modules/", ".photoslibrary/", "/site-packages/", "/build/", "/libraries/",
                       "/DerivedData/", "/caches/", "/Caches/", "/gradle-cache/", "/versions/", "/Pods/", "/vendor/", "/dist/"]
        if blocked.contains(where: p.contains) { return false }
        // Versteckte Ordner (.git, .cache, .codex …)
        if p.split(separator: "/").dropLast().contains(where: { $0.hasPrefix(".") }) { return false }
        return true
    }

    /// Offensichtliche Kopie: „Datei (1).zip“, „Kopie“, oder liegt in Downloads, während eine andere Kopie woanders liegt.
    static func isObviousCopy(_ f: Node, keeper: Node) -> Bool {
        if f.name.range(of: #"(\s\d+|\s?\(\d+\)|[ _-]?[Kk]opie|[ _-]?copy)(\.\w+)?$"#, options: .regularExpression) != nil { return true }
        return f.path.contains("/Downloads/") && !keeper.path.contains("/Downloads/")
    }

    /// First and last 64 KB plus the middle, enough to tell most different files apart cheaply.
    static func sampleHash(_ url: URL) -> String? {
        guard let h = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? h.close() }
        var hasher = SHA256()
        let chunk = 64 * 1024
        guard let size = try? h.seekToEnd() else { return nil }
        for offset in [UInt64(0), size / 2, size > UInt64(chunk) ? size - UInt64(chunk) : 0] {
            try? h.seek(toOffset: offset)
            if let d = try? h.read(upToCount: chunk) { hasher.update(data: d) }
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    static func fullHash(_ url: URL) -> String? {
        guard let h = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? h.close() }
        var hasher = SHA256()
        while true {
            guard let d = try? h.read(upToCount: 4 * 1024 * 1024), !d.isEmpty else { break }
            hasher.update(data: d)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// The copy to keep: not in Downloads/Trash-like places, then the oldest (the original).
    static func suggestedKeeper(_ g: DuplicateGroup) -> Node {
        func score(_ n: Node) -> Int {
            let p = n.path
            var s = 0
            if p.contains("/Downloads/") { s += 3 }
            if p.contains("/Desktop/") { s += 1 }
            if n.name.range(of: #"(\s\d+|\(\d+\)|Kopie|copy)\.\w+$"#, options: [.regularExpression, .caseInsensitive]) != nil { s += 4 }
            return s
        }
        return g.files.min { a, b in
            let sa = score(a), sb = score(b)
            return sa == sb ? a.modified < b.modified : sa < sb
        } ?? g.files[0]
    }
}

/// Parses search text like "video >500MB alt:90 in:Downloads" into a filter.
struct FileQuery {
    var words: [String] = []
    var minSize: Int64?
    var maxSize: Int64?
    var kinds: Set<Kind> = []
    var exts: Set<String> = []
    var olderThanDays: Int?
    var newerThanDays: Int?
    var inFolder: String?
    var foldersToo = false

    static let kindWords: [String: Kind] = [
        "video": .media, "videos": .media, "bild": .media, "bilder": .media, "foto": .media, "fotos": .media, "medien": .media,
        "musik": .audio, "audio": .audio, "dokument": .documents, "dokumente": .documents, "doc": .documents,
        "archiv": .archives, "archive": .archives, "installer": .archives, "app": .apps, "apps": .apps, "programme": .apps,
        "ki": .ai, "modell": .ai, "modelle": .ai, "cache": .caches, "caches": .caches, "code": .dev, "dev": .dev, "entwicklung": .dev,
    ]

    init(_ text: String) {
        for raw in text.split(separator: " ") {
            let t = String(raw).lowercased()
            if t.hasPrefix(">") || t.hasPrefix("<") {
                if let b = Self.parseSize(String(t.dropFirst())) {
                    if t.hasPrefix(">") { minSize = b } else { maxSize = b }
                    continue
                }
            }
            if let r = t.range(of: ":") {
                let key = String(t[..<r.lowerBound]), val = String(t[r.upperBound...])
                switch key {
                case "alt", "älter", "old": olderThanDays = Self.parseDays(val); continue
                case "neu", "new": newerThanDays = Self.parseDays(val); continue
                case "in": inFolder = val; continue
                case "typ", "ext": exts.insert(val.trimmingCharacters(in: CharacterSet(charactersIn: "."))); continue
                default: break
                }
            }
            if t.hasPrefix("."), t.count > 1 { exts.insert(String(t.dropFirst())); continue }
            if t == "ordner" { foldersToo = true; continue }
            if let k = Self.kindWords[t] { kinds.insert(k); continue }
            words.append(t)
        }
    }

    var isEmpty: Bool {
        words.isEmpty && minSize == nil && maxSize == nil && kinds.isEmpty && exts.isEmpty && olderThanDays == nil && newerThanDays == nil && inFolder == nil
    }

    static func parseSize(_ s: String) -> Int64? {
        let s = s.replacingOccurrences(of: ",", with: ".")
        let units: [(String, Double)] = [("tb", 1e12), ("gb", 1e9), ("g", 1e9), ("mb", 1e6), ("m", 1e6), ("kb", 1e3), ("k", 1e3)]
        for (u, f) in units where s.hasSuffix(u) {
            if let v = Double(s.dropLast(u.count)) { return Int64(v * f) }
        }
        if let v = Double(s) { return Int64(v * 1e6) }
        return nil
    }

    static func parseDays(_ s: String) -> Int? {
        if s.hasSuffix("j") || s.hasSuffix("y") { return Int(s.dropLast()).map { $0 * 365 } }
        if s.hasSuffix("m") { return Int(s.dropLast()).map { $0 * 30 } }
        if s.hasSuffix("w") { return Int(s.dropLast()).map { $0 * 7 } }
        if s.hasSuffix("d") || s.hasSuffix("t") { return Int(s.dropLast()) }
        return Int(s)
    }

    func matches(_ n: Node, now: Date) -> Bool {
        if !foldersToo && n.isDirectory && !n.isPackage { return false }
        if let m = minSize, n.size < m { return false }
        if let m = maxSize, n.size > m { return false }
        if !kinds.isEmpty && !kinds.contains(n.kind) { return false }
        if !exts.isEmpty && !exts.contains(n.ext) { return false }
        if let d = olderThanDays, now.timeIntervalSince(n.modified) < Double(d) * 86400 { return false }
        if let d = newerThanDays, now.timeIntervalSince(n.modified) > Double(d) * 86400 { return false }
        if !words.isEmpty || inFolder != nil {
            let name = n.name.lowercased()
            for w in words where !name.contains(w) { return false }
            if let f = inFolder, !(n.parent?.path.lowercased().contains(f) ?? false) { return false }
        }
        return true
    }
}
