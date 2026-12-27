import XCTest
@testable import RewardsDashboard

@MainActor
final class RewardsStoreTests: XCTestCase {
    private func makeStore() -> (RewardsStore, UserDefaults) {
        let suite = "RewardsDashboardTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        return (RewardsStore(defaults: defaults, loadSaved: false), defaults)
    }

    func testMarchReferenceTotalsAndTooltipValues() async throws {
        let (store, _) = makeStore()
        XCTAssertEqual(store.visibleEntries.count, 31)
        XCTAssertEqual(store.standardTotal, 7.51)
        XCTAssertEqual(store.additionalTotal, 26.67)
        XCTAssertEqual(store.total, 34.18)
        XCTAssertEqual(store.chartMaximum, 6)
        let expected: [(Int, Double, Double)] = [
            (1, 0.86, 3.00), (10, 0.11, 0.42), (18, 0.52, 1.79),
            (29, 0.20, 0.72), (31, 0.12, 0.38)
        ]
        for (day, standard, additional) in expected {
            let entry = try XCTUnwrap(store.visibleEntries.first { $0.id == String(format: "2026-03-%02d", day) })
            XCTAssertEqual(entry.standard, standard, "Standard on March \(day)")
            XCTAssertEqual(entry.additional, additional, "Additional on March \(day)")
            XCTAssertEqual(entry.total, RewardEntry.money(standard + additional))
        }
    }

    func testAnnualReferenceTotalsAndTooltips() async throws {
        let (store, _) = makeStore()
        store.period = .year
        XCTAssertEqual(store.visibleEntries.count, 12)
        XCTAssertEqual(store.standardTotal, 69.82)
        XCTAssertEqual(store.additionalTotal, 441.01)
        XCTAssertEqual(store.total, 510.83)
        XCTAssertEqual(store.chartMaximum, 141)
        let april = try XCTUnwrap(store.visibleEntries.first { $0.id == "2026-04-01" })
        XCTAssertEqual(april.standard, 22.25)
        XCTAssertEqual(april.additional, 104.64)
        XCTAssertEqual(april.total, 126.89)
        let july = try XCTUnwrap(store.visibleEntries.first { $0.id == "2026-07-01" })
        XCTAssertEqual(july.standard, 1.49)
        XCTAssertEqual(july.additional, 33.23)
        XCTAssertEqual(july.total, 34.72)
        XCTAssertEqual(store.visibleEntries[7].total, 7.50)
        XCTAssertTrue(store.visibleEntries.suffix(4).allSatisfy { $0.total == 0 })
    }

    func testEmptyMonthIncludesEveryDayAndUsesReferenceScale() async {
        let (store, _) = makeStore()
        store.selectedMonth = 10
        XCTAssertEqual(store.visibleEntries.count, 31)
        XCTAssertEqual(store.total, 0)
        XCTAssertEqual(store.chartMaximum, 3)
        XCTAssertEqual(store.dateRangeTitle, "1 oct. 2026 - 29 oct. 2026")
        XCTAssertFalse(store.canMoveForward)
    }

    func testMonthNavigationCrossesYearAndSupportsLeapDay() async {
        let (store, _) = makeStore()
        store.selectedMonth = 1
        store.movePeriod(-1)
        XCTAssertEqual(store.selectedMonth, 12)
        XCTAssertEqual(store.selectedYear, 2025)
        store.movePeriod(1)
        XCTAssertEqual(store.selectedMonth, 1)
        XCTAssertEqual(store.selectedYear, 2026)
        store.selectedYear = 2028
        store.selectedMonth = 2
        XCTAssertEqual(store.visibleEntries.count, 29)
        XCTAssertEqual(store.visibleEntries.last?.id, "2028-02-29")
        store.selectedYear = 2027
        XCTAssertEqual(store.visibleEntries.count, 28)
    }

    func testEditedValueUpdatesDailyAndAnnualAggregates() async throws {
        let (store, _) = makeStore()
        store.updateEntry(id: "2026-03-10", standard: 4.125, additional: 9.224)
        let entry = try XCTUnwrap(store.visibleEntries.first { $0.id == "2026-03-10" })
        XCTAssertEqual(entry.standard, 4.13)
        XCTAssertEqual(entry.additional, 9.22)
        XCTAssertEqual(store.standardTotal, 11.53)
        XCTAssertEqual(store.additionalTotal, 35.47)
        store.period = .year
        XCTAssertEqual(store.standardTotal, 73.84)
        XCTAssertEqual(store.additionalTotal, 449.81)
    }

