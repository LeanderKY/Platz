import SwiftUI
import WidgetKit

/// Freier Speicher auf dem Schreibtisch – rechnet selbst, Platz muss nicht laufen
struct DiskEntry: TimelineEntry {
    let date: Date
    let free: Int64
    let total: Int64
    var usedFraction: Double { total > 0 ? 1 - Double(free) / Double(total) : 0 }
}

struct DiskProvider: TimelineProvider {
    func placeholder(in context: Context) -> DiskEntry { DiskEntry(date: .now, free: 42_000_000_000, total: 494_000_000_000) }
    func getSnapshot(in context: Context, completion: @escaping (DiskEntry) -> Void) { completion(Self.current()) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<DiskEntry>) -> Void) {
        completion(Timeline(entries: [Self.current()], policy: .after(.now.addingTimeInterval(15 * 60))))
    }

    static func current() -> DiskEntry {
        let r = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey])
        return DiskEntry(date: .now, free: r?.volumeAvailableCapacityForImportantUsage ?? 0, total: Int64(r?.volumeTotalCapacity ?? 0))
    }
}

private func gb(_ b: Int64) -> String {
    let g = Double(b) / 1e9
    return (g >= 10 ? String(format: "%.0f", g) : String(format: "%.1f", g)).replacingOccurrences(of: ".", with: ",") + " GB"
}

struct DiskWidgetView: View {
    let entry: DiskEntry
    /// Für Vorschauen, sonst die echte Widget-Grösse
    var forced: WidgetFamily? = nil
    @Environment(\.widgetFamily) private var envFamily
    private var family: WidgetFamily { forced ?? envFamily }

    private var tint: Color {
        let freeFraction = 1 - entry.usedFraction
        return freeFraction < 0.03 ? .red : freeFraction < 0.08 ? .orange : .accentColor
    }

    var body: some View {
        switch family {
        case .systemMedium:
            HStack(spacing: 18) {
                ring.frame(width: 96, height: 96)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Macintosh HD").font(.caption).foregroundStyle(.secondary)
                    Text("\(gb(entry.free)) frei").font(.title2.weight(.semibold)).monospacedDigit()
                    Text("von \(gb(entry.total))").font(.caption).foregroundStyle(.secondary)
                    if 1 - entry.usedFraction < 0.08 {
                        Label("Fast voll – in Platz aufräumen", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption.weight(.medium)).foregroundStyle(tint)
                    }
                }
                Spacer(minLength: 0)
            }
        default:
            VStack(spacing: 8) {
                ring.frame(width: 84, height: 84)
                Text("von \(gb(entry.total))").font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    private var ring: some View {
        ZStack {
            Circle().stroke(Color.primary.opacity(0.1), lineWidth: 9)
            Circle().trim(from: 0, to: entry.usedFraction)
                .stroke(tint.gradient, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Text(gb(entry.free)).font(.system(.headline, design: .rounded).weight(.bold)).monospacedDigit().minimumScaleFactor(0.6)
                Text("frei").font(.caption2).foregroundStyle(.secondary)
            }
            .padding(10)
        }
    }
}

@main
struct PlatzWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "disk", provider: DiskProvider()) { e in
            DiskWidgetView(entry: e)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Freier Speicher")
        .description("Wie viel Platz dein Mac noch hat.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
