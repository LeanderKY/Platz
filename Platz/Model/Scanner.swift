import Foundation

/// Live counters shared between scan threads and the UI.
final class ScanProgress: @unchecked Sendable {
    private let lock = NSLock()
    private var _files = 0
    private var _bytes: Int64 = 0
    private var _errors = 0
    private var _current = ""
    private var _kindBytes = [Int64](repeating: 0, count: Kind.allCases.count)

    func add(files: Int, bytes: Int64, errors: Int, current: String?, kinds: [Int64]) {
        lock.lock()
        _files += files
        _bytes += bytes
        _errors += errors
        if let current { _current = current }
        for i in 0..<kinds.count { _kindBytes[i] += kinds[i] }
        lock.unlock()
    }

    var snapshot: (files: Int, bytes: Int64, errors: Int, current: String, kinds: [Int64]) {
        lock.lock(); defer { lock.unlock() }
        return (_files, _bytes, _errors, _current, _kindBytes)
    }
}

/// Walks folders with fts (fast, no Finder overhead) and builds a size tree.
enum Scanner {
    /// Files smaller than this are only counted, not kept as nodes.
    static let keepFileThreshold: Int64 = 100 * 1024
    /// SF_DATALESS: Inhalt liegt nur in der Cloud
    static let datalessFlag: UInt32 = 0x40000000
    /// Folders smaller than this lose their children after scanning.
    static let pruneFolderThreshold: Int64 = 2 * 1024 * 1024
    /// Folders whose insides never matter for cleaning.
    static let collapseNames: Set<String> = ["node_modules", ".git", "site-packages", ".gradle", "Pods", ".build"]

    static let packageExtensions: Set<String> = ["app", "photoslibrary", "bundle", "framework", "xcarchive", "fcpbundle",
                                                 "musiclibrary", "tvlibrary", "photoslibrary", "logicx", "band",
                                                 "xcodeproj", "xcworkspace", "plugin", "kext", "mlpackage", "rtfd",
                                                 "pages", "numbers", "key", "imovielibrary", "lrlibrary", "dmgpart"]

    /// Scan several roots in parallel. Returns a virtual root whose children are the given roots.
    static func scan(roots: [URL], skip: Set<String> = [], progress: ScanProgress, cancelled: @escaping () -> Bool) -> Node {
        let top = Node(name: "", isDirectory: true)
        var jobs: [(parent: Node, url: URL, zone: Kind?)] = []
        var rootNodes: [Node] = []

        for r in roots {
            let n = Node(name: r.path, isDirectory: true)
            n.isSplitNode = true
            n.parent = top
            rootNodes.append(n)
            split(node: n, url: r, zone: zone(forPath: r.path, name: r.lastPathComponent, parentZone: nil),
                  depth: 0, skip: skip, jobs: &jobs, progress: progress)
        }

        // Biggest guesses first keeps all cores busy until the end.
        let results = UnsafeMutableBufferPointer<Node?>.allocate(capacity: jobs.count)
        results.initialize(repeating: nil)
        DispatchQueue.concurrentPerform(iterations: jobs.count) { i in
            if cancelled() { return }
            let job = jobs[i]
            results[i] = walk(url: job.url, zone: job.zone, skip: skip, progress: progress, cancelled: cancelled)
        }
        for (i, job) in jobs.enumerated() {
            if let n = results[i] {
                n.parent = job.parent
                job.parent.children.append(n)
            }
        }
        results.deallocate()

        top.isSplitNode = true
        top.children = rootNodes
        finalize(top)
        _ = assignKinds(top)
        return top
    }

