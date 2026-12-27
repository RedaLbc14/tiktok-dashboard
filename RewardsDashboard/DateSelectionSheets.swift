import SwiftUI
import UIKit

/// Calendar controls use civil date IDs. The store chooses the local J−1;
/// arithmetic on an already chosen ID does not depend on a UTC clock instant.
private struct CalendarSelectionLimit {
    let year: Int
    let month: Int

    init(_ dateID: String) {
        let parts = dateID.split(separator: "-").compactMap { Int($0) }
        year = min(2199, max(1900, parts.first ?? 2025))
        month = parts.count > 1 ? min(12, max(1, parts[1])) : 1
    }

    var years: [Int] { Array(min(2025, year)...year) }
    func lastMonth(in selectedYear: Int) -> Int { selectedYear >= year ? month : 12 }
    func boundedYear(_ selectedYear: Int) -> Int { min(max(selectedYear, years[0]), year) }
    func boundedMonth(_ selectedMonth: Int, in selectedYear: Int) -> Int {
        min(max(selectedMonth, 1), lastMonth(in: selectedYear))
    }
}

private struct SheetTopCorners: Shape {
    func path(in rect: CGRect) -> Path {
        Path(UIBezierPath(roundedRect: rect, byRoundingCorners: [.topLeft, .topRight], cornerRadii: CGSize(width: 14, height: 14)).cgPath)
    }
}

private struct SheetCloseButton: View {
    @Environment(\.dashboardViewport) private var viewport
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Canvas { context, _ in
                var path = Path()
                path.move(to: CGPoint(x: 16.333, y: 16.333))
                path.addLine(to: CGPoint(x: 25.667, y: 25.667))
                path.move(to: CGPoint(x: 25.667, y: 16.333))
                path.addLine(to: CGPoint(x: 16.333, y: 25.667))
                context.stroke(path, with: .color(.black), style: StrokeStyle(lineWidth: 2, lineCap: .square))
            }.frame(width: 42, height: 42)
        }.accessibilityLabel("Fermer")
    }
}

struct MonthSelectionSheet: View {
    @Environment(\.dashboardViewport) private var viewport
    @ObservedObject var store: RewardsStore
    var close: () -> Void
    @State private var month: Int
    @State private var year: Int

    init(store: RewardsStore, close: @escaping () -> Void) {
        self.store = store
        self.close = close
        let limit = CalendarSelectionLimit(store.effectiveReferenceDate)
        let year = limit.boundedYear(store.selectedYear)
        _month = State(initialValue: limit.boundedMonth(store.selectedMonth, in: year))
        _year = State(initialValue: year)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            SheetTopCorners().fill(.white)
            Text(store.period == .year ? "Sélectionne une année" : "Sélectionne un mois")
                .font(DashboardStyle.font(16.9, weight: .bold))
                .dashboardPosition(x: 45, y: 10.667, width: 338 + viewport.extraWidth, height: 23, alignment: .center)
            SheetCloseButton(action: close).position(x: viewport.trailing(400), y: 22)
            RoundedRectangle(cornerRadius: 10).fill(DashboardStyle.inactive)
                .dashboardPosition(x: 32, y: 124, width: 364 + viewport.extraWidth, height: 40)
            MonthWheel(month: $month, year: $year, yearOnly: store.period == .year,
                       referenceDate: store.effectiveReferenceDate)
                .dashboardPosition(x: 16.333, y: 44, width: 396 + viewport.extraWidth, height: 200)
                .accessibilityIdentifier("monthPicker")
            Button {
                let limit = CalendarSelectionLimit(store.effectiveReferenceDate)
                let selectedYear = limit.boundedYear(year)
                store.selectedYear = selectedYear
                store.selectedMonth = limit.boundedMonth(month, in: selectedYear)
                close()
            } label: {
                Text("Confirmer").font(DashboardStyle.font(16, weight: .semibold)).foregroundStyle(.white)
                    .offset(y: 0.333)
                    .frame(width: 396 + viewport.extraWidth, height: 48)
                    .background(DashboardStyle.pink, in: RoundedRectangle(cornerRadius: 10))
            }.dashboardPosition(x: 16, y: 260, width: 396 + viewport.extraWidth, height: 48)
                .accessibilityIdentifier("confirmMonth")
        }
        .onChange(of: store.effectiveReferenceDate) { _, _ in
            let limit = CalendarSelectionLimit(store.effectiveReferenceDate)
            year = limit.boundedYear(year)
            month = limit.boundedMonth(month, in: year)
        }
    }
}

