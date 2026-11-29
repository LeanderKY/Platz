import Foundation

/// Sorts the loose files of a folder (Downloads, Desktop) into subfolders by type.
enum Organizer {
    struct Move: Identifiable, Hashable {
        let id = UUID()
        let from: URL
        let to: URL
        let group: String
        let size: Int64
    }

    struct Rule {
        let folder: String
        let symbol: String
        let exts: Set<String>
    }

    static let rules: [Rule] = [
        Rule(folder: "Routen", symbol: "point.topleft.down.to.point.bottomright.curvepath", exts: ["gpx", "fit", "tcx", "kml"]),
        Rule(folder: "Bilder", symbol: "photo", exts: ["jpg", "jpeg", "png", "heic", "heif", "gif", "webp", "tif", "tiff", "bmp", "svg", "raw", "dng", "avif", "ico"]),
        Rule(folder: "Videos", symbol: "film", exts: ["mov", "mp4", "m4v", "avi", "mkv", "webm", "mts"]),
        Rule(folder: "Audio", symbol: "music.note", exts: ["mp3", "m4a", "wav", "aiff", "aif", "flac", "aac", "ogg", "caf"]),
        Rule(folder: "Dokumente", symbol: "doc.text", exts: ["pdf", "doc", "docx", "pages", "txt", "rtf", "md", "odt", "epub", "key", "ppt", "pptx", "numbers", "xls", "xlsx", "csv", "tex"]),
        Rule(folder: "Installer", symbol: "shippingbox", exts: ["dmg", "pkg", "iso", "xip", "msi", "exe", "ipa", "apk", "mpkg"]),
        Rule(folder: "Archive", symbol: "archivebox", exts: ["zip", "rar", "7z", "tar", "gz", "tgz", "xz", "bz2"]),
        Rule(folder: "Code", symbol: "chevron.left.forwardslash.chevron.right", exts: ["py", "js", "ts", "tsx", "jsx", "swift", "json", "html", "css", "sh", "java", "kt", "c", "cpp", "h", "rb", "go", "rs", "ipynb", "yml", "yaml", "lua", "xml", "sql"]),
        Rule(folder: "Design & 3D", symbol: "cube", exts: ["psd", "ai", "fig", "sketch", "blend", "stl", "obj", "fbx", "glb", "gltf", "usdz", "afdesign", "xd", "indd"]),
        Rule(folder: "Schriften", symbol: "textformat", exts: ["ttf", "otf", "woff", "woff2"]),
    ]

    static let screenshotPrefixes = ["Bildschirmfoto", "Screenshot", "Bildschirmaufnahme", "Screen Recording", "Bildschirmaufnahme"]
    static let ignore: Set<String> = ["crdownload", "download", "part", "partial", "tmp", "localized"]

    static var managedFolders: Set<String> { Set(rules.map(\.folder) + ["Bildschirmfotos"]) }

    /// What would move, without touching anything.
    static func plan(folder: URL, now: Date = Date()) -> [Move] {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey, .totalFileAllocatedSizeKey, .isPackageKey], options: [.skipsHiddenFiles]) else { return [] }
        var moves: [Move] = []
        let monthFmt = DateFormatter()
        monthFmt.dateFormat = "yyyy-MM"
        for item in items {
            let v = try? item.resourceValues(forKeys: [.isDirectoryKey, .contentModificationDateKey, .totalFileAllocatedSizeKey, .isPackageKey])
            let isDir = v?.isDirectory ?? false
            let isPackage = v?.isPackage ?? false
            if isDir && !isPackage { continue } // leave folders alone
            let ext = item.pathExtension.lowercased()
            if ignore.contains(ext) { continue }
            let modified = v?.contentModificationDate ?? .distantPast
            // Still being written (download in progress, export running).
            if now.timeIntervalSince(modified) < 120 { continue }
            let name = item.lastPathComponent
            let size = Int64(v?.totalFileAllocatedSize ?? 0)
            if screenshotPrefixes.contains(where: { name.hasPrefix($0) }) {
                let sub = "Bildschirmfotos/" + monthFmt.string(from: modified)
                moves.append(Move(from: item, to: folder.appendingPathComponent(sub).appendingPathComponent(name), group: "Bildschirmfotos", size: size))
                continue
            }
            if isPackage && ext == "app" {
                moves.append(Move(from: item, to: folder.appendingPathComponent("Installer").appendingPathComponent(name), group: "Installer", size: size))
                continue
            }
            if let rule = rules.first(where: { $0.exts.contains(ext) }) {
                moves.append(Move(from: item, to: folder.appendingPathComponent(rule.folder).appendingPathComponent(name), group: rule.folder, size: size))
            }
        }
        return moves.sorted { $0.group == $1.group ? $0.from.lastPathComponent.localizedStandardCompare($1.from.lastPathComponent) == .orderedAscending : $0.group < $1.group }
    }

    /// Performs the moves; returns what actually moved.
    static func apply(_ moves: [Move]) -> [(from: URL, to: URL, size: Int64)] {
        let fm = FileManager.default
        var done: [(URL, URL, Int64)] = []
        for m in moves {
            let dir = m.to.deletingLastPathComponent()
            do {
                try fm.createDirectory(at: dir, withIntermediateDirectories: true)
                let dst = freeName(in: dir, for: m.to.lastPathComponent)
                try fm.moveItem(at: m.from, to: dst)
                done.append((m.from, dst, m.size))
            } catch {
                continue
            }
        }
        return done
    }

    /// "Datei.pdf" → "Datei 2.pdf" if taken.
    static func freeName(in dir: URL, for name: String) -> URL {
        let fm = FileManager.default
        var candidate = dir.appendingPathComponent(name)
        guard fm.fileExists(atPath: candidate.path) else { return candidate }
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        var i = 2
        repeat {
            candidate = dir.appendingPathComponent(ext.isEmpty ? "\(base) \(i)" : "\(base) \(i).\(ext)")
            i += 1
        } while fm.fileExists(atPath: candidate.path)
        return candidate
    }

    static func symbol(for group: String) -> String {
        if group == "Bildschirmfotos" { return "camera.viewfinder" }
        return rules.first { $0.folder == group }?.symbol ?? "folder"
    }
}

/// Watches a folder and sorts new files automatically while the app runs.
@MainActor
final class AutoOrganizer {
    static let shared = AutoOrganizer()
    private var timer: Timer?

    var enabledFolders: [String] {
        get { UserDefaults.standard.stringArray(forKey: "autoOrganize") ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: "autoOrganize"); restart() }
    }

    func restart() {
        timer?.invalidate()
        guard !enabledFolders.isEmpty else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in
            MainActor.assumeIsolated { AutoOrganizer.shared.tick() }
        }
        tick()
    }

    private func tick() {
        for path in enabledFolders {
            let moves = Organizer.plan(folder: URL(fileURLWithPath: path))
            guard !moves.isEmpty else { continue }
            let done = Organizer.apply(moves)
            if !done.isEmpty { AppModel.shared.recordMoves(done) }
        }
    }
}