    func testCustomRangeIsInclusiveAndMovesByItsOwnLength() async {
        let (store, _) = makeStore()
        store.period = .custom
        store.customStart = "2026-03-29"
        store.customEnd = "2026-03-31"
        XCTAssertEqual(store.visibleEntries.map(\.id), ["2026-03-29", "2026-03-30", "2026-03-31"])
        XCTAssertEqual(store.visibleEntries.first?.total, 0.92)
        XCTAssertEqual(store.visibleEntries.last?.total, 0.50)
        store.movePeriod(1)
        XCTAssertEqual(store.customStart, "2026-04-01")
        XCTAssertEqual(store.customEnd, "2026-04-03")
        XCTAssertEqual(store.visibleEntries.count, 3)
        store.customEnd = store.customStart
        XCTAssertEqual(store.visibleEntries.count, 1)
    }

    func testMonthlyDistributionPreservesEveryCentAndOtherMonths() async {
        let (store, _) = makeStore()
        let otherMonths = store.entries.filter { !$0.id.hasPrefix("2026-03-") }
        for pattern in RewardsStore.DistributionPattern.allCases {
            store.distribute(standard: 123.45, additional: 234.56, pattern: pattern)
            XCTAssertEqual(store.standardTotal, 123.45, "Standard with \(pattern.rawValue)")
            XCTAssertEqual(store.additionalTotal, 234.56, "Additional with \(pattern.rawValue)")
            XCTAssertEqual(store.total, 358.01)
            XCTAssertEqual(store.entries.filter { !$0.id.hasPrefix("2026-03-") }, otherMonths)
            XCTAssertTrue(store.visibleEntries.allSatisfy { $0.standard >= 0 && $0.additional >= 0 })
        }
        store.distribute(standard: 0.01, additional: 0.02, pattern: .even)
        XCTAssertEqual(store.total, 0.03, "Amounts smaller than the number of bars retain every cent")
    }

    func testAnnualDistributionUsesDailyRecordsAndExactAggregateAmounts() async {
        let (store, _) = makeStore()
        store.updateEntry(id: "2025-12-31", standard: 5, additional: 10)
        store.period = .year
        store.distribute(standard: 100.01, additional: 200.02, pattern: .falling)
        XCTAssertEqual(store.visibleEntries.count, 12)
        XCTAssertEqual(store.standardTotal, 100.01)
        XCTAssertEqual(store.additionalTotal, 200.02)
        XCTAssertEqual(store.total, 300.03)
        XCTAssertEqual(store.entries.first { $0.id == "2025-12-31" }?.total, 15)
        let january = store.visibleEntries[0].total
        store.period = .month
        store.selectedMonth = 1
        XCTAssertEqual(store.total, january, "Monthly and annual views share a single data source")
    }

    func testCustomDistributionOnlyChangesInclusiveRange() async {
        let (store, _) = makeStore()
        let before = store.entries
        store.period = .custom
        store.customStart = "2026-03-09"
        store.customEnd = "2026-03-11"
        store.distribute(standard: 1.23, additional: 4.56, pattern: .rising)
        XCTAssertEqual(store.standardTotal, 1.23)
        XCTAssertEqual(store.additionalTotal, 4.56)
        XCTAssertLessThan(store.visibleEntries[0].total, store.visibleEntries[2].total)
        XCTAssertEqual(store.entries.filter { $0.id < "2026-03-09" || $0.id > "2026-03-11" },
                       before.filter { $0.id < "2026-03-09" || $0.id > "2026-03-11" })
    }

    func testPersistenceRestoresValuesAndDisplayPreferences() async throws {
        let (store, defaults) = makeStore()
        store.updateEntry(id: "2026-03-10", standard: 12.34, additional: 56.78)
        store.period = .custom
        store.customStart = "2026-03-01"
        store.customEnd = "2026-03-10"
        store.referenceStatusBar = false
        store.showComparison = true
        let restored = RewardsStore(defaults: defaults)
        XCTAssertEqual(restored.entries, store.entries)
        XCTAssertEqual(restored.period, .custom)
        XCTAssertEqual(restored.customStart, store.customStart)
        XCTAssertEqual(restored.customEnd, store.customEnd)
        XCTAssertEqual(restored.total, store.total)
        XCTAssertFalse(restored.referenceStatusBar)
        XCTAssertTrue(restored.showComparison)
    }