private struct MonthWheel: UIViewRepresentable {
    @Environment(\.dashboardViewport) private var viewport
    @Binding var month: Int
    @Binding var year: Int
    var yearOnly: Bool
    var referenceDate: String
    private var limit: CalendarSelectionLimit { CalendarSelectionLimit(referenceDate) }
    private var years: [Int] { limit.years }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> FlatMonthWheelView {
        let view = FlatMonthWheelView()
        view.onMonthChanged = { index in
            let parent = context.coordinator.parent
            parent.month = parent.limit.boundedMonth(index + 1, in: parent.year)
        }
        view.onYearChanged = { index in
            let parent = context.coordinator.parent
            guard parent.years.indices.contains(index) else { return }
            let nextYear = parent.years[index]
            parent.year = nextYear
            parent.month = parent.limit.boundedMonth(parent.month, in: nextYear)
        }
        configure(view)
        return view
    }

    func updateUIView(_ view: FlatMonthWheelView, context: Context) {
        context.coordinator.parent = self
        configure(view)
    }

    private func configure(_ view: FlatMonthWheelView) {
        let selectedYear = limit.boundedYear(year)
        view.configure(month: limit.boundedMonth(month, in: selectedYear) - 1,
                       year: years.firstIndex(of: selectedYear) ?? 0,
                       years: years.map { String($0) }, lastMonth: limit.lastMonth(in: selectedYear),
                       yearOnly: yearOnly)
    }

    final class Coordinator {
        var parent: MonthWheel
        init(_ parent: MonthWheel) { self.parent = parent }
    }
}

/// Flat, independently scrolling columns match the reference's five unwarped
/// rows while retaining native drag, deceleration, snapping and VoiceOver.
private final class FlatMonthWheelView: UIView {
    private let monthColumn = FlatWheelColumn(values: RewardsStore.monthNames, accessibilityName: "Mois", dimsUnselected: true)
    private let yearColumn = FlatWheelColumn(values: [], accessibilityName: "Année", dimsUnselected: false)
    private var yearOnly = false
    var onMonthChanged: ((Int) -> Void)?
    var onYearChanged: ((Int) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        clipsToBounds = true
        addSubview(monthColumn)
        addSubview(yearColumn)
        monthColumn.accessibilityIdentifier = "monthColumn"
        yearColumn.accessibilityIdentifier = "yearColumn"
        monthColumn.onSelection = { [weak self] in self?.onMonthChanged?($0) }
        yearColumn.onSelection = { [weak self] in self?.onYearChanged?($0) }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(month: Int, year: Int, years: [String], lastMonth: Int, yearOnly: Bool) {
        self.yearOnly = yearOnly
        monthColumn.isHidden = yearOnly
        monthColumn.setValues(Array(RewardsStore.monthNames.prefix(lastMonth)), selected: month)
        yearColumn.setValues(years, selected: year)
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let columnWidth = bounds.width / 2
        monthColumn.frame = CGRect(x: 0, y: 0, width: columnWidth, height: bounds.height)
        yearColumn.frame = CGRect(x: yearOnly ? 0 : columnWidth, y: 0, width: yearOnly ? bounds.width : columnWidth, height: bounds.height)
    }
}

private final class FlatWheelColumn: UIScrollView, UIScrollViewDelegate {
    private var values: [String]
    private let dimsUnselected: Bool
    private var labels: [UILabel] = []
    private var selectedIndex = 0
    private var needsInitialPosition = true
    private var isPositioning = false
    private var lastViewportHeight: CGFloat = 0
    private let rowHeight: CGFloat = 40
    var onSelection: ((Int) -> Void)?

    init(values: [String], accessibilityName: String, dimsUnselected: Bool) {
        self.values = values
        self.dimsUnselected = dimsUnselected
        super.init(frame: .zero)
        backgroundColor = .clear
        delegate = self
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never
        decelerationRate = .fast
        isAccessibilityElement = true
        accessibilityLabel = accessibilityName
        accessibilityTraits = [.adjustable]
        rebuildLabels()
        updateColors()
    }

