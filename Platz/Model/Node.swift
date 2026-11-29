import Foundation
import SwiftUI

/// What a file is, for colours and the overview bar.
enum Kind: Int, CaseIterable, Identifiable, Codable {
    case apps, dev, ai, media, audio, documents, archives, caches, mail, other

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .apps: "Programme"
        case .dev: "Entwicklung"
        case .ai: "KI-Modelle"
        case .media: "Fotos & Videos"
        case .audio: "Musik & Audio"
        case .documents: "Dokumente"
        case .archives: "Archive & Installer"
        case .caches: "Caches"
        case .mail: "Mail & Nachrichten"
        case .other: "Sonstiges"
        }
    }

    var symbol: String {
        switch self {
        case .apps: "app.badge"
        case .dev: "hammer"
        case .ai: "cpu"
        case .media: "photo.on.rectangle"
        case .audio: "music.note"
        case .documents: "doc.text"
        case .archives: "shippingbox"
        case .caches: "clock.arrow.circlepath"
        case .mail: "envelope"
        case .other: "square.grid.2x2"
        }
    }

    var color: Color {
        switch self {
        case .apps: Color(red: 0.30, green: 0.52, blue: 0.95)
        case .dev: Color(red: 0.95, green: 0.55, blue: 0.20)
        case .ai: Color(red: 0.55, green: 0.45, blue: 0.85)
        case .media: Color(red: 0.25, green: 0.72, blue: 0.55)
        case .audio: Color(red: 0.90, green: 0.38, blue: 0.48)
        case .documents: Color(red: 0.32, green: 0.70, blue: 0.85)
        case .archives: Color(red: 0.78, green: 0.62, blue: 0.35)
        case .caches: Color(red: 0.60, green: 0.62, blue: 0.66)
        case .mail: Color(red: 0.45, green: 0.60, blue: 0.75)
        case .other: Color(red: 0.70, green: 0.70, blue: 0.72)
        }
    }

    static func forExtension(_ ext: String) -> Kind? {
        switch ext {
        case "jpg", "jpeg", "png", "heic", "heif", "gif", "tif", "tiff", "raw", "dng", "cr2", "nef", "arw", "webp", "psd", "bmp", "svg",
             "mov", "mp4", "m4v", "avi", "mkv", "webm", "mts", "braw", "prproj", "fcpbundle", "drp":
            return .media
        case "mp3", "m4a", "wav", "aiff", "aif", "flac", "aac", "ogg", "caf", "band", "logicx":
            return .audio
        case "pdf", "doc", "docx", "pages", "key", "numbers", "xls", "xlsx", "ppt", "pptx", "txt", "rtf", "md", "odt", "csv", "epub":
            return .documents
        case "zip", "dmg", "pkg", "iso", "rar", "7z", "tar", "gz", "tgz", "xz", "bz2", "xip", "ipa", "apk", "img":
            return .archives
        case "safetensors", "gguf", "ckpt", "pth", "pt", "onnx", "mlmodel", "mlpackage", "bin":
            return .ai
        default:
            return nil
        }
    }
}

/// One folder or (big enough) file in the scanned tree.
final class Node: Identifiable, Hashable {
    let id = UUID()
    let name: String
    let isDirectory: Bool
    var isPackage: Bool = false
    weak var parent: Node?
    var children: [Node] = []
    /// Allocated bytes on disk, including everything below.
    var size: Int64 = 0
    /// Number of files below.
    var fileCount: Int = 0
    /// Bytes and count of files too small to keep as their own node.
    var smallSize: Int64 = 0
    var smallCount: Int = 0
    var modified: Date = .distantPast
    var kind: Kind = .other
    /// Children were dropped to save memory (huge dependency folders).
    var collapsed = false
    /// Built by the parallel splitter; totals get summed after all walks finish.
    var isSplitNode = false

    init(name: String, isDirectory: Bool) {
        self.name = name
        self.isDirectory = isDirectory
    }

    static func == (a: Node, b: Node) -> Bool { a === b }
    func hash(into h: inout Hasher) { h.combine(ObjectIdentifier(self)) }

    var url: URL {
        var parts: [String] = []
        var n: Node? = self
        while let cur = n {
            parts.append(cur.name)
            n = cur.parent
        }
        let path = parts.reversed().joined(separator: "/")
        return URL(fileURLWithPath: path.hasPrefix("//") ? String(path.dropFirst()) : path)
    }

    var path: String { url.path }

    var displayName: String {
        if parent == nil { return (name as NSString).lastPathComponent.isEmpty ? name : (name as NSString).lastPathComponent }
        return name
    }

    var ext: String { (name as NSString).pathExtension.lowercased() }

    /// Children sorted by size, largest first.
    var sortedChildren: [Node] { children.sorted { $0.size > $1.size } }

    var depth: Int {
        var d = 0
        var n = parent
        while let p = n { d += 1; n = p.parent }
        return d
    }

    func isAncestor(of other: Node) -> Bool {
        var n = other.parent
        while let p = n {
            if p === self { return true }
            n = p.parent
        }
        return false
    }

    /// All file nodes below (not small aggregated ones).
    func forEachFile(_ body: (Node) -> Void) {
        for c in children {
            if c.isDirectory { c.forEachFile(body) } else { body(c) }
        }
    }

    func forEachNode(_ body: (Node) -> Void) {
        body(self)
        for c in children { c.forEachNode(body) }
    }

    /// Remove this node from its parent and subtract its size upwards.
    func detach() {
        guard let p = parent else { return }
        p.children.removeAll { $0 === self }
        var n: Node? = p
        while let cur = n {
            cur.size -= size
            cur.fileCount -= fileCount
            n = cur.parent
        }
        parent = nil
    }
}

enum Fmt {
    static func bytes(_ b: Int64) -> String {
        let v = Double(max(0, b))
        func f(_ x: Double, _ unit: String) -> String {
            let s = x >= 100 ? String(format: "%.0f", x) : x >= 10 ? String(format: "%.1f", x) : String(format: "%.2f", x)
            return s.replacingOccurrences(of: ".", with: ",") + " " + unit
        }
        if v >= 1e12 { return f(v / 1e12, "TB") }
        if v >= 1e9 { return f(v / 1e9, "GB") }
        if v >= 1e6 { return f(v / 1e6, "MB") }
        return String(format: "%.0f KB", max(1, v / 1e3))
    }

    static func gb(_ b: Int64) -> String {
        let g = Double(b) / 1_000_000_000
        if g >= 100 { return String(format: "%.0f GB", g) }
        if g >= 10 { return String(format: "%.0f GB", g) }
        return String(format: "%.1f GB", g).replacingOccurrences(of: ".", with: ",")
    }

    static func count(_ n: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.groupingSeparator = "’"
        return f.string(from: NSNumber(value: n)) ?? "\(n)"
    }

    static func age(_ d: Date) -> String {
        if d == .distantPast { return "–" }
        let days = Int(Date().timeIntervalSince(d) / 86400)
        if days < 1 { return "heute" }
        if days == 1 { return "gestern" }
        if days < 31 { return "vor \(days) Tagen" }
        if days < 365 { return "vor \(days / 30) Mon." }
        let y = days / 365
        return y == 1 ? "vor 1 Jahr" : "vor \(y) Jahren"
    }

    static func date(_ d: Date) -> String {
        if d == .distantPast { return "–" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_CH")
        f.dateStyle = .medium
        return f.string(from: d)
    }

    static func homeRelative(_ path: String) -> String {
        let home = NSHomeDirectory()
        if path.hasPrefix(home) { return "~" + path.dropFirst(home.count) }
        return path
    }
}
