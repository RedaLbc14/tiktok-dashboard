import XCTest
@testable import RewardsDashboard

@MainActor
final class StudioPeriodReallocationTests: XCTestCase {
    private func makeCreator() -> (RewardsStore, UserDefaults) {
        let suite = "StudioPeriodReallocationTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let rewards = RewardsStore(defaults: defaults, loadSaved: false)
        let studio = StudioStore(defaults: defaults, loadSaved: false)
        studio.selectProfile(.creator, rewards: rewards)
        return (rewards, defaults)
    }

    func testAnnualTotalEditLeavesExcludedCurrentMonthAndOtherYearsUntouched() throws {
        let (rewards, defaults) = makeCreator()
        let november = rewards.entries.filter { $0.id.hasPrefix("2026-11-") }
        XCTAssertEqual(RewardEntry.money(november.reduce(0) { $0 + $1.total }), 100.31)
        rewards.updateEntry(id: "2025-12-31", standard: 12.34, additional: 56.78)
        rewards.period = .year
        XCTAssertEqual(rewards.total, 2204.61)
        XCTAssertEqual(rewards.annualEndMonthOverride, 10)

        try StudioPeriodReallocation.apply(amount: 1234.56, kind: .total, to: rewards)

        XCTAssertEqual(rewards.total, 1234.56)
        XCTAssertEqual(rewards.entries.filter { $0.id.hasPrefix("2026-11-") }, november)
        XCTAssertFalse(rewards.entries.contains { $0.id.hasPrefix("2026-12-") }, "Masked months must not acquire placeholder records")
        XCTAssertEqual(rewards.entries.first { $0.id == "2025-12-31" }?.total, 69.12)
        XCTAssertEqual(RewardEntry.money(rewards.entries.reduce(0) { $0 + $1.total }), 1403.99)

        let restored = RewardsStore(defaults: defaults)
        XCTAssertEqual(restored.total, 1234.56)
        restored.period = .month
        restored.selectedMonth = 11
        XCTAssertEqual(restored.total, 100.31, "The excluded current-month balance must survive persistence")
    }

    func testAnnualComponentEditPreservesOtherComponentAndExcludedMonth() throws {
        let (rewards, _) = makeCreator()
        let november = rewards.entries.filter { $0.id.hasPrefix("2026-11-") }
        rewards.period = .year
        let additional = rewards.additionalTotal

        try StudioPeriodReallocation.apply(amount: 333.33, kind: .standard, to: rewards)

        XCTAssertEqual(rewards.standardTotal, 333.33)
        XCTAssertEqual(rewards.additionalTotal, additional)
        XCTAssertEqual(rewards.total, 2328.89)
        XCTAssertEqual(rewards.entries.filter { $0.id.hasPrefix("2026-11-") }, november)
        XCTAssertTrue(rewards.visibleEntries.suffix(2).allSatisfy { $0.total == 0 })
    }

    func testSingleAnnualBarKeepsDailyShapeAndOtherMonths() throws {
        let (rewards, defaults) = makeCreator()
        rewards.updateEntry(id: "2026-03-02", standard: 1.21, additional: 3.49)
        rewards.updateEntry(id: "2026-03-03", standard: 0.93, additional: 2.01)
        rewards.period = .year
        let march = rewards.visibleEntries.first { $0.id.hasPrefix("2026-03-") }!
        let untouched = rewards.entries.filter { !$0.id.hasPrefix("2026-03-") }
        let originalIDs = rewards.entries.filter { $0.id.hasPrefix("2026-03-") }.map(\.id)

        try StudioPeriodReallocation.applyBar(standard: 55.55, additional: 66.66, entry: march, yearly: true, to: rewards)

        let updated = rewards.entries.filter { $0.id.hasPrefix("2026-03-") }
        XCTAssertEqual(updated.map(\.id), originalIDs)
        XCTAssertEqual(RewardEntry.money(updated.reduce(0) { $0 + $1.standard }), 55.55)
        XCTAssertEqual(RewardEntry.money(updated.reduce(0) { $0 + $1.additional }), 66.66)
        XCTAssertGreaterThan(updated.filter { $0.total > 0 }.count, 1, "Editing a month must retain its daily records")
        XCTAssertEqual(rewards.entries.filter { !$0.id.hasPrefix("2026-03-") }, untouched)
        let restored = RewardsStore(defaults: defaults)
        XCTAssertEqual(restored.entries, rewards.entries)
    }