    /// Lists a folder's direct children; big known folders are split one more level so the walk runs in parallel.
    private static func split(node: Node, url: URL, zone: Kind?, depth: Int, skip: Set<String>, jobs: inout [(parent: Node, url: URL, zone: Kind?)], progress: ScanProgress) {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: []) else {
            progress.add(files: 0, bytes: 0, errors: 1, current: nil, kinds: [])
            return
        }
        var kinds = [Int64](repeating: 0, count: Kind.allCases.count)
        var files = 0
        var bytes: Int64 = 0
        for item in items {
            let name = item.lastPathComponent
            var st = stat()
            guard lstat(item.path, &st) == 0 else { continue }
            let mode = st.st_mode & S_IFMT
            if mode == S_IFLNK { continue }
            if mode == S_IFDIR {
                if skip.contains(item.path) || (st.st_flags & UInt32(datalessFlag)) != 0 { continue }
                let z = self.zone(forPath: item.path, name: name, parentZone: zone)
                let splitMore = depth < 2 && (name == "Library" || name == "Application Support" || name == "Containers"
                                             || name == "Group Containers" || name == "Developer" || name == "Projects"
                                             || name == "Caches" || name == "Desktop" || name == "Documents" || name == "Downloads")
                if splitMore {
                    let child = Node(name: name, isDirectory: true)
                    child.isSplitNode = true
                    child.parent = node
                    child.kind = z ?? .other
                    child.modified = Date(timeIntervalSince1970: TimeInterval(st.st_mtimespec.tv_sec))
                    node.children.append(child)
                    split(node: child, url: item, zone: z, depth: depth + 1, skip: skip, jobs: &jobs, progress: progress)
                } else {
                    jobs.append((node, item, z))
                }
            } else if mode == S_IFREG {
                let size = Int64(st.st_blocks) * 512
                let kind = zone ?? Kind.forExtension((name as NSString).pathExtension.lowercased()) ?? .other
                add(file: name, size: size, mtime: st.st_mtimespec.tv_sec, kind: kind, to: node)
                kinds[kind.rawValue] += size
                files += 1
                bytes += size
            }
        }
        progress.add(files: files, bytes: bytes, errors: 0, current: url.path, kinds: kinds)
    }

    private static func add(file name: String, size: Int64, mtime: Int, kind: Kind, to dir: Node) {
        dir.fileCount += 1
        dir.size += size
        if size >= keepFileThreshold {
            let f = Node(name: name, isDirectory: false)
            f.size = size
            f.fileCount = 1
            f.kind = kind
            f.modified = Date(timeIntervalSince1970: TimeInterval(mtime))
            f.parent = dir
            dir.children.append(f)
        } else {
            dir.smallSize += size
            dir.smallCount += 1
        }
    }

    /// Recursively walks one folder with fts and returns its node (sizes of the folder itself not yet summed upwards).
    private static func walk(url: URL, zone rootZone: Kind?, skip: Set<String>, progress: ScanProgress, cancelled: () -> Bool) -> Node? {
        var stack: [(node: Node, zone: Kind?, collapse: Bool)] = []
        var result: Node?
        var kinds = [Int64](repeating: 0, count: Kind.allCases.count)
        var files = 0
        var bytes: Int64 = 0
        var errors = 0
        var tick = 0

        let cpath = strdup(url.path)
        defer { free(cpath) }
        var argv: [UnsafeMutablePointer<CChar>?] = [cpath, nil]
        guard let fts = fts_open(&argv, FTS_PHYSICAL | FTS_XDEV | FTS_NOCHDIR, nil) else { return nil }
        defer { fts_close(fts) }

        func flush(_ current: String?) {
            progress.add(files: files, bytes: bytes, errors: errors, current: current, kinds: kinds)
            files = 0; bytes = 0; errors = 0
            for i in 0..<kinds.count { kinds[i] = 0 }
        }

        while let ent = fts_read(fts) {
            let info = Int32(ent.pointee.fts_info)
            switch info {
            case FTS_D:
                let name = ftsName(ent)
                let isRoot = stack.isEmpty
                // Nur in der Cloud gespeicherte Ordner (iCloud, Google Drive) würden beim Öffnen heruntergeladen
                let dataless = ((ent.pointee.fts_statp?.pointee.st_flags ?? 0) & UInt32(Scanner.datalessFlag)) != 0
                if !isRoot, dataless || (!skip.isEmpty && skip.contains(String(cString: ent.pointee.fts_path))) {
                    fts_set(fts, ent, FTS_SKIP)
                    // fts still reports a post-order visit; a shared entry makes it a no-op.
                    if let owner = stack.last { stack.append(owner) }
                    break
                }
                if let owner = stack.last, owner.collapse {
                    stack.append(owner)
                    break
                }
                let parentZone = stack.last?.zone ?? nil
                let z: Kind? = isRoot ? rootZone : zone(forPath: nil, name: name, parentZone: parentZone)
                let node = Node(name: isRoot ? url.lastPathComponent : name, isDirectory: true)
                node.kind = z ?? .other
                if let st = ent.pointee.fts_statp?.pointee {
                    node.modified = Date(timeIntervalSince1970: TimeInterval(st.st_mtimespec.tv_sec))
                }
                let ext = (name as NSString).pathExtension.lowercased()
                node.isPackage = !ext.isEmpty && packageExtensions.contains(ext)
                if let parent = stack.last?.node {
                    node.parent = parent
                    parent.children.append(node)
                }
                let collapse = collapseNames.contains(name)
                node.collapsed = collapse
                stack.append((node, z, collapse))
                if isRoot { result = node }
                tick += 1
                if tick % 400 == 0 {
                    if cancelled() { return result }
                    flush(String(cString: ent.pointee.fts_path))
                }
            case FTS_DP:
                guard let top = stack.popLast() else { break }
                // A collapsed subtree shares its owner's node; only the owner finishes it.
                if let next = stack.last, next.node === top.node { break }
                let node = top.node
                if let parent = node.parent {
                    parent.size += node.size
                    parent.fileCount += node.fileCount
                    if node.modified > parent.modified { parent.modified = node.modified }
                }
                if !node.isPackage && node.size < pruneFolderThreshold && !node.children.isEmpty {
                    node.smallSize = node.size
                    node.smallCount = node.fileCount
                    node.children = []
                }
            case FTS_F, FTS_DEFAULT:
                guard let st = ent.pointee.fts_statp?.pointee, let owner = stack.last else { break }
                let size = Int64(st.st_blocks) * 512
                let name = ftsName(ent)
                let kind = owner.zone ?? Kind.forExtension((name as NSString).pathExtension.lowercased()) ?? .other
                if owner.collapse {
                    owner.node.size += size
                    owner.node.fileCount += 1
                    owner.node.smallSize += size
                    owner.node.smallCount += 1
                    if Date(timeIntervalSince1970: TimeInterval(st.st_mtimespec.tv_sec)) > owner.node.modified {
                        owner.node.modified = Date(timeIntervalSince1970: TimeInterval(st.st_mtimespec.tv_sec))
                    }
                } else {
                    add(file: name, size: size, mtime: st.st_mtimespec.tv_sec, kind: kind, to: owner.node)
                }
                kinds[kind.rawValue] += size
                files += 1
                bytes += size
            case FTS_DNR, FTS_ERR, FTS_NS:
                errors += 1
            default:
                break
            }
        }
        flush(nil)
        return result
    }

    private static func ftsName(_ ent: UnsafeMutablePointer<FTSENT>) -> String {
        withUnsafePointer(to: &ent.pointee.fts_name) {
            String(cString: UnsafeRawPointer($0).assumingMemoryBound(to: CChar.self))
        }
    }

    /// Sums sizes of nodes created by `split` (walk results already carry their own totals).
    private static func finalize(_ node: Node) {
        guard node.isDirectory else { return }
        for c in node.children where c.isDirectory {
            if c.isSplitNode { finalize(c) }
            node.size += c.size
            node.fileCount += c.fileCount
            if c.modified > node.modified { node.modified = c.modified }
        }
    }

    /// Folders without a fixed category take the colour of what fills them most.
    private static func assignKinds(_ node: Node) -> [Int64] {
        var sums = [Int64](repeating: 0, count: Kind.allCases.count)
        if !node.isDirectory {
            sums[node.kind.rawValue] = node.size
            return sums
        }
        for c in node.children {
            let s = assignKinds(c)
            for i in 0..<sums.count { sums[i] += s[i] }
        }
        let rest = node.size - sums.reduce(0, +)
        if rest > 0 { sums[node.kind.rawValue] += rest }
        if node.kind == .other, let best = sums.indices.max(by: { sums[$0] < sums[$1] }), sums[best] > 0 {
            node.kind = Kind(rawValue: best) ?? .other
        }
        return sums
    }

    /// Which category a folder puts everything inside it into.
    static func zone(forPath path: String?, name: String, parentZone: Kind?) -> Kind? {
        if let p = parentZone, p != .other { return p }
        let lower = name.lowercased()
        let ext = (lower as NSString).pathExtension
        if ext == "app" { return .apps }
        if ext == "photoslibrary" || ext == "fcpbundle" || ext == "imovielibrary" || ext == "lrlibrary" { return .media }
        if ext == "musiclibrary" || ext == "logicx" || ext == "band" { return .audio }
        switch name {
        case "Caches", ".npm", ".cache", "pip", "Homebrew", "CachedData", "Code Cache", "GPUCache", "ShaderCache":
            if name == ".cache" { return nil } // ~/.cache holds models too; decide per child
            return .caches
        case "DerivedData", "CoreSimulator", "node_modules", ".venv", "venv", ".gradle", "Developer", "Xcode", ".android",
             "sdk", ".cargo", ".rustup", ".conda", "miniconda3", "anaconda3", ".pyenv", ".nvm", "Pods", ".build", ".swiftpm":
            return .dev
        case "huggingface", ".ollama", ".lmstudio", "lm-studio", "LM Studio", "model_zoo", "checkpoints", "comfyui", "ComfyUI":
            return .ai
        case "Mail", "Messages", "MobileSync":
            return .mail
        case "Applications":
            return .apps
        case "Movies", "Pictures":
            return .media
        case "Music":
            return .audio
        default:
            return nil
        }
    }
}

