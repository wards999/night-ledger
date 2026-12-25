import Charts
import SleepCore
import SwiftUI

/// Battery level and loss, on one shared timeline.
struct BatteryView: View {
    let model: AppModel
    @AppStorage("batteryDays") private var days = 7

    var body: some View {
        let stretches = BatteryStretch.find(in: model.history, nights: model.nights)
        let end = stretches.last?.end ?? Date()
        let since = end.addingTimeInterval(-Double(days) * 86_400)
        // With little history yet, it fills the chart instead of sitting at one edge.
        let span = max(since, min(stretches.first?.start ?? since, end.addingTimeInterval(-86_400)))...end
        let shown = stretches.filter { $0.end > span.lowerBound }
        let nights = model.nights.filter { ($0.events.last?.date ?? $0.start) > span.lowerBound }
        VStack(spacing: 0) {
            HStack {
                Picker("Period", selection: $days) {
                    Text("7 Days").tag(7)
                    Text("30 Days").tag(30)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Spacer()
                Text("Up to \(end.formatted(date: .abbreviated, time: .shortened))").foregroundStyle(.secondary)
            }
            .padding(12)
            Divider()
            LogStateView(model: model, isEmpty: shown.isEmpty,
                         emptyText: "No battery levels were recorded. This is normal for a Mac without a battery.") {
                ScrollView {
                    VStack(spacing: 12) {
                        Tiles(use: BatteryUse(stretches: stretches, nights: model.nights, since: since))
                        LevelChart(stretches: shown, days: BatteryDay.list(stretches, nights: model.nights).filter { $0.end > span.lowerBound }, span: span)
                        LossChart(nights: nights.filter { $0.percentPerHour != nil }, span: span) {
                            model.show(SleepCard.night($0).id)
                        }
                    }
                    .padding(12)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationTitle("Battery")
        .navigationSubtitle(model.source.label)
    }
}

private struct Tiles: View {
    let use: BatteryUse

    var body: some View {
        HStack(spacing: 12) {
            tile("Asleep", "moon.zzz.fill", rate(use.asleepPerHour),
                 use.sleeps == 0 ? "No sleep of an hour or more on battery"
                    : "\(use.percentLostAsleep)% lost over \(use.sleeps) \(use.sleeps == 1 ? "sleep" : "sleeps")") {
                if let rating = use.asleepPerHour.map(DrainRating.init(percentPerHour:)) {
                    Badge("\(rating.rawValue) drain", rating.color).help(DrainRating.explanation)
                }
            }
            tile("Awake", "sun.max.fill", rate(use.awakePerHour), use.awakePerHour == nil ? "Under an hour of use on battery recorded" : "Average while in use on battery") { EmptyView() }
            tile("From a full charge", "battery.100percent", lasts, "Asleep at this rate, as an estimate") { EmptyView() }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func rate(_ value: Double?) -> String {
        value.map { $0.formatted(.number.precision(.fractionLength(1))) + "% an hour" } ?? "–"
    }

    private var lasts: String {
        // Past two weeks the loss is too small to measure well.
        if let hours = use.hoursAsleepFromFull, hours >= 14 * 24 { return "Over 2 weeks" }
        return use.hoursAsleepFromFull.map {
            Duration.seconds($0 * 3600).formatted(.units(allowed: [.days, .hours], width: .wide, maximumUnitCount: $0 >= 72 ? 1 : 2))
        } ?? "–"
    }

    private func tile(_ title: String, _ icon: String, _ value: String, _ detail: String,
                      @ViewBuilder badge: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(title, systemImage: icon).font(.callout).foregroundStyle(.secondary)
                Spacer(minLength: 4)
                badge()
            }
            Text(value).font(.title2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.quaternary.opacity(0.4), in: .rect(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }
}

private struct LevelChart: View {
    let stretches: [BatteryStretch]
    let days: [BatteryDay]
    let span: ClosedRange<Date>
    @State private var pointed: Date?

    var body: some View {
        ChartCard(title: "Battery level", readout: nil, hint: "Point at a day for details") {
            Chart {
                ForEach(days) { day in
                    RectangleMark(xStart: .value("Start", max(day.id, span.lowerBound)), xEnd: .value("End", min(day.end, span.upperBound)),
                                  yStart: .value("Bottom", 0), yEnd: .value("Top", 100))
                        .foregroundStyle(day.id == here?.id ? Color.blue.opacity(0.14) : Color.gray.opacity(isBanded(day) ? 0.13 : 0))
                        .accessibilityHidden(true)
                }
                ForEach(stretches) { line($0) }
            }
            .chartXScale(domain: span)
            .chartYScale(domain: 0...100)
            .chartYAxis {
                AxisMarks(position: .trailing, values: [0, 50, 100]) { value in
                    AxisGridLine()
                    AxisValueLabel { Text("\(value.as(Int.self) ?? 0)%").frame(width: 38, alignment: .leading) }
                }
            }
            .dayAxis(span)
            .pointing(at: $pointed, boxAtTop: (level ?? 100) < 50, box: {
                if let here { DayBox(day: here, moment: moment) }
            })
            .frame(height: 210)
        } legend: {
            Key("On battery") { Capsule().fill(.blue).frame(width: 16, height: 2.5) }
            Key("Plugged in or charged") {
                Line().stroke(.gray, style: StrokeStyle(lineWidth: 2, dash: [3, 3])).frame(width: 16, height: 2)
            }
            if stretches.contains(where: { $0.kind == .unknown }) {
                Key("Not recorded") { Capsule().fill(.blue.opacity(0.35)).frame(width: 16, height: 2) }
                    .help("The Mac restarted, or macOS didn't record it waking. The line only joins the levels before and after.")
            }
        }
    }

    @ChartContentBuilder
    private func line(_ stretch: BatteryStretch) -> some ChartContent {
        let isCharging = stretch.kind == .charging, isKnown = stretch.kind != .unknown
        ForEach([(stretch.start, stretch.from), (stretch.end, stretch.to)], id: \.0) { date, level in
            LineMark(x: .value("Time", date), y: .value("Battery", level), series: .value("Stretch", stretch.id))
                .foregroundStyle(isCharging ? Color.gray : Color.blue.opacity(isKnown ? 1 : 0.35))
                .lineStyle(StrokeStyle(lineWidth: isCharging || !isKnown ? 1.5 : 2.5, lineCap: .round, dash: isCharging ? [3, 4] : []))
        }
    }

    /// Every other day, but not in a month, where the bands would be thin stripes.
    private func isBanded(_ day: BatteryDay) -> Bool {
        guard span.upperBound.timeIntervalSince(span.lowerBound) < 9 * 86_400, let last = days.last else { return false }
        return Int((last.id.timeIntervalSince(day.id) / 86_400).rounded()) % 2 == 1
    }

    private var here: BatteryDay? {
        pointed.flatMap { now in days.first { $0.id <= now && now < $0.end } }
    }

    private var stretch: BatteryStretch? {
        pointed.flatMap { now in stretches.first { $0.start <= now && now <= $0.end } }
    }

    private var level: Double? {
        pointed.flatMap { stretch?.level(at: $0) }
    }

    private var moment: String? {
        guard let pointed, let stretch, let level else { return nil }
        let time = pointed.formatted(date: .omitted, time: .shortened)
        return switch stretch.kind {
        case .charging: "\(time) · plugged in or charged"
        case .unknown: "\(time) · not recorded"
        case .asleep: "\(time) · about \(Int(level.rounded()))% · asleep"
        case .awake: "\(time) · about \(Int(level.rounded()))% · awake"
        }
    }
}

/// What the battery did on the day under the pointer.
private struct DayBox: View {
    let day: BatteryDay
    let moment: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(day.id.formatted(.dateTime.weekday(.wide).day().month(.wide))).font(.headline)
                if let moment { Text(moment).font(.callout).foregroundStyle(.secondary) }
            }
            Divider()
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
                row("Battery", "\(percent(day.from)) to \(percent(day.to))")
                if day.awake.seconds >= 60 { row("Used awake", used(day.awake)) }
                if day.asleep.seconds >= 60 { row("Used asleep", used(day.asleep)) }
                if day.unknown.percent >= 0.5 { row("Not recorded", percent(day.unknown.percent)) }
                if day.charged >= 0.5 { row("Charged", "+" + percent(day.charged)) }
                if day.backgroundWakes > 0 { row("Background wakes", "\(day.backgroundWakes)") }
            }
            .font(.callout)
        }
        .padding(12)
        .frame(width: 250, alignment: .leading)
        .background(.background, in: .rect(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.quaternary) }
        .shadow(color: .black.opacity(0.18), radius: 10, y: 3)
    }

    private func percent(_ value: Double) -> String { "\(Int(max(0, value).rounded()))%" }

    private func used(_ use: BatteryDay.Use) -> String {
        "\(percent(use.percent)) in \(ReportWriter.duration(Int(use.seconds)))"
    }

    private func row(_ name: String, _ value: String) -> some View {
        GridRow {
            Text(name).foregroundStyle(.secondary)
            Text(value).fontWeight(.medium).monospacedDigit().lineLimit(1).frame(maxWidth: .infinity, alignment: .trailing)
        }
    }
}

/// A bar for each sleep, as wide as the sleep was long, so its area is the battery it used.
private struct LossChart: View {
    let nights: [Night]
    let span: ClosedRange<Date>
    let open: (Night) -> Void
    @State private var pointed: Date?

    private var top: Double { BatteryUse.chartTop(nights.compactMap(\.percentPerHour)) }
    private var lines: [Double] {
        top <= 1 ? [0, top / 2, top] : Array(Set([0, DrainRating.mediumFrom, DrainRating.highFrom, top])).sorted()
    }

    var body: some View {
        ChartCard(title: "Loss while asleep, percent an hour", readout: readout, hint: "Click a bar to open that sleep") {
            Chart {
                ForEach(nights) { night in
                    if let rate = night.percentPerHour, let rating = night.rating {
                        let edges = barEdges(of: night)
                        // Nothing lost still deserves a sliver, so the sleep isn't missing.
                        RectangleMark(xStart: .value("Asleep", edges.0), xEnd: .value("Awake", edges.1),
                                      yStart: .value("None", 0), yEnd: .value("Percent an hour", max(rate, top * 0.015)))
                            .cornerRadius(3)
                            .foregroundStyle(rating.color.opacity(night.id == here?.id || pointed == nil ? 0.85 : 0.4))
                            .accessibilityLabel(night.title)
                            .accessibilityValue(NightText.battery(night))
                    }
                }
            }
            .chartXScale(domain: span)
            .chartYScale(domain: 0...top)
            .chartYAxis {
                AxisMarks(position: .trailing, values: lines) { value in
                    AxisGridLine()
                    AxisValueLabel {
                        Text("\((value.as(Double.self) ?? 0).formatted(.number.precision(.fractionLength(0...2))))%")
                            .frame(width: 38, alignment: .leading)
                    }
                }
            }
            .dayAxis(span)
            .pointing(at: $pointed) { if let here { open(here) } }
            .frame(height: 150)
        } legend: {
            Key("Low, under 1%") { Circle().fill(DrainRating.low.color).frame(width: 9, height: 9) }
            Key("Medium, 1% to 2%") { Circle().fill(DrainRating.medium.color).frame(width: 9, height: 9) }
            Key("High, 2% or more") { Circle().fill(DrainRating.high.color).frame(width: 9, height: 9) }
        }
    }

    /// A short nap in a month would be a hair's width, so bars have a least width.
    private func barEdges(of night: Night) -> (Date, Date) {
        let least = span.upperBound.timeIntervalSince(span.lowerBound) / 150
        let end = night.end ?? night.start
        let extra = max(0, least - end.timeIntervalSince(night.start)) / 2
        return (night.start.addingTimeInterval(-extra), end.addingTimeInterval(extra))
    }

    private var here: Night? {
        guard let pointed else { return nil }
        return nights.last { let edges = barEdges(of: $0); return edges.0 <= pointed && pointed <= edges.1 }
    }

    private var readout: String? {
        here.map { "\($0.start.formatted(.dateTime.weekday(.abbreviated).day().month())), \($0.timeRange) · \(NightText.battery($0))" }
    }
}

/// The battery through one sleep, with a tick for each background wake.
struct NightBatteryChart: View {
    let night: Night
    @State private var pointed: Date?

    private struct Level: Identifiable {
        let id: Int
        let date: Date
        let charge: Int
    }

    private var levels: [Level] {
        night.events.compactMap { event in event.charge.map { Level(id: event.id, date: event.date, charge: $0) } }
    }

    static func canShow(_ night: Night) -> Bool {
        if case .drained = night.battery { night.isShort == false } else { false }
    }

    /// At least 20 points tall, so a small loss doesn't look like a big one.
    private static func scale(_ levels: [Level]) -> ClosedRange<Int> {
        let high = levels.map(\.charge).max() ?? 100, low = levels.map(\.charge).min() ?? 0
        let top = min(100, (high + 9) / 10 * 10)
        let bottom = max(0, min((low - 3) / 10 * 10, top - 20))
        return bottom...max(top, bottom + 20)
    }

    var body: some View {
        let levels = levels
        let scale = Self.scale(levels)
        let tick = Double(scale.upperBound - scale.lowerBound) * 0.07
        ChartCard(title: "Battery while asleep", readout: readout, hint: "Point at the chart to see each wake") {
            Chart {
                ForEach(night.backgroundWakes) { wake in
                    RuleMark(x: .value("Wake", wake.date),
                             yStart: .value("Bottom", Double(scale.lowerBound)), yEnd: .value("Top", Double(scale.lowerBound) + tick))
                        .foregroundStyle((wake.duration ?? 0) >= Night.longWake ? Color.orange : Color.gray)
                        .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                        .accessibilityLabel(wake.cause.title)
                }
                ForEach(levels) { level in
                    LineMark(x: .value("Time", level.date), y: .value("Battery", Double(level.charge)))
                        .foregroundStyle(.blue)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                }
                ForEach([levels.first, levels.last].compactMap { $0 }) { level in
                    PointMark(x: .value("Time", level.date), y: .value("Battery", Double(level.charge)))
                        .foregroundStyle(.blue)
                        .symbolSize(60)
                        .annotation(position: .top, spacing: 4, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                            Text("\(level.charge)%").font(.caption.weight(.semibold))
                        }
                }
            }
            .chartXScale(domain: night.start...(night.events.last?.date ?? night.start), range: .plotDimension(padding: 20))
            .chartYScale(domain: Double(scale.lowerBound)...Double(scale.upperBound), range: .plotDimension(startPadding: 0, endPadding: 16))
            .chartYAxis {
                AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { value in
                    AxisGridLine()
                    AxisValueLabel { Text("\(Int(value.as(Double.self) ?? 0))%") }
                }
            }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 5)) { AxisValueLabel(format: .dateTime.hour().minute()) }
            }
            .pointing(at: $pointed)
            .frame(height: 160)
        } legend: {
            if !night.backgroundWakes.isEmpty {
                Key("Background wake") { Capsule().fill(.gray).frame(width: 2.5, height: 10) }
            }
            if !night.longWakes.isEmpty {
                Key("15 minutes or longer") { Capsule().fill(.orange).frame(width: 2.5, height: 10) }
            }
        }
    }

