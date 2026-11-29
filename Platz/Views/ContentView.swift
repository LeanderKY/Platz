import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            List(selection: $model.section) {
                Section {
                    ForEach([Pane.overview, .cleanup, .map, .files, .apps]) { s in
                        sidebarRow(s)
                    }
                }
                Section("Ordnung") {
                    ForEach([Pane.duplicates, .organize, .history]) { s in
                        sidebarRow(s)
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 210)
            .safeAreaInset(edge: .bottom) { SidebarFooter() }
        } detail: {
            ZStack(alignment: .bottom) {
                Group {
                    switch model.phase {
                    case .idle: WelcomeView()
                    case .scanning: ScanningView()
                    case .done: detail
                    }
                }
                .transition(.opacity)
                if let t = model.toast {
                    ToastView(text: t)
                        .padding(.bottom, 22)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.4, dampingFraction: 0.86), value: model.toast)
            .animation(.easeInOut(duration: 0.3), value: model.phase)
        }
        .onAppear {
            // Beim ersten Mal zuerst erklären, warum macOS gleich nach Zugriff fragt
            if model.phase == .idle && UserDefaults.standard.bool(forKey: "didScanOnce") { model.startScan() }
        }
    }

    @ViewBuilder
    private func sidebarRow(_ s: Pane) -> some View {
        HStack {
            Label(s.title, systemImage: s.symbol)
            Spacer()
            if s == .cleanup, model.phase == .done, model.reclaimable > 0 {
                Text(Fmt.gb(model.reclaimable))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .tag(s)
    }

    @ViewBuilder
    private var detail: some View {
        switch model.section {
        case .overview: OverviewView()
        case .cleanup: CleanupView()
        case .map: MapView()
        case .files: FilesView()
        case .apps: AppsView()
        case .duplicates: DuplicatesView()
        case .organize: OrganizeView()
        case .history: HistoryView()
        }
    }
}

struct SidebarFooter: View {
    @Environment(AppModel.self) private var model
    @State private var updater = Updater.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let v = updater.available {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Platz \(v) ist da", systemImage: "arrow.down.circle.fill").font(.callout.weight(.semibold))
                    if let p = updater.problem { Text(p).font(.caption).foregroundStyle(.red) }
                    Button(updater.working ? "Wird aktualisiert …" : "Jetzt aktualisieren") { updater.install() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(updater.working)
                }
                .padding(10)
                .background(Color.accentColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
                .padding(.bottom, 6)
            }
            HStack(alignment: .firstTextBaseline) {
                Text(Fmt.gb(model.volume.freeImportant))
                    .font(.headline.monospacedDigit())
                Text("frei").foregroundStyle(.secondary)
            }
            ProportionBar(fraction: 1 - model.volume.freeFraction, color: model.volume.freeFraction < 0.05 ? .orange : .accentColor)
            Text("von \(Fmt.gb(model.volume.total))")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(14)
    }
}

struct WelcomeView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        VStack(spacing: 22) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 96, height: 96)
            VStack(spacing: 8) {
                Text("Platz").font(.largeTitle.weight(.semibold))
                Text("Sieh in Sekunden, was deinen Mac füllt, und räum sicher auf.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 12) {
                point("lock.shield", "Alles bleibt auf deinem Mac", "Platz liest nur Grössen und Namen. Nichts wird hochgeladen.")
                point("hand.raised", "macOS fragt gleich nach Zugriff", "Für Schreibtisch, Dokumente und Downloads. Erlaube es, sonst fehlen diese Ordner in der Übersicht.")
                point("arrow.uturn.backward", "Nichts geht verloren", "Alles landet zuerst im Papierkorb und lässt sich unter Verlauf zurückholen.")
            }
            .frame(maxWidth: 440)
            .padding(.vertical, 6)
            Button("Mac scannen") {
                UserDefaults.standard.set(true, forKey: "didScanOnce")
                model.startScan()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func point(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol).font(.title3).foregroundStyle(.tint).frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct ScanningView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        VStack(spacing: 26) {
            VStack(spacing: 6) {
                Text(Fmt.gb(model.scannedBytes))
                    .font(.system(size: 56, weight: .semibold, design: .rounded).monospacedDigit())
                    .contentTransition(.numericText())
                    .animation(.snappy, value: model.scannedBytes / 100_000_000)
                Text("\(Fmt.count(model.scannedFiles)) Dateien angesehen")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            CapacityBar(volume: model.volume, kindBytes: model.kindBytes, unscanned: 0, height: 14, animate: false)
                .frame(maxWidth: 520)
                .animation(.easeOut(duration: 0.25), value: model.scannedBytes / 50_000_000)
            Text(Fmt.homeRelative(model.currentPath))
                .font(.caption.monospaced())
                .foregroundStyle(.tertiary)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: 520)
            ProgressView().controlSize(.small)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
