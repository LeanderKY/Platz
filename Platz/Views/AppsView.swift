import SwiftUI

/// Programme mit allem, was sie in der Library anlegen – und sauber entfernen
struct AppsView: View {
    @Environment(AppModel.self) private var model
    @State private var expanded: Set<UUID> = []
    @State private var onlyUnused = false
    @State private var removing: AppFootprint?

    var list: [AppFootprint] {
        let cutoff = Date().addingTimeInterval(-90 * 86400)
        return model.apps.filter { !onlyUnused || ($0.lastUsed ?? .distantPast) < cutoff }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Programme").font(.system(size: 30, weight: .semibold, design: .rounded))
                    let hidden = model.apps.reduce(Int64(0)) { $0 + $1.dataSize }
                    Text("Was jedes Programm wirklich belegt: die App selbst und die Daten, die es versteckt in der Library ablegt – zusammen \(Fmt.gb(hidden)) versteckte Daten. Ganz entfernen legt beides in den Papierkorb.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack {
                    Toggle("Nur seit 3 Monaten nicht geöffnete", isOn: $onlyUnused).toggleStyle(.checkbox)
                    Spacer()
                    HStack(spacing: 14) {
                        legend(.blue, "App")
                        legend(.orange, "Daten in der Library")
                    }
                    .font(.caption)
                }
                let maxTotal = Double(list.first?.total ?? 1)
                VStack(spacing: 0) {
                    ForEach(list) { f in
                        row(f, maxTotal: maxTotal)
                        Divider().padding(.leading, 56)
                    }
                }
                .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                if !model.hasFullDiskAccess {
                    Label("Ohne Festplattenvollzugriff fehlen die Daten von App-Store-Apps (Container).", systemImage: "lock.shield")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .pageFrame()
        }
        .navigationTitle("Programme")
        .sheet(item: $removing) { f in RemoveAppSheet(footprint: f) }
    }

    private func legend(_ c: Color, _ t: String) -> some View {
        HStack(spacing: 5) { Circle().fill(c.gradient).frame(width: 8, height: 8); Text(t).foregroundStyle(.secondary) }
    }

    private func row(_ f: AppFootprint, maxTotal: Double) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.snappy) { if expanded.contains(f.id) { expanded.remove(f.id) } else { expanded.insert(f.id) } }
            } label: {
                HStack(spacing: 12) {
                    NodeIcon(node: f.app, size: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(f.name).lineLimit(1)
                        Text(f.lastUsed.map { "Zuletzt benutzt " + Fmt.age($0) } ?? "–")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(width: 220, alignment: .leading)
                    GeometryReader { g in
                        let w = g.size.width * CGFloat(Double(f.total) / maxTotal)
                        let appW = f.total > 0 ? w * CGFloat(Double(f.appSize) / Double(f.total)) : 0
                        HStack(spacing: 1) {
                            Capsule().fill(Color.blue.gradient).frame(width: max(2, appW))
                            if f.dataSize > 0 { Capsule().fill(Color.orange.gradient).frame(width: max(2, w - appW)) }
                            Spacer(minLength: 0)
                        }
                    }
                    .frame(height: 8)
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(Fmt.gb(f.total)).font(.callout.weight(.semibold).monospacedDigit())
                        if f.dataSize > 50_000_000 {
                            Text("+\(Fmt.gb(f.dataSize)) Daten").font(.caption.monospacedDigit()).foregroundStyle(.orange)
                        }
                    }
                    .frame(width: 100, alignment: .trailing)
                    Image(systemName: "chevron.right")
                        .rotationEffect(.degrees(expanded.contains(f.id) ? 90 : 0))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 14).padding(.vertical, 9)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if expanded.contains(f.id) {
                VStack(alignment: .leading, spacing: 6) {
                    folderLine(f.app, label: "Programm")
                    ForEach(f.data) { d in folderLine(d, label: (d.parent?.name ?? "")) }
                    HStack {
                        Button("Im Finder zeigen") { model.reveal([f.app] + f.data) }
                        Spacer()
                        if f.removable {
                            Button("Ganz entfernen…") { removing = f }
                        } else {
                            Text("Lässt sich hier nicht entfernen – über den Hersteller deinstallieren.").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.top, 4)
                }
                .padding(.leading, 56).padding(.trailing, 14).padding(.bottom, 12)
                .transition(.opacity)
            }
        }
    }

    private func folderLine(_ n: Node, label: String) -> some View {
        HStack(spacing: 8) {
            Text(label).font(.caption).foregroundStyle(.secondary).frame(width: 130, alignment: .leading)
            Text(Fmt.homeRelative(n.path)).font(.caption).lineLimit(1).truncationMode(.middle)
                .help(Knowledge.explain(n.path).map { $0.text + "\n" + $0.verdict } ?? "")
            Spacer()
            Text(Fmt.bytes(n.size)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
    }
}

struct RemoveAppSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let footprint: AppFootprint

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                NodeIcon(node: footprint.app, size: 44)
                VStack(alignment: .leading) {
                    Text("\(footprint.name) ganz entfernen?").font(.title2.weight(.semibold))
                    Text("\(Fmt.gb(footprint.total)) kommen in den Papierkorb.").foregroundStyle(.secondary)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                ForEach([footprint.app] + footprint.data) { n in
                    HStack {
                        Text(Fmt.homeRelative(n.path)).font(.callout).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Text(Fmt.bytes(n.size)).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(12)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
            Text("Einstellungen, Anmeldungen und Verläufe dieses Programms gehen mit. Aus dem Papierkorb oder unter Verlauf lässt sich alles zurückholen, solange er nicht geleert ist.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Abbrechen") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("In den Papierkorb") {
                    model.trash([footprint.app] + footprint.data)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
            }
        }
        .padding(24)
        .frame(width: 520)
    }
}
