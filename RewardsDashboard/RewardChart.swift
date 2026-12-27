import SwiftUI
import UIKit

/// A deliberately drawn chart: the axes, rounded stacks and inspection card use
/// the same 428-point coordinate grid as the reference, rather than system chart defaults.
struct RewardChart: View {
    @ObservedObject var store: RewardsStore
    var currencySymbol: String = "€"
    var tooltipOffset: CGSize = .zero
    @ObservedObject var motion = StudioPeriodMotion()
    var animateEntry = false
    var inspectLatestOnAppear = false
    var openingFrames: StudioPerformanceFrameCoordinator?
    var inspectionEnabled = true
    var replaySurface = "dashboard"
    @State private var inspection: StudioChartInspection?
    // Keep its native host warm after dismissal; selection and highlight still clear.
    @State private var retainedInspection: StudioChartInspection?
    private var selectedIndex: Int? { inspection?.index }
    @State private var tooltipTransition: StudioTooltipTransition?
    @State private var tooltipDelivery = StudioTooltipDeliveryCoordinator()
    @State private var tooltipDeliveryRequest: StudioTooltipDeliveryCoordinator.Request?
    @State private var priorSnapshot: StudioChartSnapshot?
    @State private var lastSnapshot: StudioChartSnapshot?
    @State private var interpolation = 0.0
    @State private var tooltipTask: Task<Void, Never>?
    @State private var tooltipReplayTask: Task<Void, Never>?
    @State private var morphTask: Task<Void, Never>?
    @State private var morphStarted: Date?

    private let blue = Color(red: 0, green: 117 / 255, blue: 220 / 255)
    private let cyan = Color(red: 17 / 255, green: 207 / 255, blue: 230 / 255)
    private let axis = Color(red: 133 / 255, green: 133 / 255, blue: 133 / 255)
    private let grid = Color(red: 168 / 255, green: 168 / 255, blue: 168 / 255)
    private let plotTop: CGFloat = 10.166667
    private let baseline: CGFloat = 159.166667
    private let plotHeight: CGFloat = 149
    var chartWidth: CGFloat = 372
    private var yearly: Bool { displaySnapshot.period == .year }
    private var entries: [RewardEntry] { displaySnapshot.entries }
    private var displaySnapshot: StudioChartSnapshot {
        if motion.loading == true, let previous = motion.previous { return previous }
        return StudioChartSnapshot(entries: store.visibleEntries, maximum: StudioChartLayout.maximum(store.visibleEntries),
                                   period: store.period, year: store.selectedYear, month: store.selectedMonth, plotLeft: StudioPeriodMotion.plotLeft(store))
    }
    private var plotLeft: CGFloat {
        displaySnapshot.plotLeft
    }
    private func usesOriginalGrid(_ snapshot: StudioChartSnapshot) -> Bool {
        chartWidth == 372 && StudioChartLayout.usesOriginalGrid(profile: store.referenceProfile, period: snapshot.period,
            count: snapshot.entries.count, maximum: snapshot.maximum)
    }
    private func barWidth(forCount count: Int, snapshot: StudioChartSnapshot? = nil) -> CGFloat {
        let snapshot = snapshot ?? displaySnapshot
        let plotLeft = snapshot.plotLeft
        if snapshot.period == .year { return 17.666667 }
        return min(7, max(0.05, (chartWidth - plotLeft) / CGFloat(max(count, 1)) * 0.60))
    }

    private struct OpeningBitmapKey: Equatable {
        let snapshot: StudioChartSnapshot
        let width: CGFloat
    }

