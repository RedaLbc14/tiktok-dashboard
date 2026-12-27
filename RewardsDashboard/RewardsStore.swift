import Foundation
import Combine

enum DashboardPeriod: String, Codable, CaseIterable, Identifiable {
    case month, year, custom
    var id: String { rawValue }
    var title: String {
        switch self { case .month: "Par mois"; case .year: "Par an"; case .custom: "Personnalisé" }
    }
}

struct RewardEntry: Identifiable, Codable, Equatable {
    var id: String
    var standard: Double
    var additional: Double
    var total: Double { Self.money(standard + additional) }
    static func money(_ value: Double) -> Double { (value * 100).rounded() / 100 }
}

@MainActor
final class RewardsStore: ObservableObject {
    @Published var entries: [RewardEntry] { didSet { persist() } }
    @Published var period: DashboardPeriod = .month { didSet {
        if period != .custom, rollingDatePreset != nil { rollingDatePreset = nil }
        keepLiveSelectionInBounds()
        persist()
    } }
    @Published var selectedYear: Int = 2026 { didSet { persist() } }
    @Published var selectedMonth: Int = 3 { didSet { persist() } }
    @Published var customStart = "2026-10-23" { didSet { persist() } }
    @Published var customEnd = "2026-10-29" { didSet { persist() } }
    @Published var referenceStatusBar = true { didSet { persist() } }
    @Published var showComparison = false { didSet { persist() } }
    @Published var referenceDateOverride: String? { didSet { persist() } }
    @Published var annualEndMonthOverride: Int? { didSet { persist() } }
    @Published var referenceProfile = "original" { didSet { persist() } }

    @Published var rollingDatePreset: String? { didSet { persist() } }
    @Published private(set) var liveTodayID: String? { didSet { cachedPeriodValues = nil } }

    static let referenceDate = "2026-10-29"
    static let novemberDemoDate = "2026-11-29"
    let isNovemberDemo: Bool
    var isLiveCalendar: Bool { liveTodayID != nil }
    private var limitsToAvailableDates: Bool { isLiveCalendar || isNovemberDemo }
    var currentDateID: String { liveTodayID ?? DashboardCalendar.offsetDay(effectiveReferenceDate, by: 1) }
    var effectiveReferenceDate: String {
        if isNovemberDemo { return Self.novemberDemoDate }
        return liveTodayID.map { DashboardCalendar.offsetDay($0, by: -1) } ?? referenceDateOverride ?? Self.referenceDate
    }
    var shortReferenceDate: String { Self.shortDisplayDate(effectiveReferenceDate) }
    var showingLatestMonth: Bool { period == .month && selectedYear == referenceYear && selectedMonth == referenceMonth }
    var latestDayEntry: RewardEntry? { entries.first { $0.id == effectiveReferenceDate } }

    var latestIncrease: Double { latestDayEntry?.total ?? 0 }
    var latestIncreaseDateLabel: String { shortReferenceDate }

    var effectiveAnnualEndMonth: Int? {
        if isNovemberDemo { return selectedYear == referenceYear ? referenceMonth - 1 : nil }
        guard isLiveCalendar else { return selectedYear == referenceYear ? annualEndMonthOverride : nil }
        let todayYear = Int(currentDateID.prefix(4)) ?? referenceYear
        let todayMonth = Int(currentDateID.dropFirst(5).prefix(2)) ?? referenceMonth
        if selectedYear < todayYear { return 12 }
        if selectedYear > todayYear { return 0 }
        return todayMonth - 1
    }