    private func rebuildLabels() {
        labels.forEach { $0.removeFromSuperview() }
        labels.removeAll(keepingCapacity: true)
        for value in values {
            let label = UILabel()
            label.text = value
            label.font = UIFont(name: "TikTokSans16pt-Regular", size: 17)
            label.textAlignment = .center
            label.backgroundColor = .clear
            label.isAccessibilityElement = false
            labels.append(label)
            addSubview(label)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        isPositioning = true
        defer { isPositioning = false }
        for (index, label) in labels.enumerated() {
            label.frame = CGRect(x: 0, y: CGFloat(index) * rowHeight + 0.333, width: bounds.width, height: rowHeight)
        }
        let inset = max(0, (bounds.height - rowHeight) / 2)
        let expectedInset = UIEdgeInsets(top: inset, left: 0, bottom: inset, right: 0)
        if contentInset != expectedInset { contentInset = expectedInset }
        let expectedContentSize = CGSize(width: bounds.width, height: CGFloat(values.count) * rowHeight)
        if contentSize != expectedContentSize { contentSize = expectedContentSize }
        if needsInitialPosition || lastViewportHeight != bounds.height {
            lastViewportHeight = bounds.height
            needsInitialPosition = false
            setContentOffset(CGPoint(x: 0, y: offset(for: selectedIndex)), animated: false)
        }
    }

    func select(index: Int) {
        guard !values.isEmpty else { return }
        let next = min(max(index, 0), values.count - 1)
        guard next != selectedIndex || needsInitialPosition else { return }
        selectedIndex = next
        updateColors()
        if bounds.height > 0 && !isDragging && !isDecelerating {
            needsInitialPosition = false
            setContentOffset(CGPoint(x: 0, y: offset(for: next)), animated: false)
        }
    }

    /// Rebuild only when a boundary changes the available rows. Ordinary view
    /// updates leave the native drag, deceleration and snap animation intact.
    func setValues(_ nextValues: [String], selected index: Int) {
        guard values != nextValues else { select(index: index); return }
        isPositioning = true
        values = nextValues
        selectedIndex = values.isEmpty ? 0 : min(max(index, 0), values.count - 1)
        rebuildLabels()
        updateColors()
        needsInitialPosition = true
        isPositioning = false
        setNeedsLayout()
    }

    private func offset(for index: Int) -> CGFloat { CGFloat(index) * rowHeight - max(0, (bounds.height - rowHeight) / 2) }

    private func nearestIndex(to offset: CGFloat) -> Int {
        guard !values.isEmpty else { return 0 }
        return min(max(Int(((offset + max(0, (bounds.height - rowHeight) / 2)) / rowHeight).rounded()), 0), values.count - 1)
    }

    private func updateColors() {
        for (index, label) in labels.enumerated() {
            label.textColor = !dimsUnselected || index == selectedIndex ? .black : UIColor(red: 133 / 255, green: 133 / 255, blue: 133 / 255, alpha: 1)
        }
        accessibilityValue = values.indices.contains(selectedIndex) ? values[selectedIndex] : ""
        isUserInteractionEnabled = !values.isEmpty
    }

    private func commit(index: Int) {
        guard !values.isEmpty else { return }
        selectedIndex = min(max(index, 0), values.count - 1)
        updateColors()
        onSelection?(selectedIndex)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard !isPositioning else { return }
        let centered = nearestIndex(to: contentOffset.y)
        guard centered != selectedIndex else { return }
        selectedIndex = centered
        updateColors()
    }

    func scrollViewWillEndDragging(_ scrollView: UIScrollView, withVelocity velocity: CGPoint, targetContentOffset: UnsafeMutablePointer<CGPoint>) {
        let target = nearestIndex(to: targetContentOffset.pointee.y)
        targetContentOffset.pointee.y = offset(for: target)
        commit(index: target)
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate { snapToNearestRow() }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { snapToNearestRow() }

    private func snapToNearestRow() {
        let index = nearestIndex(to: contentOffset.y)
        setContentOffset(CGPoint(x: 0, y: offset(for: index)), animated: true)
        commit(index: index)
    }

    override func accessibilityIncrement() { adjustSelection(by: 1) }
    override func accessibilityDecrement() { adjustSelection(by: -1) }

    private func adjustSelection(by delta: Int) {
        guard !values.isEmpty else { return }
        let index = min(max(selectedIndex + delta, 0), values.count - 1)
        setContentOffset(CGPoint(x: 0, y: offset(for: index)), animated: true)
        commit(index: index)
    }
}

struct DateRangeSheet: View {
    @Environment(\.dashboardViewport) private var viewport
    @ObservedObject var store: RewardsStore
    var close: () -> Void
    var allStartDate: String? = nil
    @State private var start: String?
    @State private var end: String?
    @State private var preset: String?

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                SheetTopCorners().fill(.white)
                Text(viewport.canvasWidth >= 440 ? "Sélectionne une plage de da..." : "Sélectionne une plage de d...")
                    .font(DashboardStyle.font(16.9, weight: .bold))
                    .dashboardPosition(x: 48 + viewport.extraWidth / 2, y: 14.667, width: 332, height: 23, alignment: .center)
                    .offset(x: viewport.canvasWidth >= 440 ? 1.0 / 3 : 0, y: viewport.canvasWidth >= 440 ? -1.0 / 3 : 0)
                SheetCloseButton(action: close).position(x: viewport.trailing(400), y: 26)
                HStack(spacing: 8) {
                    presetButton("7 derniers jours", width: 128, id: "7")
                    presetButton("30 derniers jours", width: viewport.canvasWidth >= 440 ? 138.333333 : 138.667, id: "30")
                    presetButton("Toutes les dates", width: viewport.canvasWidth >= 440 ? 133.666667 : 138.667, id: "all")
                }.dashboardPosition(x: 16, y: 52.333, width: viewport.canvasWidth >= 440 ? 416 : 421.334, height: 32)
                HStack(spacing: 0) {
                    ForEach(["dim", "lun", "mar", "mer", "jeu", "ven", "sam"], id: \.self) { day in
                        Text(day).font(DashboardStyle.font(13.333)).foregroundStyle(DashboardStyle.secondary)
                            .frame(width: (396 + viewport.extraWidth) / 7, height: 27)
                    }
                }.dashboardPosition(x: 16, y: 103, width: 396 + viewport.extraWidth, height: 27)
                CalendarScroll(start: start, end: end, referenceDate: store.effectiveReferenceDate, select: selectDay)
                    .dashboardPosition(x: 0, y: 136.667, width: viewport.canvasWidth, height: geometry.size.height - 247 - viewport.bottomAdjustment)
                Rectangle().fill(Color(hex: 0xE8E8E8)).frame(width: viewport.canvasWidth, height: 0.333)
                    .position(x: viewport.centerX, y: 136.5)
                Rectangle().fill(Color(hex: 0xE8E8E8)).frame(width: viewport.canvasWidth, height: 0.333)
                    .position(x: viewport.centerX, y: geometry.size.height - 110.333 - viewport.bottomAdjustment)
                Button {
                    guard canConfirm, let start, let end else { return }
                    store.customStart = start
                    store.customEnd = end
                    store.rollingDatePreset = preset
                    store.period = .custom
                    close()
                } label: {
                    Text("Confirmer").font(DashboardStyle.font(16, weight: .semibold)).foregroundStyle(.white)
                        .offset(y: 0.333)
                        .frame(width: 396 + viewport.extraWidth, height: 48)
                        .background(canConfirm ? DashboardStyle.pink : Color(hex: 0xFEAABB), in: RoundedRectangle(cornerRadius: 10))
                }
                .disabled(!canConfirm)
                .dashboardPosition(x: 16, y: geometry.size.height - 94 - viewport.bottomAdjustment, width: 396 + viewport.extraWidth, height: 48)
                .accessibilityIdentifier("confirmDateRange")
            }
        }
        .onAppear {
            let args = ProcessInfo.processInfo.arguments
            if let index = args.firstIndex(of: "-reference-preset"), args.indices.contains(index + 1) { setPreset(args[index + 1]) }
        }
        .onChange(of: store.effectiveReferenceDate) { _, referenceDate in
            if let preset { setPreset(preset) }
            else {
                // Preserve the user's in-progress absolute selection. A clock or
                // time-zone correction can only clamp newly unavailable days.
                if let start, start > referenceDate { self.start = referenceDate }
                if let end, end > referenceDate { self.end = referenceDate }
            }
        }
        .onChange(of: allStartDate) { _, _ in
            if preset == "all" { setPreset("all") }
        }
    }