    /// The nearest recorded moment, so nothing shown is a guess.
    private var readout: String? {
        guard let pointed, let event = night.events.filter({ $0.charge != nil })
            .min(by: { abs($0.date.timeIntervalSince(pointed)) < abs($1.date.timeIntervalSince(pointed)) }) else { return nil }
        return "\(event.date.formatted(date: .omitted, time: .shortened)) · \(event.charge ?? 0)% · \(event.isWake ? event.cause.title : event.title)"
    }
}

// MARK: - Shared parts

/// A titled panel. What the pointer is over is shown beside the title, so it never covers the chart.
private struct ChartCard<Plot: View, Legend: View>: View {
    let title: String
    let readout: String?
    let hint: String
    @ViewBuilder let plot: Plot
    @ViewBuilder let legend: Legend

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.headline)
                Spacer()
                Text(readout ?? hint)
                    .font(.callout)
                    .foregroundStyle(readout == nil ? .tertiary : .primary)
                    .lineLimit(1)
            }
            plot
            HStack(spacing: 14) { legend }.font(.caption).foregroundStyle(.secondary)
        }
        .padding(14)
        .background(.quaternary.opacity(0.4), in: .rect(cornerRadius: 12))
    }
}

private struct Key<Mark: View>: View {
    let name: String
    let mark: Mark

