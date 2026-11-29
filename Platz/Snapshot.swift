import AppKit
import SwiftUI

/// Debug aid: PLATZ_SNAPSHOT=/dir renders every pane of the main window to PNGs, then quits.
@MainActor
enum Snapshot {
    static func runIfRequested() {
        guard let dir = ProcessInfo.processInfo.environment["PLATZ_SNAPSHOT"] else { return }
        let panes = (ProcessInfo.processInfo.environment["PLATZ_PANES"] ?? "overview,cleanup,map,files,duplicates,organize,history")
            .split(separator: ",").compactMap { Pane(rawValue: String($0)) }
        if ProcessInfo.processInfo.environment["PLATZ_APPEARANCE"] == "light" { NSApp.appearance = NSAppearance(named: .aqua) }
        Task { @MainActor in
            if ProcessInfo.processInfo.environment["PLATZ_WELCOME"] != nil {
                try? await Task.sleep(for: .milliseconds(1500))
                capture(to: dir + "/welcome.png")
                NSApp.terminate(nil)
                return
            }
            if let r = ProcessInfo.processInfo.environment["PLATZ_ROOT"] { AppModel.shared.customRoot = URL(fileURLWithPath: r) }
            if AppModel.shared.phase == .idle { AppModel.shared.startScan() }
            while AppModel.shared.phase != .done { try? await Task.sleep(for: .milliseconds(200)) }
            for p in panes {
                AppModel.shared.section = p
                try? await Task.sleep(for: .milliseconds(1800))
                capture(to: dir + "/\(p.rawValue).png")
            }
            NSApp.terminate(nil)
        }
    }

    static func capture(to path: String) {
        guard let window = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil && $0.frame.width > 500 }),
              let view = window.contentView?.superview ?? window.contentView else { return }
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
