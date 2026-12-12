// LoopFollow
// LoopFollowLABundle.swift

import Charts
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
        .description("Latest glucose, trend and the last 6 hours.")
        .supportedFamilies([
            .systemSmall,
            .systemMedium,
            .systemLarge,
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

    /// A reading this old (or none) makes the widget fetch on its own before drawing.
    static let fetchWhenOlderThan: TimeInterval = 5 * 60

    func getTimeline(in _: Context, completion: @escaping (Timeline<GlucoseWidgetEntry>) -> Void) {
        let saved = currentEntry(at: Date())
        let age = saved.latestDate.map { Date().timeIntervalSince($0) } ?? .infinity
        guard age > Self.fetchWhenOlderThan, let source = HomeWidgetSource.load() else {
            completion(timeline(from: saved))
            return
        }
        // The app may be suspended and iOS limits how often it can redraw the
        // widget, so the widget fetches the newest readings itself.
        Task {
            _ = await HomeWidgetFetcher.fetch(source, unit: saved.data?.unit ?? "mgdl")
            completion(timeline(from: currentEntry(at: Date())))
        }
    }

    private func timeline(from first: GlucoseWidgetEntry) -> Timeline<GlucoseWidgetEntry> {
        let now = first.date
        guard let latestDate = first.latestDate else {
            return Timeline(entries: [first], policy: .after(now.addingTimeInterval(5 * 60)))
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
        // Ask to be woken just after the next reading is due (every 5 min);
        // iOS decides the real time within the widget's daily budget.
        let nextReading = latestDate.addingTimeInterval(5 * 60 + 30)
        return Timeline(entries: entries, policy: .after(max(nextReading, now.addingTimeInterval(5 * 60))))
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

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.timeStyle = .short
        f.dateStyle = .none
        return f
    }()

    static func time(_ date: Date) -> String {
        timeFormatter.string(from: date)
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
        case .systemMedium, .systemLarge:
            // Same layout as Loop's lock screen Live Activity: chart on top,
            // bottom row with current BG, delta and update time.
            VStack(spacing: 6) {
                GlucoseChartView(entry: entry)
                GlucoseBottomRowView(entry: entry)
                    .frame(height: family == .systemLarge ? 56 : 44)
            }
            .containerBackground(.fill.tertiary, for: .widget)
        case .systemSmall:
            // Tim 2026-12-11: the small widget shows the graph too: BG on top, last 3 hours below.
            VStack(alignment: .leading, spacing: 4) {
                GlucoseSmallHeaderView(entry: entry)
                GlucoseChartView(entry: entry, compact: true)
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

/// Glucose chart modeled on Loop's Live Activity chart (Loop Widget Extension/
/// Live Activity/ChartView.swift): Swift Charts dots (symbol size 10) colored
/// green / orange / red, the target range as a shaded band, a light cyan plot
/// background, leading y-axis labels, hourly x-axis labels and faint dashed grid
/// lines. Loop's history-only mode shows 6 hours; LoopFollow has no prediction.
private struct GlucoseChartView: View {
    let entry: GlucoseWidgetEntry
    /// Small widget: 3 hours, no x-axis labels.
    var compact: Bool = false

    private var historyWindow: TimeInterval { (compact ? 3 : 6) * 60 * 60 }

    private struct Point: Identifiable {
        let id: Int
        let x: Date
        let y: Double
        let color: String
    }

    var body: some View {
        let data = entry.data
        let unit = data.map(HWFormat.unit) ?? .mgdl
        let toDisplay: (Double) -> Double = { unit == .mmol ? GlucoseConversion.toMmol($0) : $0 }
        let latest = data?.latest.map { Date(timeIntervalSince1970: $0.date) } ?? entry.date
        let start = LoopChartAxis.adjustedStart(latest.addingTimeInterval(-historyWindow))
        let end = LoopChartAxis.adjustedEnd(latest)
        let readings = (data?.readings ?? []).filter { $0.date >= start.timeIntervalSince1970 }
        let points: [Point] = readings.enumerated().map { i, r in
            let color: String
            if entry.isStale {
                color = "Stale"
            } else if r.mgdl < entry.lowMgdl {
                color = "Low"
            } else if r.mgdl > entry.highMgdl {
                color = "High"
            } else {
                color = "Good"
            }
            return Point(id: i, x: Date(timeIntervalSince1970: r.date), y: toDisplay(r.mgdl), color: color)
        }
        let low = toDisplay(entry.lowMgdl)
        let high = toDisplay(entry.highMgdl)
        let marks = LoopChartAxis.yAxisMarks(points: points.map(\.y) + [low, high], isMmol: unit == .mmol)

        Chart {
            RectangleMark(
                xStart: .value("Start", start),
                xEnd: .value("End", end),
                yStart: .value("Glucose range", low),
                yEnd: .value("Glucose range", high)
            )
            .foregroundStyle(.primary)
            .opacity(0.3)

            ForEach(points) { item in
                PointMark(
                    x: .value("Date", item.x),
                    y: .value("Glucose level", item.y)
                )
                .symbolSize(compact ? 6 : 10)
                .foregroundStyle(by: .value("Color", item.color))
            }
        }
        .chartForegroundStyleScale([
            "Good": Color.green,
            "High": Color.orange,
            "Low": Color.red,
            "Stale": Color.gray,
        ])
        .chartPlotStyle { plotContent in
            plotContent.background(.cyan.opacity(0.15))
        }
        .chartLegend(.hidden)
        .chartXScale(domain: start ... end)
        .chartYScale(domain: (marks.first ?? 0) ... (marks.last ?? 400))
        .chartYAxis {
            AxisMarks(position: .leading) { _ in
                AxisValueLabel().foregroundStyle(Color.primary)
                AxisGridLine(stroke: .init(lineWidth: 0.1, dash: [2, 3]))
                    .foregroundStyle(Color.primary)
            }
        }
        .chartXAxis {
            AxisMarks(position: .automatic, values: .stride(by: .hour)) { _ in
                AxisValueLabel(format: .dateTime.hour(.twoDigits(amPM: .narrow)), anchor: .top)
                    .foregroundStyle(Color.primary)
                AxisGridLine(stroke: .init(lineWidth: 0.1, dash: [2, 3]))
                    .foregroundStyle(Color.primary)
            }
        }
        .chartXAxis(compact ? .hidden : .automatic)
        .font(compact ? .system(size: 9) : nil)
    }
}

/// Small widget top line: BG with arrow, then delta and age.
private struct GlucoseSmallHeaderView: View {
    let entry: GlucoseWidgetEntry

    var body: some View {
        if let data = entry.data, let latest = data.latest {
            let unit = HWFormat.unit(data)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(verbatim: HWFormat.glucose(latest.mgdl, unit: unit))
                        .font(.system(size: 30, weight: .semibold, design: .rounded))
                        .strikethrough(entry.isStale)
                    if !entry.isStale {
                        Text(verbatim: HWFormat.arrow(data.trendCode))
                            .font(.system(size: 18, weight: .semibold, design: .rounded))
                    }
                }
                .foregroundStyle(HWFormat.color(latest.mgdl, entry: entry))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                Text(verbatim: entry.isStale ? "No recent data · \(HWFormat.age(entry))"
                                             : "\(HWFormat.delta(data.deltaMgdl, unit: unit)) · \(HWFormat.age(entry))")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
        } else {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: "---")
                    .font(.system(size: 30, weight: .semibold, design: .rounded))
                    .foregroundStyle(.gray)
                Text("Open LoopFollow")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// Bottom row like Loop's Live Activity: current BG with arrow, delta, updated time.
private struct GlucoseBottomRowView: View {
    let entry: GlucoseWidgetEntry

    var body: some View {
        if let data = entry.data, let latest = data.latest {
            let unit = HWFormat.unit(data)
            HStack {
                Spacer()
                Text(verbatim: HWFormat.glucose(latest.mgdl, unit: unit) + (entry.isStale ? "" : HWFormat.arrow(data.trendCode)))
                    .font(.title)
                    .fontWeight(.heavy)
                    .foregroundStyle(HWFormat.color(latest.mgdl, entry: entry))
                    .strikethrough(entry.isStale)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Spacer()
                Divider().background(.secondary)
                Spacer()
                item(
                    value: entry.isStale ? "--" : "\(HWFormat.delta(data.deltaMgdl, unit: unit))",
                    title: unit.displayName
                )
                Spacer()
                Divider().background(.secondary)
                Spacer()
                item(
                    value: HWFormat.time(Date(timeIntervalSince1970: latest.date)),
                    title: entry.isStale ? "No recent data" : HWFormat.age(entry)
                )
                Spacer()
            }
        } else {
            Text("No recent data")
                .font(.headline)
                .foregroundStyle(.secondary)
        }
    }

    private func item(value: String, title: String) -> some View {
        VStack(alignment: .center) {
            Text(verbatim: value)
                .font(.headline)
                .fontWeight(.heavy)
                .foregroundStyle(entry.isStale ? Color.gray : Color.primary)
                .lineLimit(1)
            Text(verbatim: title)
                .font(.caption2)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }
}

/// Ported from Loop's ChartAxisGenerator.getYAxis and LiveActivityManager's
/// half-hour chart edge adjustments.
private enum LoopChartAxis {
    static func yAxisMarks(points: [Double], isMmol: Bool) -> [Double] {
        // Loop always includes its default display bound of 100...175 mg/dL.
        let bound = isMmol ? [GlucoseConversion.toMmol(100), GlucoseConversion.toMmol(175)] : [100.0, 175.0]
        let sorted = (points + bound).sorted()
        guard let first = sorted.first, let lastPar = sorted.last else { return [] }
        let maxSegmentCount = 4.0
        let minSegmentCount = 2.0
        let multiple: Double = isMmol ? 1 : 25
        let last = abs(lastPar - first) < Double.ulpOfOne ? lastPar + 1 : lastPar
        let firstValue = first - first.truncatingRemainder(dividingBy: multiple)
        let remainder = last.truncatingRemainder(dividingBy: multiple)
        let lastValue = remainder == 0 ? last : last + (multiple - remainder)
        let distance = lastValue - firstValue
        var currentMultiple = multiple
        var segmentCount = distance / currentMultiple
        while segmentCount > maxSegmentCount {
            currentMultiple += multiple
            segmentCount = distance / currentMultiple
        }
        segmentCount = max(ceil(segmentCount), minSegmentCount)
        return (0 ... Int(segmentCount)).map { firstValue + Double($0) * currentMultiple }
    }

    /// HH:31–HH:59 pulls back to HH:30 so the first hour label is not cut off.
    static func adjustedStart(_ date: Date) -> Date {
        let calendar = Calendar.current
        guard calendar.component(.minute, from: date) > 30,
              let hour = calendar.dateInterval(of: .hour, for: date)?.start else { return date }
        return hour.addingTimeInterval(30 * 60)
    }

    /// HH:00–HH:29 pushes forward to HH:30 so the last hour label is not cut off.
    static func adjustedEnd(_ date: Date) -> Date {
        let calendar = Calendar.current
        guard calendar.component(.minute, from: date) < 30,
              let hour = calendar.dateInterval(of: .hour, for: date)?.start else { return date }
        return hour.addingTimeInterval(30 * 60)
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