    func testExportImportRoundTrip() async throws {
        let (source, _) = makeStore()
        source.period = .year
        source.selectedYear = 2025
        source.updateEntry(id: "2025-10-31", standard: 123.45, additional: 67.89)
        let exported = try source.exportData()
        let (destination, _) = makeStore()
        try destination.importData(exported)
        XCTAssertEqual(destination.entries, source.entries)
        XCTAssertEqual(destination.period, .year)
        XCTAssertEqual(destination.selectedYear, 2025)
        XCTAssertEqual(destination.total, 191.34)
    }

    func testInvalidImportIsTransactionalForValuesAndPreferences() async throws {
        let (store, _) = makeStore()
        store.referenceStatusBar = false
        let original = try store.exportData()
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: original) as? [String: Any])
        var corruptFiles: [Data] = [Data("{}".utf8), Data("not json".utf8)]

        var duplicate = json
        var entries = try XCTUnwrap(duplicate["entries"] as? [[String: Any]])
        entries.append(entries[0])
        duplicate["entries"] = entries
        corruptFiles.append(try JSONSerialization.data(withJSONObject: duplicate))

        var badDate = json
        entries = try XCTUnwrap(badDate["entries"] as? [[String: Any]])
        entries[0]["id"] = "2026-02-30"
        badDate["entries"] = entries
        corruptFiles.append(try JSONSerialization.data(withJSONObject: badDate))

        var negative = json
        entries = try XCTUnwrap(negative["entries"] as? [[String: Any]])
        entries[0]["standard"] = -0.01
        negative["entries"] = entries
        corruptFiles.append(try JSONSerialization.data(withJSONObject: negative))

        var badRange = json
        badRange["customStart"] = "2026-03-10"
        badRange["customEnd"] = "2026-03-01"
        corruptFiles.append(try JSONSerialization.data(withJSONObject: badRange))

        for corrupt in corruptFiles {
            XCTAssertThrowsError(try store.importData(corrupt))
            XCTAssertEqual(try store.exportData(), original, "Rejected imports do not change any setting or value")
        }
    }

    func testResetRestoresTheReferenceAfterEdits() async {
        let (store, _) = makeStore()
        store.period = .year
        store.distribute(standard: 1, additional: 2, pattern: .even)
        store.referenceStatusBar = false
        store.resetReferenceData()
        XCTAssertEqual(store.period, .month)
        XCTAssertEqual(store.selectedYear, 2026)
        XCTAssertEqual(store.selectedMonth, 3)
        XCTAssertEqual(store.total, 34.18)
        XCTAssertTrue(store.referenceStatusBar)
        store.period = .year
        XCTAssertEqual(store.total, 510.83)
    }

    func testNonfiniteOrHugeMutationsAreAtomicNoOps() async throws {
        let (store, _) = makeStore()
        let original = try store.exportData()
        let invalid = [Double.nan, .infinity, -.infinity, .greatestFiniteMagnitude, 1_000_000_000.01]
        for value in invalid {
            store.updateEntry(id: "2026-03-01", standard: value, additional: 1)
            XCTAssertEqual(try store.exportData(), original)
            store.updateEntry(id: "2026-03-01", standard: 1, additional: value)
            XCTAssertEqual(try store.exportData(), original)
            store.distribute(standard: value, additional: 1, pattern: .even)
            XCTAssertEqual(try store.exportData(), original)
            store.distribute(standard: 1, additional: value, pattern: .even)
            XCTAssertEqual(try store.exportData(), original)
        }
        store.distribute(standard: -0.01, additional: 1, pattern: .even)
        XCTAssertEqual(try store.exportData(), original)
        store.updateEntry(id: "2026-02-30", standard: 1, additional: 2)
        XCTAssertEqual(try store.exportData(), original)
    }

    func testSubCentImportIsRejectedWithoutChangingTheStore() async throws {
        let (store, _) = makeStore()
        let original = try store.exportData()
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: original) as? [String: Any])
        var entries = try XCTUnwrap(json["entries"] as? [[String: Any]])
        entries[0]["standard"] = 0.005
        entries[0]["additional"] = 0.005
        json["entries"] = entries
        XCTAssertThrowsError(try store.importData(JSONSerialization.data(withJSONObject: json)))
        XCTAssertEqual(try store.exportData(), original)

        // Ordinary floating-point representation noise is not a sub-cent amount.
        entries[0]["standard"] = 0.1 + 0.2
        entries[0]["additional"] = 0.4
        json["entries"] = entries
        XCTAssertNoThrow(try store.importData(JSONSerialization.data(withJSONObject: json)))
        XCTAssertEqual(store.entries[0].total, 0.70)
    }

    func testOverlongCustomRangeImportIsRejectedTransactionally() async throws {
        let (store, _) = makeStore()
        let original = try store.exportData()
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: original) as? [String: Any])
        json["period"] = "custom"
        json["customStart"] = "2010-01-01"
        json["customEnd"] = "2026-10-29"
        XCTAssertThrowsError(try store.importData(JSONSerialization.data(withJSONObject: json)))
        XCTAssertEqual(try store.exportData(), original)

        // Invalid direct state never silently returns only the beginning of a range.
        store.period = .custom
        store.customStart = "2010-01-01"
        store.customEnd = "2026-10-29"
        XCTAssertTrue(store.visibleEntries.isEmpty)
    }

    func testMaximumCustomRangeIncludesItsLastDay() async throws {
        let (store, _) = makeStore()
        let first = try XCTUnwrap(RewardsStore.date("2020-01-01"))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let last = try XCTUnwrap(calendar.date(byAdding: .day, value: RewardsStore.maximumCustomRangeDays - 1, to: first))
        let lastID = RewardsStore.dateID(last)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: store.exportData()) as? [String: Any])
        json["period"] = "custom"
        json["customStart"] = "2020-01-01"
        json["customEnd"] = lastID
        try store.importData(JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(store.visibleEntries.count, RewardsStore.maximumCustomRangeDays)
        XCTAssertEqual(store.visibleEntries.last?.id, lastID)
        XCTAssertEqual(store.total, 510.83)
    }

    func testDebugValuesBeyondReferenceDateExtendTheDisplayedRange() async {
        let (store, _) = makeStore()
        store.selectedMonth = 10
        XCTAssertEqual(store.dateRangeTitle, "1 oct. 2026 - 29 oct. 2026")
        store.updateEntry(id: "2026-10-30", standard: 1, additional: 2)
        XCTAssertEqual(store.dateRangeTitle, "1 oct. 2026 - 30 oct. 2026")
        store.updateEntry(id: "2026-10-31", standard: 1, additional: 1)
        XCTAssertEqual(store.dateRangeTitle, "1 oct. 2026 - 31 oct. 2026")
        store.period = .year
        XCTAssertEqual(store.dateRangeTitle, "1 janv. 2026 - 31 oct. 2026")
        store.updateEntry(id: "2026-12-01", standard: 1, additional: 0)
        XCTAssertEqual(store.dateRangeTitle, "1 janv. 2026 - 31 déc. 2026")
        store.updateEntry(id: "2026-10-30", standard: 0, additional: 0)
        store.updateEntry(id: "2026-10-31", standard: 0, additional: 0)
        store.updateEntry(id: "2026-12-01", standard: 0, additional: 0)
        XCTAssertEqual(store.dateRangeTitle, "1 janv. 2026 - 30 sept. 2026")
        XCTAssertEqual(store.total, 510.83)
    }

    func testPreviouslyReadChartValuesFollowEditsAndEveryDateSelection() {
        let (store, _) = makeStore()
        store.entries = [
            RewardEntry(id: "2025-03-01", standard: 5, additional: 7),
            RewardEntry(id: "2026-03-01", standard: 1, additional: 2),
            RewardEntry(id: "2026-03-02", standard: 3, additional: 4),
            RewardEntry(id: "2026-04-01", standard: 10, additional: 20)
        ]
        XCTAssertEqual(store.visibleEntries.first?.total, 3)
        XCTAssertEqual(store.standardTotal, 4)
        XCTAssertEqual(store.additionalTotal, 6)
        XCTAssertEqual(store.total, 10)
        XCTAssertEqual(store.chartMaximum, 9)

        store.updateEntry(id: "2026-03-01", standard: 100, additional: 200)
        XCTAssertEqual(store.visibleEntries.first?.total, 300)
        XCTAssertEqual(store.standardTotal, 103)
        XCTAssertEqual(store.additionalTotal, 204)
        XCTAssertEqual(store.total, 307)
        XCTAssertEqual(store.chartMaximum, 336)
        let editedIndex = store.entries.firstIndex { $0.id == "2026-03-01" }!
        store.entries[editedIndex].additional = 201
        XCTAssertEqual(store.visibleEntries.first?.additional, 201)
        XCTAssertEqual(store.additionalTotal, 205)
        XCTAssertEqual(store.total, 308)

        store.selectedMonth = 4
        XCTAssertEqual(store.visibleEntries.first?.id, "2026-04-01")
        XCTAssertEqual(store.total, 30)
        XCTAssertEqual(store.chartMaximum, 36)
        store.selectedYear = 2025
        XCTAssertEqual(store.visibleEntries.first?.id, "2025-04-01")
        XCTAssertEqual(store.total, 0)
        XCTAssertEqual(store.chartMaximum, 3)
        store.selectedMonth = 3
        XCTAssertEqual(store.total, 12)
        XCTAssertEqual(store.chartMaximum, 15)

        store.period = .year
        XCTAssertEqual(store.visibleEntries.count, 12)
        XCTAssertEqual(store.total, 12)
        store.selectedYear = 2026
        XCTAssertEqual(store.visibleEntries[2].total, 308)
        XCTAssertEqual(store.standardTotal, 113)
        XCTAssertEqual(store.additionalTotal, 225)
        XCTAssertEqual(store.total, 338)
        XCTAssertEqual(store.chartMaximum, 345)

        store.period = .custom
        _ = store.visibleEntries
        store.customStart = "2026-03-02"
        _ = store.visibleEntries
        store.customEnd = "2026-04-01"
        XCTAssertEqual(store.visibleEntries.count, 31)
        XCTAssertEqual(store.visibleEntries.first?.id, "2026-03-02")
        XCTAssertEqual(store.standardTotal, 13)
        XCTAssertEqual(store.additionalTotal, 24)
        XCTAssertEqual(store.total, 37)
        XCTAssertEqual(store.chartMaximum, 36)
        store.customStart = "2026-04-01"
        XCTAssertEqual(store.visibleEntries.count, 1)
        XCTAssertEqual(store.total, 30)
        store.customEnd = "2026-04-02"
        XCTAssertEqual(store.visibleEntries.count, 2)
        XCTAssertEqual(store.visibleEntries.last?.total, 0)
        XCTAssertEqual(store.total, 30)
    }

    func testPreviouslyReadChartValuesFollowAnnualRulesImportAndProfileRestoration() throws {
        let (store, _) = makeStore()
        XCTAssertEqual(store.total, 34.18)
        store.installReferenceProfile(id: "creator", date: "2026-11-02", annualEndMonth: 10,
                                      entries: [RewardEntry(id: "2026-10-01", standard: 1, additional: 2),
                                                RewardEntry(id: "2026-11-01", standard: 10, additional: 20)],
                                      year: 2026, month: 11)
        XCTAssertEqual(store.total, 30)
        XCTAssertEqual(store.chartMaximum, 33)
        store.period = .year
        XCTAssertEqual(store.total, 3)
        XCTAssertEqual(store.visibleEntries[10].total, 0)
        XCTAssertEqual(store.chartMaximum, 6)

        store.annualEndMonthOverride = 11
        XCTAssertEqual(store.total, 33)
        XCTAssertEqual(store.visibleEntries[10].total, 30)
        XCTAssertEqual(store.chartMaximum, 33)
        store.annualEndMonthOverride = 10
        XCTAssertEqual(store.total, 3)
        store.referenceDateOverride = "2025-11-02"
        XCTAssertEqual(store.total, 33, "The annual cutoff only applies to the reference year")
        XCTAssertEqual(store.visibleEntries[10].total, 30)
        store.referenceProfile = "original"
        XCTAssertEqual(store.total, 33)
        XCTAssertEqual(store.chartMaximum, 36, "The original and creator axes have distinct scaling")

        let (source, _) = makeStore()
        source.updateEntry(id: "2026-03-01", standard: 30, additional: 40)
        try store.importData(source.exportData())
        XCTAssertEqual(store.period, .month)
        XCTAssertEqual(store.visibleEntries.first?.id, "2026-03-01")
        XCTAssertEqual(store.visibleEntries.first?.total, 70)
        XCTAssertEqual(store.standardTotal, 36.65)
        XCTAssertEqual(store.additionalTotal, 63.67)
        XCTAssertEqual(store.total, 100.32)
        XCTAssertEqual(store.chartMaximum, 78)
        XCTAssertNil(store.referenceDateOverride)

        store.installReferenceProfile(id: "empty", date: "2026-11-02", annualEndMonth: 10,
                                      entries: [], year: 2026, month: 11)
        XCTAssertEqual(store.visibleEntries.first?.id, "2026-11-01")
        XCTAssertEqual(store.total, 0)
        XCTAssertEqual(store.chartMaximum, 3)
        store.resetReferenceData()
        XCTAssertEqual(store.visibleEntries.first?.id, "2026-03-01")
        XCTAssertEqual(store.standardTotal, 7.51)
        XCTAssertEqual(store.additionalTotal, 26.67)
        XCTAssertEqual(store.total, 34.18)
        XCTAssertEqual(store.chartMaximum, 6)
    }
}