    /// Advancing the calendar changes the viewing window, never the dated data.
    func useLiveCalendar(now: Date = Date(), timeZone: TimeZone = .autoupdatingCurrent,
                         selectCurrentPeriod: Bool = false) {
        guard !isNovemberDemo else { return }
        let today = DashboardCalendar.dayID(for: now, timeZone: timeZone)
        guard today != liveTodayID || selectCurrentPeriod else { return }
        let oldYear = referenceYear, oldMonth = referenceMonth
        let followedMonth = selectedYear == oldYear && selectedMonth == oldMonth
        let followedYear = selectedYear == oldYear
        isRestoring = true
        liveTodayID = today
        if period == .month && (selectCurrentPeriod || followedMonth) {
            selectedYear = referenceYear; selectedMonth = referenceMonth
        } else if period == .year && (selectCurrentPeriod || followedYear) {
            selectedYear = referenceYear
            if selectCurrentPeriod || followedMonth { selectedMonth = referenceMonth }
        }
        if period == .custom, let preset = rollingDatePreset {
            customEnd = effectiveReferenceDate
            if preset == "all" {
                customStart = min(customStart, entries.map(\.id).min() ?? customStart)
                customStart = min(customStart, customEnd)
            } else {
                customStart = DashboardCalendar.offsetDay(customEnd, by: preset == "7" ? -6 : -29)
            }
        } else if period == .custom, customEnd > effectiveReferenceDate {
            customEnd = effectiveReferenceDate
            customStart = min(customStart, customEnd)
        }
        isRestoring = false
        persist()
    }
    private func keepLiveSelectionInBounds() {
        guard limitsToAvailableDates else { return }
        if selectedYear > referenceYear || (selectedYear == referenceYear && selectedMonth > referenceMonth) {
            selectedYear = referenceYear; selectedMonth = referenceMonth
        }
        if customEnd > effectiveReferenceDate {
            customEnd = effectiveReferenceDate
            customStart = min(customStart, customEnd)
        }
    }

    private func selectLatestWindowAfterReset() {
        guard isLiveCalendar else { return }
        selectedYear = referenceYear; selectedMonth = referenceMonth
        customEnd = effectiveReferenceDate
        customStart = DashboardCalendar.offsetDay(customEnd, by: -6)
    }

    static let maximumCustomRangeDays = 3660
    static let monthNames = ["janvier", "février", "mars", "avril", "mai", "juin", "juillet", "août", "septembre", "octobre", "novembre", "décembre"]
    static let shortMonthNames = ["janv.", "févr.", "mars", "avr.", "mai", "juin", "juil.", "août", "sept.", "oct.", "nov.", "déc."]
    private static let storageKey = "RewardsDashboard.snapshot.v1"
    private static let maximumAmount = 1_000_000_000.0
    private var isRestoring = false
    private let defaults: UserDefaults?
    private struct PeriodValues {
        let entries: [RewardEntry]
        let standard: Double
        let additional: Double
        let maximum: Double
    }
    private var cachedPeriodValues: PeriodValues?
    private static var calendar: Calendar {
        var result = Calendar(identifier: .gregorian)
        result.timeZone = TimeZone(secondsFromGMT: 0)!
        return result
    }

