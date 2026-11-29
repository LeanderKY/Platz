import SwiftUI

struct DuplicatesView: View {
    @Environment(AppModel.self) private var model
    @State private var groups: [DuplicateGroup] = []
    @State private var running = false
    @State private var progress = 0.0
    @State private var currentName = ""
    @State private var searched = false
    @State private var marked: Set<ObjectIdentifier> = []
    @State private var minMB = 1.0

    var markedNodes: [Node] { groups.flatMap(\.files).filter { marked.contains(ObjectIdentifier($0)) } }
    var wasted: Int64 { groups.reduce(0) { $0 + $1.wasted } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Duplikate").font(.system(size: 30, weight: .semibold, design: .rounded))
                    Text("Findet eigene Dateien (Videos, Fotos, Musik, Dokumente, Archive) mit exakt gleichem Inhalt, egal wie sie heissen. Programme, Projekt-Bibliotheken und versteckte Ordner bleiben aussen vor. Vorgemerkt sind nur offensichtliche Kopien wie „Datei (1).zip“.")
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 14) {
                    Button(searched ? "Neu suchen" : "Duplikate suchen") { search() }
                        .buttonStyle(.borderedProminent)
                        .disabled(running)
                    Picker("Ab", selection: $minMB) {
                        Text("ab 100 KB").tag(0.1)
                        Text("ab 1 MB").tag(1.0)
                        Text("ab 10 MB").tag(10.0)
                        Text("ab 100 MB").tag(100.0)
                    }
                    .labelsHidden()
                    .frame(width: 130)
                    if running {
                        ProgressView(value: progress).frame(width: 200)
                        Text(currentName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                if searched && !running {
                    if groups.isEmpty {
                        ContentUnavailableView("Keine Duplikate", systemImage: "checkmark.seal", description: Text("Jede Datei gibt es nur einmal."))
                    } else {
                        Text("\(groups.count) Gruppen · \(Fmt.gb(wasted)) doppelt")
                            .font(.headline)
                        ForEach(groups) { g in GroupCard(group: g, marked: $marked) }
                    }
                }
            }
            .pageFrame()
            .padding(.bottom, 60)
        }
        .safeAreaInset(edge: .bottom) {
            if !marked.isEmpty {
                HStack {
                    Text("\(marked.count) Kopien markiert · \(Fmt.gb(markedNodes.reduce(0) { $0 + $1.size }))").font(.headline)
                    Spacer()
                    Button {
                        model.trash(markedNodes)
                        let gone = marked
                        groups = groups.compactMap { g in
                            var g = g
                            g.files.removeAll { gone.contains(ObjectIdentifier($0)) }
                            return g.files.count > 1 ? g : nil
                        }
                        marked.removeAll()
                    } label: { Label("Kopien in den Papierkorb", systemImage: "trash") }
                    .buttonStyle(.borderedProminent)
                }
                .padding(.horizontal, 22).padding(.vertical, 12)
                .background(.bar)
                .overlay(alignment: .top) { Divider() }
            }
        }
        .navigationTitle("Duplikate")
    }

    private func search() {
        guard let root = model.homeNode else { return }
        running = true
        progress = 0
        let min = Int64(minMB * 1_000_000)
        Task.detached(priority: .userInitiated) {
            let found = Duplicates.find(in: root, minSize: min, progress: { p, name in
                Task { @MainActor in progress = p; currentName = name }
            }, cancelled: { false })
            await MainActor.run {
                groups = found
                marked = []
                for g in found {
                    let keep = Duplicates.suggestedKeeper(g)
                    // Nur offensichtliche Kopien vormerken, den Rest entscheidest du selbst
                    for f in g.files where f !== keep && Duplicates.isObviousCopy(f, keeper: keep) { marked.insert(ObjectIdentifier(f)) }
                }
                running = false
                searched = true
            }
        }
    }
}

struct GroupCard: View {
    @Environment(AppModel.self) private var model
    let group: DuplicateGroup
    @Binding var marked: Set<ObjectIdentifier>

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                NodeIcon(node: group.files[0], size: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(group.files[0].name).font(.headline).lineLimit(1)
                    Text("\(group.files.count)× je \(Fmt.bytes(group.size))").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text("\(Fmt.bytes(group.wasted)) doppelt").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
            }
            .padding(14)
            Divider()
            ForEach(group.files) { f in
                let isMarked = marked.contains(ObjectIdentifier(f))
                HStack(spacing: 10) {
                    Button {
                        if isMarked { marked.remove(ObjectIdentifier(f)) } else { marked.insert(ObjectIdentifier(f)) }
                    } label: {
                        Image(systemName: isMarked ? "trash.circle.fill" : "checkmark.circle.fill")
                            .font(.title3)
                            .foregroundStyle(isMarked ? Color.red : Color.green)
                    }
                    .buttonStyle(.plain)
                    .help(isMarked ? "Wird gelöscht – antippen zum Behalten" : "Bleibt – antippen zum Löschen")
                    VStack(alignment: .leading, spacing: 1) {
                        Text(f.name).lineLimit(1)
                        Text(Fmt.homeRelative(f.parent?.path ?? "")).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    }
                    Spacer()
                    Text(isMarked ? "löschen" : "behalten").font(.caption.weight(.medium)).foregroundStyle(isMarked ? .red : .green)
                    Text(Fmt.date(f.modified)).font(.caption).foregroundStyle(.secondary).frame(width: 90, alignment: .trailing)
                    Button { model.reveal([f]) } label: { Image(systemName: "magnifyingglass.circle") }
                        .buttonStyle(.plain).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 14).padding(.vertical, 8)
            }
        }
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.06)))
    }
}
