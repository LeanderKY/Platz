import SwiftUI
import ServiceManagement

@main
struct PlatzApp: App {
    @State private var model = AppModel.shared
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("Platz", id: "main") {
            ContentView()
                .environment(model)
                .frame(minWidth: 960, minHeight: 640)
        }
        .defaultSize(width: 1220, height: 800)
        .commands {
            CommandGroup(after: .newItem) {
                Button("Neu scannen") { model.startScan() }
                    .keyboardShortcut("r")
            }
            CommandGroup(replacing: .help) {
                Link("Platz – Hilfe zur Suche", destination: URL(string: "https://support.apple.com/de-ch/guide/mac-help/welcome/mac")!)
            }
        }

        MenuBarExtra {
            MenuBarPanel()
                .environment(model)
        } label: {
            MenuBarLabel()
                .environment(model)
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated {
            AutoOrganizer.shared.restart()
            FreeSpaceTicker.shared.start()
            Snapshot.runIfRequested()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

/// Keeps the free-space number in the menu bar current.
@MainActor
final class FreeSpaceTicker {
    static let shared = FreeSpaceTicker()
    private var timer: Timer?
    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { _ in
            MainActor.assumeIsolated { AppModel.shared.volume = VolumeInfo.current() }
        }
    }
}

@MainActor
enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }
    static func set(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            AppModel.shared.showToast("Anmeldeobjekt ging nicht: \(error.localizedDescription)")
        }
    }
}