    init(defaults: UserDefaults? = .standard, loadSaved: Bool = true, novemberDemo: Bool = false) {
        self.defaults = novemberDemo ? nil : defaults
        isNovemberDemo = novemberDemo
        entries = novemberDemo ? Self.novemberDemoEntries() : Self.referenceEntries()
        if novemberDemo {
            selectedMonth = 11
            customStart = "2026-11-01"
            customEnd = Self.novemberDemoDate
            referenceStatusBar = false
        } else if loadSaved, let data = defaults?.data(forKey: Self.storageKey),
           let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data),
           (try? Self.validate(snapshot)) != nil {
            apply(snapshot)
        }
    }

    var visibleEntries: [RewardEntry] {
        periodValues.entries
    }

    private var periodValues: PeriodValues {
        if let cachedPeriodValues { return cachedPeriodValues }
        let values = StudioMotionProbe.measure("visibleEntries") { computeVisibleEntries() }
        let standard = Self.sum(values.map(\.standard))
        let additional = Self.sum(values.map(\.additional))
        let top = values.map(\.total).max() ?? 0
        let maximum: Double
        if isNovemberDemo { maximum = StudioChartLayout.maximum(values) }
        else if top <= 0 { maximum = 3 }
        else if referenceProfile != "original" { maximum = ceil(top * 1.1 / 3) * 3 }
        else { maximum = ceil(top / 0.90 / 3) * 3 }
        let result = PeriodValues(entries: values, standard: standard, additional: additional, maximum: maximum)
        cachedPeriodValues = result
        return result
    }

    private func computeVisibleEntries() -> [RewardEntry] {
        switch period {
        case .month:
            let prefix = String(format: "%04d-%02d-", selectedYear, selectedMonth)
            let count = Self.daysInMonth(year: selectedYear, month: selectedMonth)
            let byID = Dictionary(entries.filter { $0.id.hasPrefix(prefix) && (!limitsToAvailableDates || $0.id <= effectiveReferenceDate) }.map { ($0.id, $0) }, uniquingKeysWith: { _, new in new })
            return (1...count).map { day in
                let id = prefix + String(format: "%02d", day)
                return byID[id] ?? RewardEntry(id: id, standard: 0, additional: 0)
            }
        case .year:
            return (1...12).map { month in
                let prefix = String(format: "%04d-%02d-", selectedYear, month)
                if let endMonth = effectiveAnnualEndMonth, month > endMonth {
                    return RewardEntry(id: prefix + "01", standard: 0, additional: 0)
                }
                let values = entries.filter { $0.id.hasPrefix(prefix) && (!limitsToAvailableDates || $0.id <= effectiveReferenceDate) }
                return RewardEntry(id: prefix + "01", standard: Self.sum(values.map(\.standard)),
                                   additional: Self.sum(values.map(\.additional)))
            }
        case .custom:
            guard let start = Self.date(customStart), let end = Self.date(customEnd), start <= end else { return [] }
            let count = (Self.calendar.dateComponents([.day], from: start, to: end).day ?? 0) + 1
            guard count <= Self.maximumCustomRangeDays else { return [] }
            let byID = Dictionary(entries.filter { !limitsToAvailableDates || $0.id <= effectiveReferenceDate }.map { ($0.id, $0) }, uniquingKeysWith: { _, new in new })
            return (0..<count).compactMap { offset in
                guard let date = Self.calendar.date(byAdding: .day, value: offset, to: start) else { return nil }
                let id = Self.dateID(date)
                return byID[id] ?? RewardEntry(id: id, standard: 0, additional: 0)
            }
        }
    }

    var standardTotal: Double { periodValues.standard }
    var additionalTotal: Double { periodValues.additional }
    var total: Double { RewardEntry.money(standardTotal + additionalTotal) }
    var periodTitle: String {
        switch period {
        case .month: "\(Self.shortMonthNames[min(max(selectedMonth, 1), 12) - 1]) \(selectedYear)"
        case .year: "\(selectedYear)"
        case .custom: "Personnalisé"
        }
    }
    var dateRangeTitle: String {
        switch period {
        case .month:
            let first = String(format: "%04d-%02d-01", selectedYear, selectedMonth)
            var lastDay = Self.daysInMonth(year: selectedYear, month: selectedMonth)
            if selectedYear == referenceYear && selectedMonth == referenceMonth {
                let latestEditedDay = entries.filter { $0.id.hasPrefix(String(format: "%04d-%02d-", selectedYear, selectedMonth)) && $0.total > 0 }
                    .compactMap { Int($0.id.suffix(2)) }.max() ?? referenceDay
                lastDay = limitsToAvailableDates ? referenceDay : max(referenceDay, latestEditedDay)
            }
            let last = String(format: "%04d-%02d-%02d", selectedYear, selectedMonth, lastDay)
            return "\(Self.displayDate(first)) - \(Self.displayDate(last))"
        case .year:
            if isLiveCalendar || isNovemberDemo, let endMonth = effectiveAnnualEndMonth {
                if endMonth == 0 { return "1 janv. \(selectedYear) - \(Self.displayDate(effectiveReferenceDate))" }
                let day = Self.daysInMonth(year: selectedYear, month: endMonth)
                return "1 janv. \(selectedYear) - \(day) \(Self.shortMonthNames[endMonth - 1]) \(selectedYear)"
            }
            var endMonth = selectedYear == referenceYear ? max(1, referenceMonth - 1) : 12
            if let annualEndMonthOverride, selectedYear == referenceYear {
                endMonth = annualEndMonthOverride
            } else if selectedYear == referenceYear {
                let latestEditedMonth = entries.filter { $0.id.hasPrefix(String(format: "%04d-", selectedYear)) && $0.total > 0 }
                    .compactMap { Int($0.id.split(separator: "-")[1]) }.max() ?? endMonth
                endMonth = max(endMonth, latestEditedMonth)
            }
            let lastDay = Self.daysInMonth(year: selectedYear, month: endMonth)
            return "1 janv. \(selectedYear) - \(lastDay) \(Self.shortMonthNames[endMonth - 1]) \(selectedYear)"
        case .custom:
            return "\(Self.displayDate(customStart)) - \(Self.displayDate(limitsToAvailableDates ? min(customEnd, effectiveReferenceDate) : customEnd))"
        }
    }
    var chartMaximum: Double {
        periodValues.maximum
    }
    var canMoveForward: Bool {
        if period == .year { return selectedYear < referenceYear }
        if period == .month { return selectedYear < referenceYear || (selectedYear == referenceYear && selectedMonth < referenceMonth) }
        return customEnd < effectiveReferenceDate
    }

    var referenceYear: Int { Int(effectiveReferenceDate.prefix(4)) ?? 2026 }
    var referenceMonth: Int { Int(effectiveReferenceDate.dropFirst(5).prefix(2)) ?? 10 }
    var referenceDay: Int { Int(effectiveReferenceDate.suffix(2)) ?? 29 }

    func movePeriod(_ direction: Int) {
        if limitsToAvailableDates && direction > 0 && !canMoveForward { return }
        if period == .year { selectedYear = min(max(selectedYear + direction, 1900), 2199); return }
        if period == .custom,
           let start = Self.date(customStart), let end = Self.date(customEnd) {
            let days = (Self.calendar.dateComponents([.day], from: start, to: end).day ?? 0) + 1
            isRestoring = true
            rollingDatePreset = nil
            customStart = Self.dateID(Self.calendar.date(byAdding: .day, value: days * direction, to: start)!)
            customEnd = Self.dateID(Self.calendar.date(byAdding: .day, value: days * direction, to: end)!)
            if limitsToAvailableDates, customEnd > effectiveReferenceDate {
                customEnd = effectiveReferenceDate
                customStart = DashboardCalendar.offsetDay(customEnd, by: -(days - 1))
            }
            isRestoring = false
            persist()
            return
        }
        guard let current = Self.date(String(format: "%04d-%02d-01", selectedYear, selectedMonth)),
              let next = Self.calendar.date(byAdding: .month, value: direction, to: current) else { return }
        isRestoring = true
        selectedYear = Self.calendar.component(.year, from: next)
        selectedMonth = Self.calendar.component(.month, from: next)
        isRestoring = false
        persist()
    }

    func updateEntry(id: String, standard: Double, additional: Double) {
        guard Self.date(id) != nil, standard.isFinite, additional.isFinite,
              standard <= Self.maximumAmount, additional <= Self.maximumAmount else { return }
        let value = RewardEntry(id: id, standard: RewardEntry.money(max(0, standard)), additional: RewardEntry.money(max(0, additional)))
        if let index = entries.firstIndex(where: { $0.id == id }) { entries[index] = value }
        else { entries.append(value); entries.sort { $0.id < $1.id } }
    }

    /// Distributes exact cents, so the chart and the total never drift apart.
    func distribute(standard: Double, additional: Double, pattern: DistributionPattern) {
        guard standard.isFinite, additional.isFinite,
              (0...Self.maximumAmount).contains(standard), (0...Self.maximumAmount).contains(additional) else { return }
        var visible = visibleEntries
        if isLiveCalendar { visible.removeAll { $0.id > effectiveReferenceDate } }
        if period == .year, let annualEndMonthOverride = effectiveAnnualEndMonth {
            visible.removeAll { entry in
                guard let month = Int(entry.id.split(separator: "-")[1]) else { return false }
                return month > annualEndMonthOverride
            }
        }
        guard !visible.isEmpty else { return }
        let weights = visible.indices.map { index in pattern.weight(index: index, count: visible.count) }
        let standardCents = Self.allocate(cents: Int((max(0, standard) * 100).rounded()), weights: weights)
        let additionalCents = Self.allocate(cents: Int((max(0, additional) * 100).rounded()), weights: weights)
        isRestoring = true
        if period == .year {
            // The yearly chart aggregates real daily records; edits still have a single source of truth.
            let eligibleMonths = Set(visible.map { String($0.id.prefix(7)) })
            entries.removeAll { eligibleMonths.contains(String($0.id.prefix(7))) }
        }
        for index in visible.indices {
            let entry = visible[index]
            updateEntry(id: entry.id, standard: Double(standardCents[index]) / 100, additional: Double(additionalCents[index]) / 100)
        }
        isRestoring = false
        persist()
    }

    enum DistributionPattern: String, CaseIterable, Identifiable {
        case even = "Uniforme", rising = "Croissant", falling = "Décroissant", peaks = "Avec des pics"
        var id: String { rawValue }
        fileprivate func weight(index: Int, count: Int) -> Double {
            switch self {
            case .even: 1
            case .rising: Double(index + 1)
            case .falling: Double(count - index)
            case .peaks: index % 7 == 0 ? 5 : (index % 3 == 0 ? 2 : 0.6)
            }
        }
    }

    func resetReferenceData() {
        isRestoring = true
        referenceProfile = "original"
        referenceDateOverride = nil
        annualEndMonthOverride = nil
        entries = Self.referenceEntries()
        period = .month
        selectedYear = 2026
        selectedMonth = 3
        customStart = "2026-10-23"
        customEnd = "2026-10-29"
        referenceStatusBar = true
        showComparison = false
        selectLatestWindowAfterReset()
        isRestoring = false
        persist()
    }

    func installReferenceProfile(id: String, date: String, annualEndMonth: Int,
                                 entries: [RewardEntry], year: Int, month: Int) {
        guard ["empty", "creator"].contains(id), Self.date(date) != nil,
              (1...12).contains(annualEndMonth), (1900...2199).contains(year), (1...12).contains(month) else { return }
        isRestoring = true
        referenceProfile = id
        referenceDateOverride = date
        annualEndMonthOverride = annualEndMonth
        self.entries = entries.sorted { $0.id < $1.id }
        period = .month; selectedYear = year; selectedMonth = month
        customEnd = date
        let last = Self.date(date)!
        customStart = Self.dateID(Self.calendar.date(byAdding: .day, value: -6, to: last)!)
        referenceStatusBar = true; showComparison = false
        selectLatestWindowAfterReset()
        isRestoring = false
        persist()
    }

    func persist() {
        // Every persisted input can be edited from debug/import/profile/date
        // controls. Invalidate even during restoration, before its disk guard.
        cachedPeriodValues = nil
        guard !isRestoring, let defaults, let data = try? exportData() else { return }
        defaults.set(data, forKey: Self.storageKey)
    }

    func exportData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(snapshot)
    }

    func importData(_ data: Data) throws {
        guard data.count <= 10_000_000 else { throw ImportError.invalidFile }
        let snapshot = try JSONDecoder().decode(Snapshot.self, from: data)
        try Self.validate(snapshot)
        apply(snapshot)
        keepLiveSelectionInBounds()
        persist()
    }

    static func date(_ id: String) -> Date? {
        guard id.count == 10 else { return nil }
        let parts = id.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1900...2199).contains(parts[0]), (1...12).contains(parts[1]), (1...31).contains(parts[2]),
              let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])), dateID(date) == id else { return nil }
        return date
    }
    static func dateID(_ date: Date) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", components.year!, components.month!, components.day!)
    }
    static func displayDate(_ id: String) -> String {
        guard let value = date(id) else { return id }
        let components = calendar.dateComponents([.day, .month, .year], from: value)
        return "\(components.day!) \(shortMonthNames[components.month! - 1]) \(components.year!)"
    }
    static func shortDisplayDate(_ id: String) -> String {
        let parts = id.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...12).contains(parts[1]) else { return id }
        return "\(parts[2]) \(shortMonthNames[parts[1] - 1])"
    }
    static func daysInMonth(year: Int, month: Int) -> Int {
        guard let date = calendar.date(from: DateComponents(year: year, month: month)) else { return 31 }
        return calendar.range(of: .day, in: .month, for: date)?.count ?? 31
    }
    private static func sum(_ values: [Double]) -> Double { RewardEntry.money(values.reduce(0, +)) }

    private struct Snapshot: Codable {
        var version = 1
        var entries: [RewardEntry]
        var period: DashboardPeriod
        var selectedYear: Int
        var selectedMonth: Int
        var customStart: String
        var customEnd: String
        var referenceStatusBar: Bool
        var showComparison: Bool
        var referenceDateOverride: String?
        var annualEndMonthOverride: Int?
        var referenceProfile: String?
        var rollingDatePreset: String?
    }
    private var snapshot: Snapshot {
        Snapshot(entries: entries, period: period, selectedYear: selectedYear, selectedMonth: selectedMonth,
                 customStart: customStart, customEnd: customEnd, referenceStatusBar: referenceStatusBar, showComparison: showComparison,
                 referenceDateOverride: referenceDateOverride, annualEndMonthOverride: annualEndMonthOverride, referenceProfile: referenceProfile, rollingDatePreset: rollingDatePreset)
    }
    private func apply(_ value: Snapshot) {
        isRestoring = true
        entries = value.entries.sorted { $0.id < $1.id }
        period = value.period
        selectedYear = value.selectedYear
        selectedMonth = value.selectedMonth
        customStart = value.customStart
        customEnd = value.customEnd
        referenceStatusBar = value.referenceStatusBar
        showComparison = value.showComparison
        referenceDateOverride = value.referenceDateOverride
        annualEndMonthOverride = value.annualEndMonthOverride
        referenceProfile = value.referenceProfile ?? "original"
        rollingDatePreset = value.rollingDatePreset
        isRestoring = false
    }
    enum ImportError: LocalizedError {
        case invalidFile
        var errorDescription: String? { "Ce fichier ne contient pas des données valides. Utilise un export JSON de cette application, avec des dates et des montants positifs." }
    }
    private static func validate(_ value: Snapshot) throws {
        guard value.rollingDatePreset.map({ ["7", "30", "all"].contains($0) }) ?? true,
              value.version == 1, (1900...2199).contains(value.selectedYear), (1...12).contains(value.selectedMonth),
              value.referenceDateOverride.map({ date($0) != nil }) ?? true,
              value.annualEndMonthOverride.map({ (1...12).contains($0) }) ?? true,
              value.referenceProfile.map({ ["original", "empty", "creator"].contains($0) }) ?? true,
              let start = date(value.customStart), let end = date(value.customEnd), start <= end,
              (calendar.dateComponents([.day], from: start, to: end).day ?? Int.max) < maximumCustomRangeDays,
              value.entries.count <= 50_000, Set(value.entries.map(\.id)).count == value.entries.count,
              value.entries.allSatisfy({ date($0.id) != nil && $0.standard.isFinite && $0.additional.isFinite &&
                  (0...maximumAmount).contains($0.standard) && (0...maximumAmount).contains($0.additional) &&
                  abs($0.standard - RewardEntry.money($0.standard)) < 0.0000001 &&
                  abs($0.additional - RewardEntry.money($0.additional)) < 0.0000001 }) else {
            throw ImportError.invalidFile
        }
    }

    /// Largest-remainder allocation preserves every cent when distributing totals.
    private static func allocate(cents: Int, weights: [Double]) -> [Int] {
        guard !weights.isEmpty else { return [] }
        let sum = weights.reduce(0, +)
        let exact = weights.map { Double(cents) * $0 / sum }
        var result = exact.map { Int($0.rounded(.down)) }
        let order = exact.indices.sorted { exact[$0] - Double(result[$0]) > exact[$1] - Double(result[$1]) }
        for index in 0..<(cents - result.reduce(0, +)) { result[order[index % order.count]] += 1 }
        return result
    }

    private static func novemberDemoEntries() -> [RewardEntry] {
        let months: [(id: String, dailyCents: [Int])] = [
            ("2026-09", allocate(cents: 415_768, weights: [
                8_417, 11_705, 13_809, 9_600, 4_209, 15_650, 11_311, 19_069,
                29_460, 31_826, 12_625, 9_732, 14_071, 24_460, 30_774, 19_858,
                14_335, 10_520, 9_468, 15_256, 29_064, 43_005, 25_645, 18_281,
                13_677, 11_967, 15_256, 26_564, 23_802, 15_256
            ])),
            ("2026-10", allocate(cents: 608_341, weights: [
                10_854, 14_834, 17_849, 20_984, 15_557, 28_823, 40_400, 44_499,
                31_596, 20_864, 15_075, 12_903, 18_450, 23_154, 37_746, 49_925,
                34_611, 19_055, 19_778, 27_254, 33_645, 20_984, 18_330, 15_195,
                18_330, 30_752, 49_685, 43_896, 28_823, 23_394, 20_019
            ])),
            // Reference discord-1511234606404341801-2. Rescale the smoothed
            // series to €7,438.62, keeping the 10th and 29th fixed.
            ("2026-11", [
                21_426, 24_294, 27_878, 12_105, 14_255, 10_672, 9_237, 5_942,
                48_733, 69_846, 42_204, 43_678, 46_837, 41_571, 45_785, 49_787,
                41_151, 27_878, 17_124, 32_180, 38_871, 23_576, 13_549, 5_343,
                6_251, 3_981, 6_251, 6_251, 7_206
            ]),
            // Append August so the standard-reward weights for the other months stay stable.
            ("2026-08", allocate(cents: 328_493, weights: [
                74, 88, 97, 116, 150, 132, 92, 65,
                84, 96, 145, 197, 160, 105, 78, 89,
                113, 125, 97, 86, 105, 136, 176, 211,
                151, 116, 102, 94, 106, 133, 108
            ]))
        ]
        // Preserve the relative blue heights from the November chart reference.
        let novemberStandardWeights: [Double] = [
            34, 51, 74, 24, 24, 28, 20, 15, 59, 80, 37, 46, 59, 41, 51,
            62, 34, 20, 11, 22, 28, 19, 19, 4, 4, 0, 4, 4, 5
        ]
        let historicalRatioBase = 42_872
        let standardWeightFactors = [
            93, 108, 97, 112, 89, 107, 94, 118, 104, 91, 101, 95, 109, 85, 98, 116,
            90, 105, 112, 92, 102, 97, 113, 95, 106, 88, 99, 117, 94, 105, 92
        ]
        return months.enumerated().flatMap { monthIndex, month in
            let totalCents = month.dailyCents.reduce(0, +)
            let standardCents: Int
            let weights: [Double]
            if month.id == "2026-11" {
                // Reference discord-1510648190322475148-1 shows €148.24 standard out of €1,529.58.
                let ratioBase = 152_958
                standardCents = (totalCents * 14_824 + ratioBase / 2) / ratioBase
                weights = novemberStandardWeights
            } else {
                standardCents = (totalCents * 4_560 + historicalRatioBase / 2) / historicalRatioBase
                weights = month.dailyCents.enumerated().map { dayIndex, dailyTotal in
                    let factorIndex = (dayIndex + monthIndex * 7) % standardWeightFactors.count
                    return Double(dailyTotal * standardWeightFactors[factorIndex])
                }
            }
            let standard = allocate(cents: standardCents, weights: weights)
            return month.dailyCents.enumerated().map { index, total in
                let date = month.id + String(format: "-%02d", index + 1)
                return RewardEntry(id: date, standard: Double(standard[index]) / 100,
                                   additional: Double(total - standard[index]) / 100)
            }
        }.sorted { $0.id < $1.id }
    }

    private static func referenceEntries() -> [RewardEntry] {
        // Build 1 starts as a clean dashboard. Historical dashboards remain
        // preserved in the verification database and official archives.
        return []
        /*
        // Cent values reproduce the measured bar tops and segment boundaries.
        // Values explicitly shown by the source tooltips are kept exact; the
        // other values are reconstructed to preserve the displayed totals.
        let totals = [386, 256, 183, 75, 63, 42, 99, 58, 42, 53, 103, 71, 58, 103, 99, 71, 119, 231, 127, 79, 248, 135, 115, 71, 54, 123, 83, 79, 92, 50, 50]
        let standard = [86, 57, 41, 15, 15, 6, 23, 11, 9, 11, 23, 15, 11, 23, 23, 15, 27, 52, 27, 15, 55, 29, 27, 16, 11, 31, 19, 15, 20, 11, 12]
        var result: [RewardEntry] = []
        for index in totals.indices {
            result.append(RewardEntry(id: String(format: "2026-03-%02d", index + 1), standard: Double(standard[index]) / 100, additional: Double(totals[index] - standard[index]) / 100))
        }
        let months: [(Int, Double, Double)] = [(1, 0, 0.20), (2, 15.91, 84.55), (4, 22.25, 104.64), (5, 14.75, 86.73), (6, 7.57, 97.83), (7, 1.49, 33.23), (8, 0.34, 7.16)]
        for (month, standard, additional) in months {
            result.append(RewardEntry(id: String(format: "2026-%02d-01", month), standard: standard, additional: additional))
        }
        return result.sorted { $0.id < $1.id }
        */
    }
}
