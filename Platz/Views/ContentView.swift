import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            List(selection: $model.section) {
                Section {
                    ForEach([Pane.overview, .cleanup, .map, .files]) { s in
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
            if model.phase == .idle { model.startScan() }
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
        case .duplicates: DuplicatesView()
        case .organize: OrganizeView()
        case .history: HistoryView()
        }
    }
}

struct SidebarFooter: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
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
        VStack(spacing: 18) {
            Image(systemName: "internaldrive")
                .font(.system(size: 54, weight: .light))
                .foregroundStyle(.tint)
            Text("Platz").font(.largeTitle.weight(.semibold))
            Text("Sieh in Sekunden, was deinen Mac füllt, und räum sicher auf.")
                .foregroundStyle(.secondary)
            Button("Mac scannen") { model.startScan() }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