    init(_ name: String, @ViewBuilder mark: () -> Mark) {
        self.name = name
        self.mark = mark()
    }

    var body: some View {
        HStack(spacing: 5) {
            mark
            Text(name)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct Line: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        }
    }
}

private extension View {
    /// Each day's name under the middle of that day. No vertical lines: with short uses in a long sleep, they were clutter.
    func dayAxis(_ span: ClosedRange<Date>) -> some View {
        let length = span.upperBound.timeIntervalSince(span.lowerBound)
        let step = length > 20 * 86_400 ? 5 : length > 9 * 86_400 ? 2 : 1
        let first = Calendar.current.startOfDay(for: span.lowerBound)
        let middays = stride(from: 0, through: 31, by: step)
            .compactMap { Calendar.current.date(byAdding: .day, value: $0, to: first)?.addingTimeInterval(12 * 3600) }
            .filter { min($0.timeIntervalSince(span.lowerBound), span.upperBound.timeIntervalSince($0)) > length * 0.04 }
        return chartXAxis {
            AxisMarks(values: middays) { _ in
                AxisValueLabel(format: step > 1 ? .dateTime.day().month(.abbreviated) : .dateTime.weekday(.abbreviated).day(), anchor: .top)
            }
        }
        .chartPlotStyle { $0.clipped() }
    }