    private var canConfirm: Bool {
        guard let start, let end, start <= end, end <= store.effectiveReferenceDate,
              let first = RewardsStore.date(start), let last = RewardsStore.date(end) else { return false }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let days = calendar.dateComponents([.day], from: first, to: last).day ?? Int.max
        return days < RewardsStore.maximumCustomRangeDays
    }

    private func presetButton(_ title: String, width: CGFloat, id: String) -> some View {
        Button { setPreset(id) } label: {
            Text(title).font(.custom("TikTokSans12pt-SemiBold", fixedSize: 13.666667))
                .foregroundStyle(preset == id ? .white : Color(hex: 0x545454))
                .frame(width: width, height: 32)
                .background(preset == id ? .black : DashboardStyle.inactive, in: Capsule())
                .contentShape(Rectangle())
        }.accessibilityIdentifier("datePreset-\(id)")
    }

    private func setPreset(_ value: String) {
        guard ["7", "30", "all"].contains(value),
              let last = RewardsStore.date(store.effectiveReferenceDate) else { return }
        preset = value
        end = store.effectiveReferenceDate
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        if value == "all" {
            let monthStart = String(store.effectiveReferenceDate.prefix(7)) + "-01"
            let firstAvailable = store.entries.map(\.id).filter { $0 <= store.effectiveReferenceDate }.min()
            let usesDatedFixture = store.isNovemberDemo || store.referenceDateOverride != nil
            let proposed = allStartDate ?? (usesDatedFixture ? firstAvailable ?? monthStart : "2025-01-01")
            let earliestAllowed = RewardsStore.dateID(calendar.date(byAdding: .day,
                value: -(RewardsStore.maximumCustomRangeDays - 1), to: last)!)
            let validStart = RewardsStore.date(proposed) != nil ? proposed : monthStart
            start = min(store.effectiveReferenceDate, max(earliestAllowed, validStart))
        }
        else {
            start = RewardsStore.dateID(calendar.date(byAdding: .day, value: value == "7" ? -6 : -29, to: last)!)
        }
    }

