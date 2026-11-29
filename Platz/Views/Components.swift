import SwiftUI

/// The whole disk as one bar: categories, unseen system data, free space.
struct CapacityBar: View {
    let volume: VolumeInfo
    let kindBytes: [Int64]
    let unscanned: Int64
    var height: CGFloat = 22
    var animate = true
    @State private var appeared = false

    var body: some View {
        GeometryReader { geo in
            let total = max(1, Double(volume.total))
            HStack(spacing: 1.5) {
                ForEach(Kind.allCases) { k in
                    let b = Double(kindBytes.indices.contains(k.rawValue) ? kindBytes[k.rawValue] : 0)
                    if b / total > 0.002 {
                        Rectangle()
                            .fill(k.color.gradient)
                            .frame(width: max(2, geo.size.width * b / total * (appeared ? 1 : 0)))
                            .help("\(k.title): \(Fmt.gb(Int64(b)))")
                    }
                }
                if Double(unscanned) / total > 0.002 {
                    Rectangle()
                        .fill(Color.secondary.opacity(0.35))
                        .frame(width: geo.size.width * Double(unscanned) / total * (appeared ? 1 : 0))
                        .help("System & geschützte Daten: \(Fmt.gb(unscanned))")
                }
                Spacer(minLength: 0)
            }
            .frame(width: geo.size.width, height: height, alignment: .leading)
            .background(Color.primary.opacity(0.06))
            .clipShape(RoundedRectangle(cornerRadius: height * 0.32, style: .continuous))
        }
        .frame(height: height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Speicher: \(Fmt.gb(volume.freeImportant)) frei von \(Fmt.gb(volume.total))")
        .accessibilityValue(Kind.allCases.filter { kindBytes.indices.contains($0.rawValue) && kindBytes[$0.rawValue] > 1_000_000_000 }
            .map { "\($0.title) \(Fmt.gb(kindBytes[$0.rawValue]))" }.joined(separator: ", "))
        .onAppear {
            if animate {
                withAnimation(.spring(response: 0.9, dampingFraction: 0.85).delay(0.1)) { appeared = true }
            } else { appeared = true }
        }
    }
}

struct SafetyBadge: View {
    let safety: Safety
    var body: some View {
        Label(safety.label, systemImage: safety.symbol)
            .font(.caption.weight(.medium))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.14), in: Capsule())
            .foregroundStyle(color)
    }
    var color: Color {
        switch safety {
        case .safe: .green
        case .check: .orange
        case .personal: .blue
        }
    }
}

struct Card<Content: View>: View {
    var padding: CGFloat = 18
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.06)))
    }
}

struct ToastView: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.callout.weight(.medium))
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08)))
            .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
    }
}

/// Small icon for a node (real Finder icon when cheap enough).
struct NodeIcon: View {
    let node: Node
    var size: CGFloat = 18
    var body: some View {
        Image(nsImage: IconCache.icon(for: node))
            .resizable()
            .frame(width: size, height: size)
    }
}

@MainActor
enum IconCache {
    private static var cache: [String: NSImage] = [:]
    static func icon(for node: Node) -> NSImage {
        let key: String
        if node.isPackage || node.parent?.name == "/Applications" { key = node.path }
        else if node.isDirectory { key = "/folder" }
        else { key = "." + node.ext }
        if let i = cache[key] { return i }
        let img: NSImage
        if key == "/folder" {
            img = NSWorkspace.shared.icon(for: .folder)
        } else if key.hasPrefix(".") {
            img = NSWorkspace.shared.icon(for: .init(filenameExtension: node.ext) ?? .data)
        } else {
            img = NSWorkspace.shared.icon(forFile: node.path)
        }
        cache[key] = img
        return img
    }
}

struct SectionHeader: View {
    let title: String
    var subtitle: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.title3.weight(.semibold))
            if let subtitle { Text(subtitle).font(.callout).foregroundStyle(.secondary) }
        }
    }
}

/// Thin proportional bar used in lists.
struct ProportionBar: View {
    let fraction: Double
    let color: Color
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.06))
                Capsule().fill(color.gradient).frame(width: max(3, g.size.width * min(1, fraction)))
            }
        }
        .frame(height: 6)
    }
}

extension View {
    func pageFrame() -> some View {
        self.frame(maxWidth: 1040, alignment: .leading)
            .padding(.horizontal, 28)
            .padding(.vertical, 24)
            .frame(maxWidth: .infinity)
    }
}