    /// Tracks the pointer along the timeline and marks where it is.
    func pointing(at date: Binding<Date?>, click: @escaping () -> Void = {}) -> some View {
        pointing(at: date, boxAtTop: false, click: click, box: { EmptyView() })
    }

    /// Also shows a box beside the pointer, on whichever side has room.
    func pointing(at date: Binding<Date?>, boxAtTop: Bool, click: @escaping () -> Void = {},
                  @ViewBuilder box: @escaping () -> some View) -> some View {
        chartOverlay { chart in
            GeometryReader { space in
                if let anchor = chart.plotFrame {
                    let frame = space[anchor]
                    ZStack(alignment: .topLeading) {
                        if let now = date.wrappedValue, let x = chart.position(forX: now) {
                            let isRight = x < frame.width / 2
                            Rectangle().fill(.secondary).frame(width: 1, height: frame.height).offset(x: x)
                            box()
                                .fixedSize()
                                .frame(width: max(0, isRight ? frame.width - x - 14 : x - 14), height: frame.height,
                                       alignment: Alignment(horizontal: isRight ? .leading : .trailing, vertical: boxAtTop ? .top : .bottom))
                                .offset(x: isRight ? x + 14 : 0)
                                .allowsHitTesting(false)
                        }
                        Rectangle().fill(.clear).contentShape(.rect)
                            .onContinuousHover { phase in
                                switch phase {
                                case .active(let point): date.wrappedValue = chart.value(atX: point.x)
                                case .ended: date.wrappedValue = nil
                                }
                            }
                            .onTapGesture(perform: click)
                    }
                    #if SCREENSHOTS
                    .onAppear {
                        let part = UserDefaults.standard.double(forKey: "pointAt")
                        if part > 0 { date.wrappedValue = chart.value(atX: frame.width * part) }
                    }
                    #endif
                    .frame(width: frame.width, height: frame.height)
                    .offset(x: frame.minX, y: frame.minY)
                }
            }
        }
    }
}