    private func selectDay(_ id: String) {
        guard id <= store.effectiveReferenceDate, RewardsStore.date(id) != nil else { return }
        preset = nil
        if let selectedStart = start, end == nil {
            start = min(selectedStart, id)
            end = max(selectedStart, id)
        } else { start = id; end = nil }
    }
}

private struct CalendarScroll: UIViewRepresentable {
    @Environment(\.dashboardViewport) private var viewport
    var start: String?
    var end: String?
    var referenceDate: String
    var select: (String) -> Void
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> UIScrollView {
        let scroll = UIScrollView()
        scroll.backgroundColor = .white
        scroll.showsHorizontalScrollIndicator = false
        scroll.showsVerticalScrollIndicator = true
        scroll.contentInsetAdjustmentBehavior = .never
        let host = UIHostingController(rootView: AnyView(CalendarMonths(start: start, end: end, referenceDate: referenceDate, select: select).environment(\.dashboardViewport, viewport)))
        host.view.backgroundColor = .white
        host.view.frame = CGRect(x: 0, y: 0, width: viewport.canvasWidth, height: CalendarMonths.totalHeight(until: referenceDate))
        scroll.addSubview(host.view)
        scroll.contentSize = host.view.frame.size
        context.coordinator.host = host
        scroll.contentOffset = CGPoint(x: 0, y: initialOffset())
        return scroll
    }
    func updateUIView(_ uiView: UIScrollView, context: Context) {
        guard let host = context.coordinator.host else { return }
        let previousOffset = uiView.contentOffset
        host.rootView = AnyView(CalendarMonths(start: start, end: end, referenceDate: referenceDate, select: select).environment(\.dashboardViewport, viewport))
        let height = CalendarMonths.totalHeight(until: referenceDate)
        let size = CGSize(width: viewport.canvasWidth, height: height)
        if host.view.frame.size != size || uiView.contentSize != size {
            host.view.frame = CGRect(origin: .zero, size: size)
            uiView.contentSize = size
            // New months are appended. Keep the currently visible historical
            // rows in place instead of jumping back to the newest month.
            let minimumY = -uiView.adjustedContentInset.top
            let maximumY = max(minimumY, height - uiView.bounds.height + uiView.adjustedContentInset.bottom)
            let preserved = CGPoint(x: previousOffset.x, y: min(max(previousOffset.y, minimumY), maximumY))
            if uiView.contentOffset != preserved { uiView.setContentOffset(preserved, animated: false) }
        }
    }

