// LoopFollow
// LoopFollowLABundle.swift

import SwiftUI
import WidgetKit

@main
struct LoopFollowLABundle: WidgetBundle {
    var body: some Widget {
        LoopFollowLiveActivityWidget()
        LoopFollowGlucoseWidget()
    }
}

// MARK: - Home screen / lock screen glucose widget

/// Static home screen and lock screen widget showing the latest glucose,
/// trend, delta, age and (medium) the last 3 hours. Data comes from
/// `HomeWidgetStore`, written by the app whenever a new reading arrives.
struct LoopFollowGlucoseWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: HomeWidgetStore.widgetKind, provider: GlucoseWidgetProvider()) { entry in
            GlucoseWidgetView(entry: entry)
        }
        .configurationDisplayName("Glucose")
        .description("Latest glucose, trend and the last 3 hours.")
        .supportedFamilies([
            .systemSmall,
            .systemMedium,
            .accessoryRectangular,
            .accessoryCircular,
            .accessoryInline,
        ])
    }
}

struct GlucoseWidgetEntry: TimelineEntry {
    let date: Date
    let data: HomeWidgetData?
    let lowMgdl: Double
    let highMgdl: Double

    /// Readings older than this are shown as stale.
    static let staleAfter: TimeInterval = 15 * 60

    var latestDate: Date? {
        data?.latest.map { Date(timeIntervalSince1970: $0.date) }
    }

    var isStale: Bool {
        guard let latestDate else { return true }
        return date.timeIntervalSince(latestDate) > Self.staleAfter
    }

    var minutesAgo: Int {
        guard let latestDate else { return 0 }
        return max(0, Int(date.timeIntervalSince(latestDate) / 60))
    }

    static var sample: GlucoseWidgetEntry {
        let now = Date().timeIntervalSince1970
        let values: [Double] = [
            142, 146, 150, 155, 158, 160, 161, 159, 154, 148, 141, 135,
            130, 126, 121, 118, 116, 115, 114, 113, 115, 118, 120, 121,
            122, 124, 125, 126, 127, 126, 125, 124, 122, 121, 120, 121,
        ]
        let readings = values.enumerated().map { i, v in
            HomeWidgetReading(date: now - Double(values.count - 1 - i) * 300, mgdl: v)
        }
        return GlucoseWidgetEntry(
            date: Date(),
            data: HomeWidgetData(readings: readings, trendCode: "Flat", deltaMgdl: 1, unit: "mgdl"),
            lowMgdl: 70,
            highMgdl: 180
        )
    }
}

struct GlucoseWidgetProvider: TimelineProvider {
    func placeholder(in _: Context) -> GlucoseWidgetEntry {
        .sample
    }

    func getSnapshot(in context: Context, completion: @escaping (GlucoseWidgetEntry) -> Void) {
        let entry = currentEntry(at: Date())
        completion(entry.data == nil && context.isPreview ? .sample : entry)
    }

    func getTimeline(in _: Context, completion: @escaping (Timeline<GlucoseWidgetEntry>) -> Void) {
        let now = Date()
        let first = currentEntry(at: now)
        guard let latestDate = first.latestDate else {
            completion(Timeline(entries: [first], policy: .after(now.addingTimeInterval(15 * 60))))
            return
        }

        // One entry per minute, aligned to the reading time so "min ago" ticks
        // over exactly, for the next 30 minutes.
        var entries = [first]
        let end = now.addingTimeInterval(30 * 60)
        var k = Int(now.timeIntervalSince(latestDate) / 60) + 1
        while true {
            let t = latestDate.addingTimeInterval(Double(max(k, 1)) * 60)
            if t > end { break }
            if t > now {
                entries.append(GlucoseWidgetEntry(
                    date: t,
                    data: first.data,
                    lowMgdl: first.lowMgdl,
                    highMgdl: first.highMgdl
                ))
            }
            k += 1
        }
        completion(Timeline(entries: entries, policy: .atEnd))
    }

    private func currentEntry(at date: Date) -> GlucoseWidgetEntry {
        let t = LAAppGroupSettings.thresholdsMgdl()
        return GlucoseWidgetEntry(date: date, data: HomeWidgetStore.load(), lowMgdl: t.low, highMgdl: t.high)
    }
}

// MARK: - Formatting

private enum HWFormat {
    private static let mgdlFormatter: NumberFormatter = {
        let nf = NumberFormatter()
        nf.numberStyle = .decimal
        nf.maximumFractionDigits = 0
        nf.locale = .current
        return nf
    }()

