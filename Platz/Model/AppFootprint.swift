import Foundation

/// Was ein Programm wirklich belegt: die App selbst plus ihre Daten in der Library.
struct AppFootprint: Identifiable {
    let id = UUID()
    let app: Node
    let name: String
    let bundleID: String?
    var data: [Node]
    var lastUsed: Date?
    var removable: Bool

    var appSize: Int64 { app.size }
    var dataSize: Int64 { data.reduce(0) { $0 + $1.size } }
    var total: Int64 { appSize + dataSize }
}

enum AppFootprints {
    /// Library-Ordner, in denen Programme ihre Daten ablegen
    static let places = ["Application Support", "Caches", "Containers", "Group Containers", "Logs", "HTTPStorages",
                         "WebKit", "Saved Application State", "Preferences", "Application Scripts", "Cookies"]

    static func build(root: Node, home: String) -> [AppFootprint] {
        guard let apps = root.children.first(where: { $0.name == "/Applications" }) else { return [] }
        let library = root.children.first { $0.name == home }?.children.first { $0.name == "Library" }

        // Alle Kandidaten-Ordner einmal nach kleingeschriebenem Namen sammeln
        var index: [String: [Node]] = [:]
        for place in places {
            guard let dir = library?.children.first(where: { $0.name == place }) else { continue }
            for c in dir.children { index[c.name.lowercased(), default: []].append(c) }
        }
        let allNames = Array(index.keys)

        var appNodes: [Node] = []
        for a in apps.children where a.isDirectory {
            if a.ext == "app" { appNodes.append(a) } else { appNodes += a.children.filter { $0.ext == "app" } }
        }

        var used = Set<ObjectIdentifier>()
        var out: [AppFootprint] = []
        for a in appNodes {
            let url = a.url
            let info = NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist"))
            let bid = (info?["CFBundleIdentifier"] as? String)?.lowercased()
            let display = (info?["CFBundleDisplayName"] as? String) ?? (info?["CFBundleName"] as? String) ?? a.name.replacingOccurrences(of: ".app", with: "")
            let fileName = a.name.replacingOccurrences(of: ".app", with: "")
            var keys = Set([fileName.lowercased(), display.lowercased()].filter { $0.count >= 3 })
            if let bid { keys.insert(bid) }

            var data: [Node] = []
            for name in allNames {
                // Genau der Name oder die Bundle-ID, oder eine Erweiterung der Bundle-ID (com.x.app.helper, com.x.app.ShipIt)
                let hit = keys.contains(name)
                    || (bid.map { name.hasPrefix($0 + ".") } ?? false)
                    || (bid.map { name.hasSuffix("." + $0) } ?? false) // Gruppen: TEAMID.com.x.app
                guard hit, let nodes = index[name] else { continue }
                for n in nodes where !used.contains(ObjectIdentifier(n)) { data.append(n) }
            }
            for n in data { used.insert(ObjectIdentifier(n)) }
            let removable = FileManager.default.isDeletableFile(atPath: url.path)
            out.append(AppFootprint(app: a, name: display, bundleID: bid, data: data.sorted { $0.size > $1.size },
                                    lastUsed: FindingsEngine.lastUsed(url), removable: removable))
        }
        return out.sorted { $0.total > $1.total }
    }
}