    private func initialOffset() -> CGFloat {
        let limit = CalendarSelectionLimit(referenceDate)
        guard let monthStart = RewardsStore.date(String(format: "%04d-%02d-01", limit.year, limit.month)) else { return 0 }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        guard let previous = calendar.date(byAdding: .month, value: -1, to: monthStart) else { return 0 }
        let year = calendar.component(.year, from: previous)
        let month = calendar.component(.month, from: previous)
        let months = CalendarMonths.months(until: referenceDate)
        guard months.contains(where: { $0.year == year && $0.month == month }) else { return 0 }
        let previousHeight = months.filter { $0.year < year || ($0.year == year && $0.month < month) }
            .reduce(CGFloat.zero) { $0 + $1.height }
        return previousHeight + 167 - (viewport.calendarSheetHeight - 676) - (viewport.canvasWidth >= 440 ? 1.0 / 3 : 0)
    }
    final class Coordinator {
        var host: UIHostingController<AnyView>?
    }
}

@MainActor
private struct CalendarMonth {
    var year: Int
    var month: Int
    var id: String { "\(year)-\(month)" }
    var startOffset: Int {
        let date = RewardsStore.date(String(format: "%04d-%02d-01", year, month))!
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar.component(.weekday, from: date) - 1
    }
    var days: Int { RewardsStore.daysInMonth(year: year, month: month) }
    var rows: Int { (startOffset + days + 6) / 7 }
    var height: CGFloat { 42 + CGFloat(rows) * 50 }
}

private struct CalendarMonths: View {
    @Environment(\.dashboardViewport) private var viewport
    var start: String?
    var end: String?
    var referenceDate: String
    var select: (String) -> Void
    static func months(until referenceDate: String) -> [CalendarMonth] {
        let limit = CalendarSelectionLimit(referenceDate)
        return limit.years.flatMap { year in
            (1...limit.lastMonth(in: year)).map { CalendarMonth(year: year, month: $0) }
        }
    }
    static func totalHeight(until referenceDate: String) -> CGFloat {
        months(until: referenceDate).reduce(0) { $0 + $1.height } + 80
    }
    var body: some View {
        VStack(spacing: 0) {
            ForEach(Self.months(until: referenceDate), id: \.id) { month in
                VStack(spacing: 0) {
                    Text("\(RewardsStore.monthNames[month.month - 1]) \(String(month.year))")
                        .font(DashboardStyle.font(16)).offset(y: 0.333).frame(height: 42)
                    VStack(spacing: 0) {
                        ForEach(0..<month.rows, id: \.self) { row in
                            HStack(spacing: 0) {
                                ForEach(0..<7, id: \.self) { column in
                                    let day = row * 7 + column - month.startOffset + 1
                                    if day > 0 && day <= month.days {
                                        dateCell(day: day, month: month)
                                    } else { Color.clear.frame(width: (396 + viewport.extraWidth) / 7, height: 50) }
                                }
                            }
                        }
                    }.padding(.horizontal, 16)
                }.frame(height: month.height)
            }
        }.frame(width: viewport.canvasWidth, height: Self.totalHeight(until: referenceDate), alignment: .top)
    }

    private func dateCell(day: Int, month: CalendarMonth) -> some View {
        let id = String(format: "%04d-%02d-%02d", month.year, month.month, day)
        let isEndpoint = id == start || id == end
        let isRange = start != nil && end != nil && id >= start! && id <= end!
        let disabled = id > referenceDate
        return Button { if !disabled { select(id) } } label: {
            ZStack {
                if isRange {
                    Rectangle().fill(Color(hex: 0xFFF0F3)).frame(width: (396 + viewport.extraWidth) / 7, height: 40)
                        .mask(alignment: .leading) {
                            Rectangle().frame(width: isEndpoint && start != end ? 396 / 14 : (396 + viewport.extraWidth) / 7)
                                .offset(x: id == start && start != end ? 396 / 14 : 0)
                        }
                }
                if isEndpoint { Circle().fill(DashboardStyle.pink).frame(width: 40, height: 40) }
                else if id == referenceDate && start == nil {
                    Circle().stroke(Color(hex: 0xD4D4D4), lineWidth: 1).frame(width: 41, height: 41)
                }
                Text("\(day)").font(DashboardStyle.font(16, weight: .semibold))
                    .foregroundStyle(isEndpoint ? .white : disabled ? Color(hex: 0xA7A7A7) : .black)
                    .offset(y: 0.333)
            }.frame(width: (396 + viewport.extraWidth) / 7, height: 50)
        }.buttonStyle(.plain)
            .allowsHitTesting(!disabled)
            .accessibilityIdentifier("calendar-\(id)")
            .accessibilityLabel(RewardsStore.displayDate(id) + (disabled ? ", indisponible" : ""))
    }
}