    private static let mmolFormatter: NumberFormatter = {
        let nf = NumberFormatter()
        nf.numberStyle = .decimal
        nf.minimumFractionDigits = 1
        nf.maximumFractionDigits = 1
        nf.locale = .current
        return nf
    }()

    static func unit(_ data: HomeWidgetData) -> GlucoseSnapshot.Unit {
        GlucoseSnapshot.Unit(rawValue: data.unit) ?? .mgdl
    }

    static func glucose(_ mgdl: Double, unit: GlucoseSnapshot.Unit) -> String {
        switch unit {
        case .mgdl:
            return mgdlFormatter.string(from: NSNumber(value: round(mgdl))) ?? "\(Int(round(mgdl)))"
        case .mmol:
            let mmol = GlucoseConversion.toMmol(mgdl)
            return mmolFormatter.string(from: NSNumber(value: mmol)) ?? String(format: "%.1f", mmol)
        }
    }

    static func delta(_ mgdl: Double, unit: GlucoseSnapshot.Unit) -> String {
        switch unit {
        case .mgdl:
            let v = Int(round(mgdl))
            if v == 0 { return "+0" }
            return v > 0 ? "+\(v)" : "\(v)"
        case .mmol:
            let mmol = GlucoseConversion.toMmol(mgdl)
            let d = abs(mmol) < 0.05 ? 0.0 : mmol
            let formatted = mmolFormatter.string(from: NSNumber(value: abs(d))) ?? String(format: "%.1f", abs(d))
            return d < 0 ? "-\(formatted)" : "+\(formatted)"
        }
    }

    static func arrow(_ code: String?) -> String {
        switch GlucoseSnapshot.Trend(code: code) {
        case .upFast: "↑↑"
        case .up: "↑"
        case .upSlight: "↗"
        case .flat: "→"
        case .downSlight: "↘"
        case .down: "↓"
        case .downFast: "↓↓"
        case .unknown: ""
        }
    }

    static func age(_ entry: GlucoseWidgetEntry) -> String {
        let m = entry.minutesAgo
        if m < 1 { return "Now" }
        if m < 60 { return "\(m) min ago" }
        return "\(m / 60) h \(m % 60) min ago"
    }

    static func shortAge(_ entry: GlucoseWidgetEntry) -> String {
        let m = entry.minutesAgo
        return m < 60 ? "\(m)m" : "\(m / 60)h"
    }

    static func color(_ mgdl: Double, entry: GlucoseWidgetEntry) -> Color {
        if entry.isStale { return .gray }
        if mgdl <= entry.lowMgdl { return Color(uiColor: .systemRed) }
        if mgdl >= entry.highMgdl { return Color(uiColor: .systemOrange) }
        return Color(uiColor: .systemGreen)
    }
}

// MARK: - Views

struct GlucoseWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: GlucoseWidgetEntry

    var body: some View {
        switch family {
        case .accessoryCircular:
            GlucoseCircularView(entry: entry)
                .containerBackground(for: .widget) { AccessoryWidgetBackground() }
        case .accessoryRectangular:
            GlucoseRectangularView(entry: entry)
                .containerBackground(for: .widget) { Color.clear }
        case .accessoryInline:
            GlucoseInlineView(entry: entry)
                .containerBackground(for: .widget) { Color.clear }
        case .systemMedium:
            HStack(spacing: 12) {
                GlucoseSummaryView(entry: entry)
                    .frame(maxWidth: 130, alignment: .leading)
                GlucoseGraphView(entry: entry)
            }
            .containerBackground(.fill.tertiary, for: .widget)
        default:
            GlucoseSummaryView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
    }
}

/// Small widget content (also the left half of the medium widget).
private struct GlucoseSummaryView: View {
    let entry: GlucoseWidgetEntry

