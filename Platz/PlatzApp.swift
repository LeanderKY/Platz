import SwiftUI
import ServiceManagement
import UserNotifications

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
            CommandMenu("Gehe zu") {
                ForEach(Array(Pane.allCases.enumerated()), id: \.element) { i, pane in
                    Button(pane.title) { model.section = pane }
                        .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: .command)
                        .disabled(model.phase != .done)
                }
            }
            CommandGroup(replacing: .help) {
                Link("Platz-Webseite", destination: URL(string: "https://leanderky.github.io/Platz/")!)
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
            let env = ProcessInfo.processInfo.environment
            if env["PLATZ_SNAPSHOT"] == nil && env["XCTestConfigurationFilePath"] == nil {
                FreeSpaceTicker.shared.start()
                Updater.shared.start()
            }
            Snapshot.runIfRequested()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

/// Keeps the free-space number in the menu bar current and warns when the disk runs full.
@MainActor
final class FreeSpaceTicker: NSObject, UNUserNotificationCenterDelegate {
    static let shared = FreeSpaceTicker()
    private var timer: Timer?
    /// Unter dieser Grenze meldet sich Platz (höchstens alle 3 Stunden).
    static let warnBelow: Int64 = 8_000_000_000
    private let launched = Date()

    func start() {
        UNUserNotificationCenter.current().delegate = self
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { _ in
            MainActor.assumeIsolated { FreeSpaceTicker.shared.tick() }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { FreeSpaceTicker.shared.tick() }
    }

    private func tick() {
        let model = AppModel.shared
        model.volume = VolumeInfo.current()
        // Alle 6 Stunden still neu scannen, damit "Was ist gewachsen?" und die Prognose von selbst entstehen
        if UserDefaults.standard.bool(forKey: "didScanOnce"), model.phase != .scanning,
           Date().timeIntervalSince(model.lastScan ?? launched) > 6 * 3600 || (model.lastScan == nil && Date().timeIntervalSince(launched) > 120) {
            model.startScan(quiet: true)
        }
        guard UserDefaults.standard.object(forKey: "lowSpaceWarning") as? Bool ?? true else { return }
        let free = model.volume.freeImportant
        guard free > 0, free < Self.warnBelow else { return }
        let last = UserDefaults.standard.double(forKey: "lastLowSpaceWarning")
        guard Date().timeIntervalSince1970 - last > 3 * 3600 else { return }
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "lastLowSpaceWarning")
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { ok, _ in
            guard ok else { return }
            Task { @MainActor in
                let content = UNMutableNotificationContent()
                content.title = "Nur noch \(Fmt.gb(free)) frei"
                content.body = model.reclaimableSafe > 0
                    ? "\(Fmt.gb(model.reclaimableSafe)) lassen sich ohne Risiko freimachen. Antippen zum Aufräumen."
                    : "Antippen, um zu sehen, was den Mac füllt."
                content.sound = .default
                try? await center.add(UNNotificationRequest(identifier: "lowspace", content: content, trigger: nil))
            }
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        await MainActor.run {
            AppModel.shared.section = .cleanup
            NSApp.activate(ignoringOtherApps: true)
            for w in NSApp.windows where w.identifier?.rawValue.contains("main") ?? false { w.makeKeyAndOrderFront(nil) }
            if AppModel.shared.phase == .idle { AppModel.shared.startScan() }
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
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