    func testSingleDailyBarSavesOnlyThatDayAndRejectsInvalidAmounts() throws {
        let (rewards, _) = makeCreator()
        rewards.period = .month
        rewards.selectedMonth = 3
        let entry = rewards.visibleEntries[0]
        let untouched = rewards.entries.filter { $0.id != entry.id }
        try StudioPeriodReallocation.applyBar(standard: 12.34, additional: 56.78, entry: entry, yearly: false, to: rewards)
        XCTAssertEqual(rewards.entries.first { $0.id == entry.id }?.total, 69.12)
        XCTAssertEqual(rewards.entries.filter { $0.id != entry.id }, untouched)
        let before = try rewards.exportData()
        for invalid in [-1.0, Double.nan, Double.infinity, 1_000_000_001] {
            XCTAssertThrowsError(try StudioPeriodReallocation.applyBar(standard: invalid, additional: 1, entry: entry, yearly: false, to: rewards))
        }
        XCTAssertEqual(try rewards.exportData(), before)
    }

    func testDebugPreviewSelectionHelpersDoNotWriteAndOmitMaskedAnnualMonths() throws {
        let (rewards, defaults) = makeCreator()
        rewards.period = .year
        let before = try rewards.exportData()
        let savedBefore = defaults.dictionaryRepresentation()
        let eligible = DebugBarEditing.editableEntries(in: rewards)
        XCTAssertEqual(eligible.count, 10)
        XCTAssertFalse(eligible.contains { $0.id.hasPrefix("2026-11-") || $0.id.hasPrefix("2026-12-") })
        for entry in eligible {
            _ = DebugBarEditing.title(entry, yearly: true)
            _ = DebugBarEditing.shortTitle(entry)
        }
        XCTAssertEqual(try rewards.exportData(), before)
        XCTAssertEqual(defaults.dictionaryRepresentation() as NSDictionary, savedBefore as NSDictionary)
        XCTAssertEqual(DebugBarEditing.parse("1 234,56"), 1234.56)
        XCTAssertNil(DebugBarEditing.parse("-1"))
    }

    func testAllocationHandlesEmptyAndZeroWeightsWithoutDrift() {
        XCTAssertEqual(StudioPeriodReallocation.allocate(amount: 1, weights: [], fallback: []), [])
        let zeroWeights = StudioPeriodReallocation.allocate(amount: 0.02, weights: [0, 0, 0], fallback: [0, 0, 0])
        XCTAssertEqual(zeroWeights.count, 3)
        XCTAssertEqual(zeroWeights.filter { $0 == 0.01 }.count, 2)
        XCTAssertEqual(RewardEntry.money(zeroWeights.reduce(0, +)), 0.02)
        for amount in [0.0, 0.01, 1234.56, 1_000_000_000] {
            let values = StudioPeriodReallocation.allocate(amount: amount, weights: [0, 0.001, 3, 100], fallback: [1, 1, 1, 1])
            XCTAssertEqual(RewardEntry.money(values.reduce(0, +)), amount)
            XCTAssertTrue(values.allSatisfy { $0.isFinite && $0 >= 0 })
        }
    }

    func testCreatorPerformanceFormattingAndPeriodFilterAreReadOnly() throws {
        XCTAssertEqual(StudioCreatorPerformanceMetrics.compactViews(2_100_000), "2.1M")
        XCTAssertEqual(StudioCreatorPerformanceMetrics.compactViews(222_200), "222.2K")
        XCTAssertEqual(StudioCreatorPerformanceMetrics.compactViews(999_999), "1M")
        XCTAssertEqual(StudioCreatorPerformanceMetrics.compactViews(-1), "0")
        XCTAssertEqual(StudioCreatorPerformanceMetrics.multiplier(standard: 189.73, additional: 1_753.11), "9.24")
        XCTAssertEqual(StudioCreatorPerformanceMetrics.multiplier(standard: 0, additional: 5), "--")
        let (rewards, _) = makeCreator()
        rewards.period = .year
        let before = try rewards.exportData()
        XCTAssertTrue(StudioCreatorPerformanceMetrics.contains("2026-10-01", in: rewards))
        XCTAssertFalse(StudioCreatorPerformanceMetrics.contains("2026-11-01", in: rewards))
        XCTAssertFalse(StudioCreatorPerformanceMetrics.contains("invalid", in: rewards))
        XCTAssertEqual(try rewards.exportData(), before)
        rewards.period = .month; rewards.selectedMonth = 10
        XCTAssertTrue(StudioCreatorPerformanceMetrics.contains("2026-10-31", in: rewards))
        XCTAssertFalse(StudioCreatorPerformanceMetrics.contains("2026-09-30", in: rewards))
    }
}