    var body: some View {
        if let data = entry.data, let latest = data.latest {
            let unit = HWFormat.unit(data)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(verbatim: HWFormat.glucose(latest.mgdl, unit: unit))
                        .font(.system(size: 44, weight: .semibold, design: .rounded))
                        .strikethrough(entry.isStale)
                    if !entry.isStale {
                        Text(verbatim: HWFormat.arrow(data.trendCode))
                            .font(.system(size: 26, weight: .semibold, design: .rounded))
                    }
                }
                .foregroundStyle(HWFormat.color(latest.mgdl, entry: entry))
                .lineLimit(1)
                .minimumScaleFactor(0.5)

                if !entry.isStale {
                    Text(verbatim: "\(HWFormat.delta(data.deltaMgdl, unit: unit)) \(unit.displayName)")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }

                Spacer(minLength: 0)

                if entry.isStale {
                    Text("No recent data")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                Text(verbatim: HWFormat.age(entry))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: "---")
                    .font(.system(size: 44, weight: .semibold, design: .rounded))
                    .foregroundStyle(.gray)
                Spacer(minLength: 0)
                Text("No recent data")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text("Open LoopFollow")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

/// Dot graph of the last 3 hours with the low/high lines.
private struct GlucoseGraphView: View {
    let entry: GlucoseWidgetEntry

    var body: some View {
        let readings = entry.data?.readings ?? []
        let window: TimeInterval = 3 * 60 * 60
        let xEnd = max(entry.date.timeIntervalSince1970, readings.last?.date ?? 0)
        let xStart = xEnd - window
        let shown = readings.filter { $0.date >= xStart }
        let values = shown.map(\.mgdl)
        let yMin = min(40, (values.min() ?? 40) - 10, entry.lowMgdl - 20)
        let yMax = max(250, (values.max() ?? 250) + 10, entry.highMgdl + 20)

        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let x: (TimeInterval) -> CGFloat = { CGFloat(($0 - xStart) / window) * w }
            let y: (Double) -> CGFloat = { h - CGFloat(($0 - yMin) / (yMax - yMin)) * h }

            ZStack(alignment: .topLeading) {
                ForEach([entry.lowMgdl, entry.highMgdl], id: \.self) { line in
                    Path { p in
                        p.move(to: CGPoint(x: 0, y: y(line)))
                        p.addLine(to: CGPoint(x: w, y: y(line)))
                    }
                    .stroke(Color.secondary.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                }
                ForEach(shown.indices, id: \.self) { i in
                    let r = shown[i]
                    Circle()
                        .fill(HWFormat.color(r.mgdl, entry: entry))
                        .frame(width: 4.5, height: 4.5)
                        .position(x: x(r.date), y: y(r.mgdl))
                }
            }
        }
        .padding(.vertical, 4)
    }
}

private struct GlucoseRectangularView: View {
    let entry: GlucoseWidgetEntry

    var body: some View {
        if let data = entry.data, let latest = data.latest {
            let unit = HWFormat.unit(data)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(verbatim: HWFormat.glucose(latest.mgdl, unit: unit))
                        .font(.system(size: 28, weight: .semibold, design: .rounded))
                        .strikethrough(entry.isStale)
                    if !entry.isStale {
                        Text(verbatim: HWFormat.arrow(data.trendCode))
                            .font(.system(size: 20, weight: .semibold, design: .rounded))
                        Text(verbatim: HWFormat.delta(data.deltaMgdl, unit: unit))
                            .font(.system(size: 16, weight: .medium, design: .rounded))
                    }
                }
                .widgetAccentable()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                Text(verbatim: entry.isStale ? "No recent data · \(HWFormat.shortAge(entry))" : HWFormat.age(entry))
                    .font(.caption)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            Text("No recent data")
        }
    }
}

private struct GlucoseCircularView: View {
    let entry: GlucoseWidgetEntry

    var body: some View {
        if let data = entry.data, let latest = data.latest {
            let unit = HWFormat.unit(data)
            VStack(spacing: 0) {
                Text(verbatim: HWFormat.glucose(latest.mgdl, unit: unit))
                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                    .strikethrough(entry.isStale)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .widgetAccentable()
                Text(verbatim: entry.isStale ? HWFormat.shortAge(entry) : HWFormat.arrow(data.trendCode))
                    .font(.system(size: 12, weight: .semibold))
            }
        } else {
            Text(verbatim: "--")
        }
    }
}

private struct GlucoseInlineView: View {
    let entry: GlucoseWidgetEntry

    var body: some View {
        if let data = entry.data, let latest = data.latest {
            let unit = HWFormat.unit(data)
            if entry.isStale {
                Text(verbatim: "\(HWFormat.glucose(latest.mgdl, unit: unit)) · no data \(HWFormat.shortAge(entry))")
            } else {
                Text(verbatim: "\(HWFormat.glucose(latest.mgdl, unit: unit)) \(HWFormat.arrow(data.trendCode)) \(HWFormat.delta(data.deltaMgdl, unit: unit)) · \(HWFormat.shortAge(entry))")
            }
        } else {
            Text("No recent data")
        }
    }
}
