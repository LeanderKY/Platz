import XCTest
@testable import Platz

final class QueryTests: XCTestCase {
    func testParsesSizesKindsAndAge() {
        let q = FileQuery("video >1gb alt:6m in:downloads ferien")
        XCTAssertEqual(q.minSize, 1_000_000_000)
        XCTAssertEqual(q.kinds, [.media])
        XCTAssertEqual(q.olderThanDays, 180)
        XCTAssertEqual(q.inFolder, "downloads")
        XCTAssertEqual(q.words, ["ferien"])
    }

    func testUnitsAndExtensions() {
        XCTAssertEqual(FileQuery.parseSize("500mb"), 500_000_000)
        XCTAssertEqual(FileQuery.parseSize("1,5g"), 1_500_000_000)
        XCTAssertEqual(FileQuery.parseDays("2j"), 730)
        XCTAssertEqual(FileQuery.parseDays("3w"), 21)
        let q = FileQuery(".pdf typ:zip <10mb")
        XCTAssertEqual(q.exts, ["pdf", "zip"])
        XCTAssertEqual(q.maxSize, 10_000_000)
    }

    func testMatching() {
        let dir = Node(name: "/Users/x/Downloads", isDirectory: true)
        let f = Node(name: "Ferien.mov", isDirectory: false)
        f.size = 2_000_000_000
        f.kind = .media
        f.modified = Date().addingTimeInterval(-400 * 86400)
        f.parent = dir
        let now = Date()
        XCTAssertTrue(FileQuery("video >1gb alt:1j in:downloads").matches(f, now: now))
        XCTAssertFalse(FileQuery("video <1gb").matches(f, now: now))
        XCTAssertFalse(FileQuery("neu:7").matches(f, now: now))
        XCTAssertFalse(FileQuery("dokumente").matches(f, now: now))
    }
}

final class TreemapTests: XCTestCase {
    func testAreasAreProportionalAndInside() {
        let rect = CGRect(x: 0, y: 0, width: 400, height: 300)
        let values: [Double] = [50, 25, 12, 8, 5]
        let rects = Treemap.layout(values, in: rect)
        let total = values.reduce(0, +)
        for (v, r) in zip(values, rects) {
            XCTAssertEqual(Double(r.width * r.height), v / total * 120_000, accuracy: 1)
            XCTAssertTrue(rect.insetBy(dx: -0.5, dy: -0.5).contains(r))
        }
        // Keine Überlappungen
        for i in rects.indices { for j in rects.indices where i < j {
            XCTAssertLessThan(rects[i].intersection(rects[j]).width * rects[i].intersection(rects[j]).height, 1)
        } }
    }
}

final class OrganizerTests: XCTestCase {
    func testPlanSortsByTypeAndSkipsFoldersAndPartials() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("platz-test-\(UUID())")
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("Ordner"), withIntermediateDirectories: true)
        let old = Date().addingTimeInterval(-3600)
        for name in ["a.pdf", "b.png", "Bildschirmfoto 2026-11-04 um 17.49.37.png", "c.dmg", "tour.gpx", "x.crdownload", "neu.pdf"] {
            let u = dir.appendingPathComponent(name)
            try Data("x".utf8).write(to: u)
            if name != "neu.pdf" { try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: u.path) }
        }
        let plan = Organizer.plan(folder: dir)
        let groups = Dictionary(uniqueKeysWithValues: plan.map { ($0.from.lastPathComponent, $0.group) })
        XCTAssertEqual(groups["a.pdf"], "Dokumente")
        XCTAssertEqual(groups["b.png"], "Bilder")
        XCTAssertEqual(groups["c.dmg"], "Installer")
        XCTAssertEqual(groups["tour.gpx"], "Routen")
        XCTAssertEqual(groups["Bildschirmfoto 2026-11-04 um 17.49.37.png"], "Bildschirmfotos")
        XCTAssertNil(groups["x.crdownload"], "laufende Downloads bleiben")
        XCTAssertNil(groups["neu.pdf"], "gerade geschriebene Dateien bleiben")
        XCTAssertNil(groups["Ordner"], "Ordner bleiben")
        let done = Organizer.apply(plan)
        XCTAssertEqual(done.count, 5)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("Routen/tour.gpx").path))
        try? FileManager.default.removeItem(at: dir)
    }

    func testFreeNameAddsNumber() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("platz-test-\(UUID())")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data().write(to: dir.appendingPathComponent("Datei.pdf"))
        XCTAssertEqual(Organizer.freeName(in: dir, for: "Datei.pdf").lastPathComponent, "Datei 2.pdf")
        try? FileManager.default.removeItem(at: dir)
    }
}

final class GrowthTests: XCTestCase {
    func testReportsDeepestFolderThatExplainsGrowth() {
        let old = ScanRecord(date: .distantPast, free: 10, used: 0, sizes: ["/a": 1_000_000_000, "/a/b": 900_000_000, "/a/b/c": 800_000_000, "/x": 500_000_000])
        let new = ScanRecord(date: Date(), free: 5, used: 0, sizes: ["/a": 3_000_000_000, "/a/b": 2_900_000_000, "/a/b/c": 2_800_000_000, "/x": 100_000_000])
        let g = SnapshotStore.growth(from: old, to: new)
        XCTAssertEqual(g.first?.path, "/a/b/c")
        XCTAssertEqual(g.first?.delta, 2_000_000_000)
        XCTAssertFalse(g.contains { $0.path == "/a" }, "Oberordner nicht doppelt zählen")
        XCTAssertTrue(g.contains { $0.path == "/x" && $0.delta < 0 })
    }
}

final class ScannerTests: XCTestCase {
    func testSizesAddUp() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("platz-scan-\(UUID())")
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("sub/deep"), withIntermediateDirectories: true)
        try Data(count: 300_000).write(to: dir.appendingPathComponent("big.bin"))
        try Data(count: 1000).write(to: dir.appendingPathComponent("sub/small.txt"))
        try Data(count: 3_000_000).write(to: dir.appendingPathComponent("sub/deep/video.mov"))
        let root = Scanner.scan(roots: [dir], progress: ScanProgress()) { false }
        let top = try XCTUnwrap(root.children.first)
        XCTAssertEqual(top.fileCount, 3)
        XCTAssertGreaterThanOrEqual(top.size, 3_300_000)
        XCTAssertEqual(root.size, top.size)
        var mov: Node?
        root.forEachNode { if $0.name == "video.mov" { mov = $0 } }
        XCTAssertEqual(mov?.kind, .media)
        try? FileManager.default.removeItem(at: dir)
    }
}

@MainActor
final class ProtectionTests: XCTestCase {
    func testSystemFoldersAreProtected() {
        let model = AppModel.shared
        let h = NSHomeDirectory()
        let top = Node(name: "", isDirectory: true)
        let home = Node(name: h, isDirectory: true); home.parent = top
        func child(_ name: String, of p: Node) -> Node { let n = Node(name: name, isDirectory: true); n.parent = p; return n }
        let library = child("Library", of: home)
        let caches = child("Caches", of: library)
        let google = child("Google", of: caches)
        let docs = child("Documents", of: home)
        let project = child("Projekt", of: docs)
        let hidden = child(".codex-test", of: home)
        XCTAssertTrue(model.isProtected(home))
        XCTAssertTrue(model.isProtected(library))
        XCTAssertTrue(model.isProtected(caches))
        XCTAssertTrue(model.isProtected(docs))
        XCTAssertFalse(model.isProtected(google))
        XCTAssertFalse(model.isProtected(project))
        XCTAssertFalse(model.isProtected(hidden))
    }
}