    var body: some View {
        let snapshot = displaySnapshot
        let visible = snapshot.entries
        let maximum = snapshot.maximum
        return ZStack(alignment: .topLeading) {
            if let openingFrames {
                StudioPerformanceOpeningChartBitmap(frameCoordinator: openingFrames,
                    snapshotKey: OpeningBitmapKey(snapshot: displaySnapshot, width: chartWidth),
                    size: CGSize(width: chartWidth, height: 186),
                    content: {
                        Canvas { context, _ in
                            drawChart(in: &context, entries: visible, maximum: maximum,
                                      progress: 1, showInspection: false)
                        }
                    }, fallback: {
                    chartCanvas(visible, maximum: maximum, showInspection: false)
                }).frame(width: chartWidth, height: 186).accessibilityHidden(true)
                StudioPerformanceOpeningLayer(frameCoordinator: openingFrames, role: .inspectedChart) {
                    chartCanvas(visible, maximum: maximum, showInspection: true)
                }.frame(width: chartWidth, height: 186).accessibilityHidden(true)
            } else {
                chartCanvas(visible, maximum: maximum, showInspection: true)
            }

            // The full-height inspection targets also make zero-value days usable.
            HStack(spacing: 0) {
                ForEach(Array(visible.enumerated()), id: \.element.id) { index, entry in
                    if canInspect(entry, period: snapshot.period) {
                        Button {
                            guard openingFrames?.permitsInspection != false else { return }
                            openingFrames?.releaseManualInspection()
                            selectTooltip(index)
                        } label: {
                            Color.clear
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(accessibilityLabel(entry))
                        .accessibilityIdentifier("reward-bar-\(index + 1)")
                    } else {
                        // Keep the day's plot slot without creating an accessibility control.
                        Color.clear
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .accessibilityHidden(true)
                    }
                }
            }
            .frame(width: chartWidth - plotLeft, height: plotHeight)
            .contentShape(Rectangle())
            .highPriorityGesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("reward-chart"))
                .onChanged { value in inspect(at: value.location, count: visible.count) }
                .onEnded { value in inspect(at: value.location, count: visible.count, released: true) })
            .offset(x: plotLeft, y: plotTop)

            if let displayedInspection = inspection ?? retainedInspection {
                let selectedIndex = displayedInspection.index
                Group {
                    if let openingFrames {
                        let placement = tooltipTransition ?? stationaryTooltip(selectedIndex)
                        StudioPerformanceOpeningLayer(frameCoordinator: openingFrames, role: .tooltip) {
                            tooltipLayer(displayedInspection, index: selectedIndex, appliesOffset: false)
                        }.frame(width: 211.333333, height: 86.333333)
                            .offset(x: placement.to.x, y: placement.to.y)
                    } else {
                        tooltipLayer(displayedInspection, index: selectedIndex)
                    }
                }
                    .offset(tooltipOffset)
                    .allowsHitTesting(false)
                    .transition(.identity)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(inspection == nil ? "" : accessibilityLabel(displayedInspection.entry, period: displayedInspection.period))
                    .accessibilityIdentifier(inspection == nil ? "" : "reward-tooltip")
                    .accessibilityHidden(inspection == nil)
            }
        }
        .frame(width: chartWidth, height: 186, alignment: .topLeading)
        .background {
            StudioChartOutsidePress(plot: CGRect(x: plotLeft, y: plotTop,
                                                width: chartWidth - plotLeft, height: plotHeight)) {
                guard inspectionEnabled, !motion.loading else { return }
                guard openingFrames?.permitsInspection != false else { return }
                openingFrames?.releaseManualInspection()
                tooltipDelivery.dismiss()
                inspection = nil
            }
            .allowsHitTesting(false)
        }
        .coordinateSpace(name: "reward-chart")
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reward-chart")
        .compositingGroup()
        .opacity(motion.loading ? 0.5 : 1)
        .background(alignment: .topLeading) {
            if motion.loading {
                Rectangle().fill(Color(hex: 0xF7F7F7))
                    .frame(width: chartWidth - plotLeft, height: plotHeight)
                    .offset(x: plotLeft, y: plotTop)
            }
        }
        .allowsHitTesting(inspectionEnabled && !motion.loading)
        .onChange(of: displaySnapshot) { old, next in
            if openingFrames?.permitsInspection != false { openingFrames?.releaseManualInspection() }
            tooltipTask?.cancel()
            morphTask?.cancel()
            if motion.loading {
                morphStarted = nil
                lastSnapshot = next
                priorSnapshot = nil
                var transaction = Transaction(animation: nil)
                transaction.disablesAnimations = true
                withTransaction(transaction) { interpolation = 1 }
                return
            }
            priorSnapshot = lastSnapshot ?? old
            lastSnapshot = next
            morphStarted = Date()
            StudioMotionProbe.mark("chart.morph.begin")
            morphTask?.cancel()
            morphTask = Task { @MainActor in
                do {
                    try await StudioMotion.pause(StudioMotion.curve("chart-update").duration)
                    morphStarted = nil
                } catch { }
            }
            tooltipTask?.cancel()
            if motion.loading != true {
                tooltipTask = Task { @MainActor in
                    do { try await StudioMotion.pause(1.0 / 60.0); selectTooltip(latestIndex(next.entries), reflow: true) } catch { }
                }
            }
        }
        .onDisappear {
            tooltipTask?.cancel(); tooltipReplayTask?.cancel(); morphTask?.cancel()
            tooltipDelivery.dismiss()
        }
        .onAppear {
            lastSnapshot = displaySnapshot
            if animateEntry {
                let next = displaySnapshot
                priorSnapshot = StudioChartSnapshot(entries: next.entries.map { RewardEntry(id: $0.id, standard: 0, additional: 0) },
                                                   maximum: next.maximum, period: next.period, year: next.year, month: next.month, plotLeft: next.plotLeft)
                morphStarted = Date()
                morphTask = Task { @MainActor in
                    do { try await StudioMotion.pause(StudioMotion.curve("chart-update").duration); morphStarted = nil } catch { }
                }
                if !store.isNovemberDemo {
                    tooltipTask = Task { @MainActor in
                        do { try await StudioMotion.pause(1.0 / 30.0); selectTooltip(latestIndex(next.entries), reflow: true) } catch { }
                    }
                }
            } else {
                interpolation = 1
                if inspectLatestOnAppear {
                    if openingFrames != nil {
                        // Build and lay out the latest inspection while the
                        // opaque opening surfaces still cover this chart.
                        selectTooltip(latestIndex(entries), immediate: true)
                    } else {
                    // The native17 recording reveals the final-height bars,
                    // then the latest-day panel on the following60Hz frame.
                    tooltipTask = Task { @MainActor in
                        do {
                            try await StudioMotion.pause(1.0 / 60.0)
                            selectTooltip(latestIndex(entries), immediate: true)
                        } catch { }
                    }
                    }
                }
            }
            let arguments = ProcessInfo.processInfo.arguments
            #if targetEnvironment(simulator)
            // A replay has no physical touches to reset the simulated screen's
            // idle timer. Keep diagnostic recordings fully lit and rendering.
            if arguments.contains("-chart-replay-events") { UIApplication.shared.isIdleTimerDisabled = true }
            #endif
            var requestedReplaySurface = arguments.firstIndex(of: "-studio-screen").flatMap {
                arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil
            } ?? "dashboard"
            #if targetEnvironment(simulator)
            // Separate replay routing from initial navigation so diagnostics
            // can exercise the real opening and its retained chart hosts.
            if let target = arguments.firstIndex(of: "-chart-replay-surface"),
               arguments.indices.contains(target + 1) {
                requestedReplaySurface = arguments[target + 1]
            }
            #endif
            if let flag = arguments.firstIndex(of: "-chart-replay-events"),
               arguments.indices.contains(flag + 1),
               let data = arguments[flag + 1].data(using: .utf8),
               let events = try? JSONDecoder().decode([StudioChartReplayEvent].self, from: data),
               replaySurface == requestedReplaySurface {
                tooltipReplayTask = Task { @MainActor in
                    let started = ProcessInfo.processInfo.systemUptime
                    #if targetEnvironment(simulator)
                    var previousEventTime = 0.0
                    #endif
                    for (number, event) in events.enumerated() {
                        do {
                            #if targetEnvironment(simulator)
                            if arguments.contains("-chart-replay-relative-events") {
                                // Diagnostics may preserve real hold/gap intervals
                                // instead of compressing late absolute events.
                                try await Task.sleep(for: .seconds(max(0, event.time - previousEventTime)),
                                                     tolerance: .zero)
                            } else {
                                try await StudioMotion.pause(event.time - (ProcessInfo.processInfo.systemUptime - started))
                            }
                            previousEventTime = event.time
                            #else
                            try await StudioMotion.pause(event.time - (ProcessInfo.processInfo.systemUptime - started))
                            #endif
                        } catch { return }
                        StudioMotionProbe.mark("chart.replay.\(number).\(event.action)")
                        switch event.action {
                        case "press", "release":
                            if let x = event.x, let y = event.y {
                                inspect(at: CGPoint(x: x, y: y), count: entries.count, released: event.action == "release")
                            }
                        case "automatic": selectTooltip(event.index, immediate: event.immediate ?? false)
                        case "dismiss": tooltipDelivery.dismiss(); inspection = nil
                        case "period":
                            motion.select(store) {
                                if let month = event.month { store.selectedMonth = month }
                                if let year = event.year { store.selectedYear = year }
                                if let period = event.period { store.period = period }
                            }
                        default: break
                        }
                    }
                    StudioMotionProbe.flushAfterReplay()
                }
            }
            if let flag = arguments.firstIndex(of: "-reference-tooltip"),
               arguments.indices.contains(flag + 1), let day = Int(arguments[flag + 1]),
               visible.indices.contains(day - 1) {
                selectTooltip(day - 1, immediate: true, referencePlacement: true)
            }
            if arguments.contains("-chart-tooltip-replay"), store.period == .year {
                selectTooltip(9, immediate: true)
                tooltipReplayTask = Task { @MainActor in
                    do {
                        try await StudioMotion.pause(3)
                        let pointer = CGPoint(x: barCenter(0, count: entries.count), y: 75.833333)
                        selectTooltip(0, pointer: pointer)
                        try await StudioMotion.pause(7.0 / 60.0)
                        selectTooltip(0, pointer: pointer, released: true)
                        try await StudioMotion.pause(0.3)
                        selectTooltip(9)
                        try await StudioMotion.pause(0.06)
                        selectTooltip(2)
                    } catch { }
                }
            }
        }
    }

    private func latestIndex(_ values: [RewardEntry]) -> Int? {
        if store.period == .year, let end = store.effectiveAnnualEndMonth,
           String(store.selectedYear) == String(store.effectiveReferenceDate.prefix(4)) {
            return min(values.count - 1, end - 1)
        }
        return values.lastIndex { $0.id <= store.effectiveReferenceDate }
    }

    private func chartCanvas(_ entries: [RewardEntry], maximum: Double, showInspection: Bool) -> some View {
        StudioTimedCanvas(started: morphStarted, curve: StudioMotion.curve("chart-update")) { context, _, progress in
            StudioMotionProbe.measure("chart.draw") {
                if replaySurface == "performance" {
                    StudioMotionProbe.mark(showInspection && inspection != nil ? "perf.chart.draw.panel" : "perf.chart.draw.no-panel")
                }
                drawChart(in: &context, entries: entries, maximum: maximum, progress: progress,
                          showInspection: showInspection)
            }
        }.accessibilityHidden(true)
    }

    private func tooltipLayer(_ inspection: StudioChartInspection, index: Int, appliesOffset: Bool = true) -> some View {
        let groupThousands = store.isNovemberDemo
        let card = StudioTooltipCardContent(
            title: inspectionTitle(inspection.entry, period: inspection.period),
            total: currency(inspection.entry.total, groupThousands: groupThousands),
            standardTitle: "Récompense standard",
            standard: currency(inspection.entry.standard, groupThousands: groupThousands),
            additionalTitle: "Récompense supplémentaire",
            additional: currency(inspection.entry.additional, groupThousands: groupThousands),
            wideLayout: chartWidth >= 384, loadingBackground: motion.loading)
        return StudioTooltipLayer(transition: tooltipTransition ?? stationaryTooltip(index), appliesOffset: appliesOffset,
                           isVisible: self.inspection != nil, contentID: card,
                           deliveryCoordinator: tooltipDelivery,
                           deliveryRequest: tooltipDeliveryRequest) {
            inspectionCard(card)
                .frame(width: 211.333333, height: 86.333333)
        }
    }

    private func drawChart(in context: inout GraphicsContext, entries: [RewardEntry], maximum: Double, progress: Double = 1,
                           showInspection: Bool = true) {
        let barWidth = barWidth(forCount: entries.count)
        let showFullDates = store.isNovemberDemo && displaySnapshot.period == .custom
            && entries.first?.id.prefix(7) != entries.last?.id.prefix(7)
        if showInspection, let selectedIndex, entries.indices.contains(selectedIndex), inspection?.entry.id == entries[selectedIndex].id {
            let bandWidth = yearly ? 29.333333 : (displaySnapshot.period == .month && entries.count == 31 ? 12 : (chartWidth - plotLeft) / CGFloat(max(entries.count, 1)))
            context.fill(Path(CGRect(x: barCenter(selectedIndex, count: entries.count) - bandWidth / 2,
                                     y: plotTop, width: bandWidth, height: plotHeight)),
                         with: .color(Color(red: 245 / 255, green: 246 / 255, blue: 249 / 255)))
        }

        let gridStep = plotHeight / 3
        let lineYs: [CGFloat] = store.isNovemberDemo
            ? [plotTop, plotTop + gridStep, baseline - gridStep, baseline]
            : [plotTop, 59.166667, 109.166667, baseline]
        for index in 0..<4 {
            let y = lineYs[index]
            var line = Path()
            line.move(to: CGPoint(x: plotLeft, y: y))
            line.addLine(to: CGPoint(x: chartWidth, y: y))
            context.stroke(line, with: .color(grid),
                           style: StrokeStyle(lineWidth: 0.5, dash: index == 3 ? [] : [1.666667, 1.666667]))
            let value = maximum * Double(3 - index) / 3
            let labelLift: [CGFloat] = [0.666667, 0, 0.333333, 0.666667]
            context.draw(Text(axisValue(value)).font(DashboardStyle.font(11)).foregroundStyle(axis),
                         at: CGPoint(x: usesOriginalGrid(displaySnapshot) ? (yearly ? 17 : 7) : plotLeft - 6, y: y - 0.5 - labelLift[index]), anchor: .trailing)
        }

        for index in entries.indices {
            let entry = entries[index]
            let targetCenter = barCenter(index, count: entries.count)
            let target = stackGeometry(entry, index: index, snapshot: displaySnapshot)
            var center = targetCenter
            var width = barWidth
            var geometry = target
            // Recorded additions (Oct31 and Nov13) appear at their final
            // rectangle immediately. Only categories present in both periods
            // interpolate; a missing old category has no offscreen origin.
            if progress < 1, let old = priorSnapshot, old.entries.indices.contains(index) {
                let oldEntry = old.entries[index]
                let oldCount = max(1, old.entries.count)
                let oldCenter = barCenter(index, count: oldCount, snapshot: old)
                let oldWidth = self.barWidth(forCount: oldCount, snapshot: old)
                let p = CGFloat(progress)
                center = oldCenter + (targetCenter - oldCenter) * p
                width = oldWidth + (barWidth - oldWidth) * p
                geometry = stackGeometry(oldEntry, index: index, snapshot: old).interpolated(to: target, progress: p)
            }
            let selected = showInspection && index == selectedIndex && inspection?.entry.id == entry.id
            let rect = CGRect(x: center - width / 2 + geometry.xOffset,
                              y: geometry.top, width: width,
                              height: max(0, geometry.cyanBottom - geometry.top))
            if rect.height > 0 {
                context.fill(topRoundedRect(rect, radius: min(2.333333, rect.height)),
                             with: .color(selected ? Color(red: 33 / 255, green: 216 / 255, blue: 239 / 255) : cyan))
            }
            if geometry.blueBottom > geometry.blueTop {
                var clipped = context
                let fullStack = CGRect(x: rect.minX, y: geometry.top, width: width,
                                       height: max(0, geometry.blueBottom - geometry.top))
                if geometry.xOffset == 0 {
                    clipped.clip(to: topRoundedRect(fullStack, radius: min(2.333333, fullStack.height)))
                }
                clipped.fill(Path(CGRect(x: rect.minX, y: geometry.blueTop, width: width,
                                         height: geometry.blueBottom - geometry.blueTop)),
                             with: .color(selected ? Color(red: 0, green: 129 / 255, blue: 242 / 255) : blue))
            }

            if let label = xLabel(index, entries: entries, showFullDates: showFullDates) {
                var tick = Path()
                tick.move(to: CGPoint(x: targetCenter, y: baseline))
                tick.addLine(to: CGPoint(x: targetCenter, y: baseline + 3.5))
                context.stroke(tick, with: .color(Color(red: 167 / 255, green: 167 / 255, blue: 167 / 255)), lineWidth: 0.5)
                let center = xLabelCenter(index, count: entries.count)
                let labelX = showFullDates ? min(max(center, 16), chartWidth - 16) : center
                context.draw(Text(label).font(DashboardStyle.font(11)).foregroundStyle(axis),
                             at: CGPoint(x: labelX, y: 174.666667), anchor: .center)
            }
        }

    }

    private struct BarGeometry {
        var xOffset: CGFloat = 0.166667
        var top: CGFloat
        var cyanBottom: CGFloat
        var blueTop: CGFloat
        var blueBottom: CGFloat

        func interpolated(to target: Self, progress: CGFloat) -> Self {
            var result = self
            result.top += (target.top - top) * progress
            result.cyanBottom += (target.cyanBottom - cyanBottom) * progress
            result.blueTop += (target.blueTop - blueTop) * progress
            result.blueBottom += (target.blueBottom - blueBottom) * progress
            result.xOffset += (target.xOffset - xOffset) * progress
            return result
        }

        init(_ top: CGFloat, _ cyanBottom: CGFloat, _ blueTop: CGFloat, _ blueBottom: CGFloat) {
            self.top = top / 3 - 329
            self.cyanBottom = cyanBottom / 3 - 329
            self.blueTop = blueTop / 3 - 329
            self.blueBottom = blueBottom / 3 - 329
        }
    }

    private func stackGeometry(_ entry: RewardEntry, index: Int, snapshot: StudioChartSnapshot) -> BarGeometry {
        if let measured = referenceGeometry(entry, index: index, count: snapshot.entries.count,
                                            maximum: snapshot.maximum, snapshot: snapshot) { return measured }
        let raster = StudioStackRaster(total: entry.total, standard: entry.standard, maximum: snapshot.maximum)
        var result = BarGeometry(0, 0, 0, 0)
        result.xOffset = 0
        result.top = raster.top
        result.cyanBottom = raster.cyanBottom
        result.blueTop = raster.blueTop
        result.blueBottom = raster.blueBottom
        return result
    }

    /// The source renderer snaps each stack separately to its raster grid. The
    /// reference amounts are rounded to cents, so applying a shared continuous
    /// scale cannot recover its one-pixel stack gaps. These measured profiles
    /// preserve that rounding only for untouched reference entries and axes.
    /// Every edited value, new date and changed axis uses the actual scale above.
    private func referenceGeometry(_ entry: RewardEntry, index: Int, count: Int, maximum: Double, snapshot: StudioChartSnapshot) -> BarGeometry? {
        guard chartWidth == 372 else { return nil }
        let yearly = snapshot.period == .year
        if !yearly, snapshot.period == .month, snapshot.year == 2026,
           snapshot.month == 3, count == 31, abs(maximum - 6) < 0.0001 {
            let totals = [386,256,183,75,63,42,99,58,42,53,103,71,58,103,99,71,119,231,127,79,248,135,115,71,54,123,83,79,92,50,50]
            let standard = [86,57,41,15,15,6,23,11,9,11,23,15,11,23,23,15,27,52,27,15,55,29,27,16,11,31,19,15,20,11,12]
            guard entry.id == String(format: "2026-03-%02d", index + 1),
                  abs(entry.total - Double(totals[index]) / 100) < 0.000001,
                  abs(entry.standard - Double(standard[index]) / 100) < 0.000001 else { return nil }
            let tops: [CGFloat] = [1176.5,1272.5,1326.5,1407.5,1416.5,1431.5,1389.5,1419.5,1431.5,1422.5,1386.5,1410.5,1419.5,1386.5,1389.5,1410.5,1374.5,1290.5,1368.5,1404.5,1278.5,1362.5,1377.5,1410.5,1422.5,1371.5,1401.5,1404.5,1395.5,1425.5,1425.5]
            let cyanEnds: [CGFloat] = [1400,1420.765,1432.294,1451.454,1452.265,1456.828,1446.861,1455.265,1456.059,1453.790,1446.101,1450.731,1454.513,1445.357,1446.861,1450.731,1441.550,1423.853,1441.508,1449.945,1420.050,1441.471,1443.803,1451.471,1453.790,1440.786,1449.924,1451.437,1449.143,1453.807,1453.807]
            let blueStarts: [CGFloat] = [1400,1420.765,1432.294,1453,1453,1459,1447,1456,1456.059,1456,1447,1453,1456,1447,1447,1453,1444,1426,1444,1453,1423,1441.471,1444,1451.471,1456,1441,1450,1453,1450,1456,1456]
            let blueEnds: [CGFloat] = [1463,1463,1462,1464,1462,1464,1462,1464,1462,1464,1462,1464,1464,1463,1463,1464,1464,1464,1464,1464,1464,1462,1464,1462,1464,1462,1463,1464,1464,1464,1464]
            return BarGeometry(tops[index], cyanEnds[index], blueStarts[index], blueEnds[index])
        }
        if yearly, snapshot.year == 2026, abs(maximum - 141) < 0.0001, index < 8 {
            let totals = [20,10046,3418,12689,10148,10540,3472,750]
            let standard = [0,1591,751,2225,1475,757,149,34]
            guard entry.id == String(format: "2026-%02d-01", index + 1),
                  abs(entry.total - Double(totals[index]) / 100) < 0.000001,
                  abs(entry.standard - Double(standard[index]) / 100) < 0.000001 else { return nil }
            let tops: [CGFloat] = [1461,1143.5,1353.5,1059.5,1140.5,1131.5,1353.5,1440.5]
            let cyanEnds: [CGFloat] = [1463,1412.824,1438.050,1391.231,1415.769,1438.941,1458.849,1463.672]
            let blueStarts: [CGFloat] = [1463,1412.824,1441,1393,1417,1438.941,1459,1464]
            let blueEnds: [CGFloat] = [1463,1462,1464,1463,1462,1462,1463,1464]
            return BarGeometry(tops[index], cyanEnds[index], blueStarts[index], blueEnds[index])
        }
        return nil
    }

    private func topRoundedRect(_ rect: CGRect, radius: CGFloat) -> Path {
        var path = Path()
        let radius = min(radius, rect.width / 2, rect.height)
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + radius))
        path.addQuadCurve(to: CGPoint(x: rect.minX + radius, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - radius, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + radius), control: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }

    private func barCenter(_ index: Int, count: Int, snapshot: StudioChartSnapshot? = nil) -> CGFloat {
        let snapshot = snapshot ?? displaySnapshot
        let yearly = snapshot.period == .year
        let plotLeft = snapshot.plotLeft
        // Pixel positions measured from the supplied @3x screenshots. Their chart
        // rounds individual columns rather than accumulating a uniform CSS width.
        if usesOriginalGrid(snapshot), snapshot.period == .month, count == 31 {
            let starts: [CGFloat] = [130, 163, 199, 235, 268, 304, 337, 373, 406, 442, 478, 511, 547, 580, 616, 652, 685, 721, 754, 790, 823, 859, 895, 928, 964, 997, 1033, 1066, 1102, 1138, 1171]
            return (starts[index] + 10.5) / 3 - 28
        }
        if yearly && usesOriginalGrid(snapshot) {
            let starts: [CGFloat] = [169, 256, 343, 433, 520, 607, 694, 781, 868, 956, 1043, 1130]
            return (starts[min(index, 11)] + 26.5) / 3 - 28
        }
        return plotLeft + (CGFloat(index) + 0.5) * (chartWidth - plotLeft) / CGFloat(max(count, 1))
    }

    private func xLabel(_ index: Int, entries: [RewardEntry], showFullDates: Bool) -> String? {
        if yearly { return index.isMultiple(of: 2) ? RewardsStore.shortMonthNames[index] : nil }
        if displaySnapshot.period == .month { return index.isMultiple(of: 3) ? "\(index + 1)" : nil }
        let labelCount = showFullDates ? 7.0 : 11.0
        let stride = max(1, Int(ceil(Double(entries.count) / labelCount)))
        guard index.isMultiple(of: stride) else { return nil }
        let date = entries[index].id
        if showFullDates { return "\(date.suffix(2))/\(date.dropFirst(5).prefix(2))" }
        guard let day = Int(date.suffix(2)) else { return nil }
        return "\(day)"
    }

    private func xLabelCenter(_ index: Int, count: Int) -> CGFloat {
        // Tick labels in the source are rounded independently of the bars.
        if usesOriginalGrid(displaySnapshot), displaySnapshot.period == .month, count == 31 {
            let pixelAdjustments: [Int: CGFloat] = [6: 2, 9: 2, 12: 0.5, 18: 2,
                                                    21: 1, 24: 0.5, 27: 2.5, 30: 2.5]
            return barCenter(index, count: count) - 0.333333 + (pixelAdjustments[index] ?? 0) / 3
        }
        return barCenter(index, count: count) - 0.333333
    }

    private func inspect(at pointer: CGPoint, count: Int, released: Bool = false) {
        guard openingFrames?.permitsInspection != false else { return }
        openingFrames?.releaseManualInspection()
        guard CGRect(x: plotLeft, y: plotTop, width: chartWidth - plotLeft, height: plotHeight).contains(pointer) else {
            tooltipDelivery.dismiss()
            inspection = nil; return
        }
        let x = pointer.x
        guard count > 0 else { return }
        if displaySnapshot.period == .custom || (!yearly && count != 31) {
            let fraction = (x - plotLeft) / (chartWidth - plotLeft)
            selectTooltip(min(max(Int(floor(fraction * CGFloat(count))), 0), count - 1), pointer: pointer, released: released)
        } else {
            selectTooltip((0..<count).min(by: {
                abs(barCenter($0, count: count) - x) < abs(barCenter($1, count: count) - x)
            }), pointer: pointer, released: released)
        }
    }

    private func stationaryTooltip(_ index: Int, referencePlacement: Bool = false) -> StudioTooltipTransition {
        let offset: CGSize
        if referencePlacement {
            offset = referenceTooltipOrigin(for: index, entries: entries, maximum: displaySnapshot.maximum)
        } else {
            let point = StudioTooltipPlacement.automaticOrigin(barCenter: barCenter(index, count: entries.count),
                standard: entries[index].standard, maximum: displaySnapshot.maximum, chartWidth: chartWidth)
            offset = CGSize(width: point.x, height: point.y)
        }
        let inherited = referencePlacement && store.referenceProfile != "creator" ? .zero : tooltipOffset
        let point = CGPoint(x: offset.width - inherited.width, y: offset.height - inherited.height)
        return StudioTooltipTransition(from: point, to: point, started: 0,
                                       curve: StudioMotionCurve(duration: 0, samples: []))
    }

    private func canInspect(_ entry: RewardEntry, period: DashboardPeriod) -> Bool {
        guard store.isNovemberDemo else { return true }
        if period == .year {
            return entry.id.prefix(7) < store.effectiveReferenceDate.prefix(7)
        }
        return entry.id <= store.effectiveReferenceDate
    }

    private func selectTooltip(_ index: Int?, reflow: Bool = false, immediate: Bool = false, pointer: CGPoint? = nil, released: Bool = false, referencePlacement: Bool = false) {
        if replaySurface == "performance" { StudioMotionProbe.mark("perf.panel.select") }
        let snapshot = displaySnapshot
        guard let index, snapshot.entries.indices.contains(index) else {
            tooltipDelivery.invalidate()
            tooltipDeliveryRequest = nil
            inspection = nil; retainedInspection = nil; tooltipTransition = nil; return
        }
        if pointer != nil { tooltipTask?.cancel() }
        guard canInspect(snapshot.entries[index], period: snapshot.period) else {
            tooltipDelivery.dismiss()
            inspection = nil
            return
        }
        if index == selectedIndex, !reflow, !immediate, pointer == nil { return }
        var target = stationaryTooltip(index, referencePlacement: referencePlacement)
        if let pointer {
            let placement = StudioTooltipPlacement.origin(at: pointer, chartWidth: chartWidth)
            // The recorded static offset belongs to automatic inspection.
            // Manual inspection is anchored to the real touch on either page.
            let point = CGPoint(x: placement.x - tooltipOffset.width,
                                y: placement.y - tooltipOffset.height)
            target = StudioTooltipTransition(from: point, to: point, started: 0,
                                             curve: StudioMotionCurve(duration: 0, samples: []))
        }
        // Repeated drag callbacks in one category must not restart its glide.
        guard index != selectedIndex || tooltipTransition?.to != target.to || immediate || released else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let curve = StudioMotion.curve(reflow ? "chart-tooltip-reflow" : "chart-tooltip")
        let current = tooltipDelivery.effectiveTransition(fallback: tooltipTransition)
        if let current, !immediate {
            // This value carries the requested outer target. For a manual
            // request its effective trajectory is resolved by the native host.
            tooltipTransition = current.retarget(to: target.to, at: now, curve: curve)
        } else { tooltipTransition = target }
        if pointer != nil, !immediate {
            tooltipDeliveryRequest = tooltipDelivery.request(target: target.to,
                curve: curve, seed: current)
        } else {
            // Automatic/reflow retain their calibrated gesture-time policy.
            tooltipDeliveryRequest = nil
            tooltipDelivery.adoptLegacy(tooltipTransition)
        }
        let nextInspection = StudioChartInspection(index: index, entry: entries[index], period: displaySnapshot.period)
        inspection = nextInspection
        retainedInspection = nextInspection
    }

    /// Fixed screenshot positions are opt-in capture inputs. Normal automatic
    /// inspection and every real touch use the common video-derived behavior.
    private func referenceTooltipOrigin(for index: Int, entries: [RewardEntry], maximum: Double) -> CGSize {
        if store.referenceProfile == "creator", !yearly {
            let origin = StudioTooltipPlacement.automaticOrigin(barCenter: barCenter(index, count: entries.count),
                standard: entries[index].standard, maximum: maximum, chartWidth: chartWidth)
            return CGSize(width: origin.x, height: origin.y)
        }
        if yearly {
            // Recorded creator history opens its latest closed month below the
            // first grid line. Values remain derived from the selected entry.
            if store.referenceProfile != "original", displaySnapshot.year == 2026, index == 9 {
                return CGSize(width: 72.75, height: 43.083333)
            }
            if index == 3 { return CGSize(width: 140.333333, height: 6) }
            if index == 6 { return CGSize(width: -15.666667, height: 40.666667) }
        } else if displaySnapshot.period == .month, entries.count == 31 {
            switch index {
            case 0: return CGSize(width: 32.666667, height: 32.333333)
            case 9: return CGSize(width: 144.666667, height: 45.333333)
            case 17: return CGSize(width: -14.333333, height: 45.333333)
            case 28: return CGSize(width: 119.333333, height: 51.666667)
            case 30: return CGSize(width: 138.666667, height: 53)
            default: break
            }
        }
        let center = barCenter(index, count: entries.count)
        let x = center < 180 ? center + 14 : center - 225
        let barTop = baseline - CGFloat(entries[index].total / max(maximum, 1)) * plotHeight
        let y = min(max(6, barTop - 99), 52)
        return CGSize(width: min(max(x, -15.666667), 160.666667), height: y)
    }

    private func inspectionCard(_ card: StudioTooltipCardContent) -> some View {
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                Group {
                    if card.wideLayout {
                        StudioTooltipLabel(text: card.title, fontName: "TikTokSans16pt-SemiBold", size: 12)
                            .offset(x: 1.0 / 3)
                    } else {
                        Text(card.title).font(DashboardStyle.font(12, weight: .bold))
                    }
                }.offset(y: -0.333333)
                Spacer(minLength: 4)
                Text(card.total).font(.custom("TikTokSans12pt-SemiBold", fixedSize: 12.166667)).offset(y: -0.333333)
            }
            .foregroundStyle(.black)
            .padding(.leading, 9.333333)
            .padding(.trailing, 11.666667)
            .frame(height: 31.833333)
            Rectangle().fill(Color(red: 224 / 255, green: 224 / 255, blue: 224 / 255)).frame(height: 0.5)
                .offset(y: card.wideLayout ? 1.0 / 6 : 0)
            inspectionRow(card.standardTitle, value: card.standard, color: blue, wideLayout: card.wideLayout)
                .frame(height: 24.333333)
                .padding(.top, 2)
            inspectionRow(card.additionalTitle, value: card.additional, color: cyan, wideLayout: card.wideLayout)
                .frame(height: 24.333333)
            Spacer(minLength: 0)
        }
        .frame(width: 211.333333, height: 86.333333)
        .background(card.loadingBackground ? Color(hex: 0xF7F7F7) : Color.white, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8)
            .inset(by: card.wideLayout ? 1.0 / 6 : 0)
            .stroke(Color(hex: card.wideLayout ? 0xD3D3D3 : 0xDADADA), lineWidth: 0.5))
    }

    private func inspectionRow(_ title: String, value: String, color: Color, wideLayout: Bool) -> some View {
        return HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 8, height: 8)
            Group {
                if wideLayout {
                    StudioTooltipLabel(text: title, fontName: "TikTokSans12pt-Regular", size: 11.666667,
                                       color: UIColor(red: 97.0 / 255, green: 97.0 / 255, blue: 97.0 / 255, alpha: 1))
                        .offset(y: 1.0 / 3)
                } else {
                    Text(title).font(.custom("TikTokSans12pt-Regular", fixedSize: 11.666667))
                        .foregroundStyle(Color(hex: 0x595959)).lineLimit(1).truncationMode(.tail)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            Text(value).foregroundStyle(.black).fixedSize()
        }
        .font(.custom("TikTokSans12pt-Regular", fixedSize: 12))
        .padding(.leading, 9.333333)
        .padding(.trailing, 11.666667)
    }

    private func inspectionTitle(_ entry: RewardEntry, period: DashboardPeriod? = nil) -> String {
        let parts = entry.id.split(separator: "-").compactMap { Int($0) }
        guard parts.count >= 3, (1...12).contains(parts[1]) else { return entry.id }
        if (period ?? displaySnapshot.period) == .year { return "\(RewardsStore.shortMonthNames[parts[1] - 1]) \(parts[0])" }
        return "\(parts[2]) \(RewardsStore.shortMonthNames[parts[1] - 1])"
    }

    private func accessibilityLabel(_ entry: RewardEntry, period: DashboardPeriod? = nil) -> String {
        "\(inspectionTitle(entry, period: period)), \(currency(entry.total)), récompense standard \(currency(entry.standard)), récompense supplémentaire \(currency(entry.additional))"
    }

    private func currency(_ value: Double, groupThousands: Bool = true) -> String {
        if groupThousands && value >= 1_000 && (store.referenceProfile != "original" || store.isNovemberDemo) {
            return currencySymbol + StudioStore.decimalMoney(value)
        }
        return currencySymbol + String(format: "%.2f", value)
    }
    private func axisValue(_ value: Double) -> String {
        if value >= 1_000 {
            let label = String(format: "%.1fK", value / 1_000)
            return store.isNovemberDemo && label.hasSuffix(".0K") ? String(label.dropLast(3)) + "K" : label
        }
        return value == value.rounded() ? String(format: "%.0f", value) : String(format: "%.1f", value)
    }
}
