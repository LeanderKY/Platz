import SwiftUI

struct CleanupView: View {
    @Environment(AppModel.self) private var model
    @State private var selected: Set<ObjectIdentifier> = []
    @State private var expanded: Set<String> = []
    @State private var initialized = false

    var selectedNodes: [Node] {
        model.findings.flatMap(\.items).filter { selected.contains(ObjectIdentifier($0)) }
    }
    var selectedSize: Int64 { selectedNodes.reduce(0) { $0 + $1.size } }
    var onlySafeSelected: Bool {
        let safeIDs = Set(model.findings.filter { $0.safety == .safe }.flatMap(\.items).map(ObjectIdentifier.init))
        return !selected.isEmpty && selected.isSubset(of: safeIDs)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Bis zu \(Fmt.gb(model.reclaimable)) freimachen")
                        .font(.system(size: 30, weight: .semibold, design: .rounded))
                    Text("Platz sortiert nach Risiko: Grünes erstellt sich selbst neu, Oranges kurz ansehen, Blaues sind deine eigenen Dateien. Alles landet zuerst im Papierkorb und lässt sich unter Verlauf zurückholen.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach([Safety.safe, .check, .personal], id: \.self) { s in
                    let list = model.findings.filter { $0.safety == s }
                    if !list.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                SafetyBadge(safety: s)
                                Text(Fmt.gb(list.reduce(0) { $0 + $1.size }))
                                    .font(.callout.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            ForEach(list) { f in
                                FindingCard(finding: f, selected: $selected, expanded: binding(for: f.id))
                            }
                        }
                    }
                }
                if model.findings.isEmpty {
                    ContentUnavailableView("Alles sauber", systemImage: "checkmark.seal", description: Text("Platz hat nichts gefunden, das sicher wegkann."))
                }
            }
            .pageFrame()
            .padding(.bottom, 70)
        }
        .safeAreaInset(edge: .bottom) { actionBar }
        .navigationTitle("Aufräumen")
        .onAppear(perform: initSelection)
        .onChange(of: model.treeVersion) { _, _ in
            let live = Set(model.findings.flatMap(\.items).map(ObjectIdentifier.init))
            selected = selected.intersection(live)
        }
    }

    private func binding(for id: String) -> Binding<Bool> {
        Binding(get: { expanded.contains(id) }, set: { if $0 { expanded.insert(id) } else { expanded.remove(id) } })
    }

    private func initSelection() {
        guard !initialized else { return }
        initialized = true
        for f in model.findings { selected.formUnion(f.preselect) }
    }

    @ViewBuilder
    private var actionBar: some View {
        if !selected.isEmpty {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(selected.count) ausgewählt").font(.headline)
                    Text(Fmt.gb(selectedSize)).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Auswahl aufheben") { selected.removeAll() }
                if onlySafeSelected {
                    Button("Sofort löschen") { model.deletePermanently(selectedNodes); selected.removeAll() }
                        .help("Nur für Daten, die sich selbst neu erstellen. Der Platz ist sofort frei.")
                }
                Button {
                    model.trash(selectedNodes)
                    selected.removeAll()
                } label: {
                    Label("In den Papierkorb", systemImage: "trash")
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.delete, modifiers: .command)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 12)
            .background(.bar)
            .overlay(alignment: .top) { Divider() }
            .transition(.move(edge: .bottom))
        }
    }
}

struct FindingCard: View {
    @Environment(AppModel.self) private var model
    let finding: Finding
    @Binding var selected: Set<ObjectIdentifier>
    @Binding var expanded: Bool

    private var ids: [ObjectIdentifier] { finding.items.map(ObjectIdentifier.init) }
    private var allSelected: Bool { ids.allSatisfy(selected.contains) }
    private var someSelected: Bool { ids.contains(where: selected.contains) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 14) {
                Toggle(isOn: Binding(get: { allSelected }, set: { on in
                    if on { selected.formUnion(ids) } else { selected.subtract(ids) }
                })) { EmptyView() }
                .toggleStyle(.checkbox)
                .labelsHidden()
                .padding(.top, 3)
                Image(systemName: finding.symbol)
                    .font(.title3)
                    .foregroundStyle(.tint)
                    .frame(width: 26)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(finding.title).font(.headline)
                        Text("\(finding.items.count)").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Text(Fmt.gb(finding.size))
                            .font(.title3.weight(.semibold).monospacedDigit())
                    }
                    Text(finding.detail)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if someSelected && !allSelected {
                        Text("\(ids.filter(selected.contains).count) von \(ids.count) ausgewählt")
                            .font(.caption).foregroundStyle(.tint)
                    }
                }
                Button {
                    withAnimation(.snappy) { expanded.toggle() }
                } label: {
                    Image(systemName: "chevron.right")
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
            .padding(16)
            .contentShape(Rectangle())
            .onTapGesture { withAnimation(.snappy) { expanded.toggle() } }

            if expanded {
                Divider()
                VStack(spacing: 0) {
                    ForEach(finding.items.prefix(200)) { n in
                        ItemRow(node: n, note: finding.note(for: n), selected: $selected)
                        Divider().padding(.leading, 54)
                    }
                    if finding.items.count > 200 {
                        Text("… und \(finding.items.count - 200) weitere").font(.caption).foregroundStyle(.secondary).padding(10)
                    }
                }
                .transition(.opacity)
            }
        }
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.06)))
    }
}

struct ItemRow: View {
    @Environment(AppModel.self) private var model
    let node: Node
    let note: String?
    @Binding var selected: Set<ObjectIdentifier>

    var body: some View {
        HStack(spacing: 10) {
            Toggle(isOn: Binding(get: { selected.contains(ObjectIdentifier(node)) }, set: { on in
                if on { selected.insert(ObjectIdentifier(node)) } else { selected.remove(ObjectIdentifier(node)) }
            })) { EmptyView() }
            .toggleStyle(.checkbox)
            .labelsHidden()
            NodeIcon(node: node, size: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(node.displayName).lineLimit(1)
                Text(note ?? Fmt.homeRelative(node.parent?.path ?? ""))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            if let k = Knowledge.explain(node.path) {
                Image(systemName: "info.circle")
                    .foregroundStyle(.tertiary)
                    .help(k.text + "\n" + k.verdict)
            }
            Text(Fmt.bytes(node.size)).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
            Button { model.reveal([node]) } label: { Image(systemName: "magnifyingglass.circle") }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Im Finder zeigen")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 7)
        .contextMenu {
            Button("Im Finder zeigen") { model.reveal([node]) }
            Button("Auf der Karte zeigen") { model.mapFocus = node.isDirectory ? node : node.parent; model.section = .map }
            Divider()
            Button("In den Papierkorb") { model.trash([node]) }
        }
    }
}
