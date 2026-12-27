import XCTest
@testable import RewardsDashboard

@MainActor final class StudioPerformanceSessionTests: XCTestCase {
    private let storageKey = "RewardsDashboard.snapshot.v1"

    private func makeSource() -> (RewardsStore, UserDefaults) {
        let suite = "StudioPerformanceSessionTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let source = RewardsStore(defaults: defaults, loadSaved: false)
        source.entries = [
            RewardEntry(id: "2026-09-03", standard: 1.23, additional: 4.56),
            RewardEntry(id: "2026-10-31", standard: 7.89, additional: 10.11),
            RewardEntry(id: "2026-11-17", standard: 12.34, additional: 56.78),
            RewardEntry(id: "2026-12-05", standard: 90.12, additional: 34.56)
        ]
        source.selectedYear = 2026
        source.selectedMonth = 10
        return (source, defaults)
    }

    private func complete(_ motion: StudioPeriodMotion) {
        let generation = motion.generation
        motion.attachPresentation(generation: generation)
        motion.presentationDidFinish(generation: generation)
    }

    func testNovemberDemoPerformanceKeepsItsRewardTotalsAndFixedDate() {
        let source = RewardsStore(novemberDemo: true)
        let session = StudioPerformanceSession(source: source)
        XCTAssertTrue(session.store.isNovemberDemo)
        XCTAssertEqual(session.store.dateRangeTitle, source.dateRangeTitle)
        XCTAssertEqual(session.store.standardTotal, 720.92)
        XCTAssertEqual(session.store.additionalTotal, 6_717.70)
        XCTAssertEqual(session.store.total, 7_438.62)
        XCTAssertEqual(session.store.latestIncrease, 72.06)
        XCTAssertEqual(session.store.latestIncreaseDateLabel, "29 nov.")
        XCTAssertEqual(session.store.latestDayEntry, source.latestDayEntry)

        session.motion.select(session.store) { session.store.movePeriod(-1) }
        complete(session.motion)
        XCTAssertEqual(session.store.total, 6_083.41)
        XCTAssertEqual(source.total, 7_438.62)
        XCTAssertEqual(source.selectedMonth, 11)
    }

    func testPerformancePeriodChangesLeaveDashboardAndItsPersistedSnapshotUntouched() throws {
        let (source, defaults) = makeSource()
        let original = try source.exportData(), persisted = defaults.data(forKey: storageKey)
        let session = StudioPerformanceSession(source: source)
        session.motion.select(session.store) { session.store.selectedMonth = 9 }
        complete(session.motion)
        session.motion.select(session.store) { session.store.period = .year }
        complete(session.motion)
        session.motion.select(session.store) {
            session.store.customStart = "2026-09-01"
            session.store.customEnd = "2026-11-17"
            session.store.period = .custom
        }
        XCTAssertEqual(session.store.total, 92.91, accuracy: 0.000001)
        XCTAssertEqual(source.period, .month)
        XCTAssertEqual(source.selectedMonth, 10)
        XCTAssertEqual(try source.exportData(), original)
        XCTAssertEqual(defaults.data(forKey: storageKey), persisted)
        XCTAssertEqual(session.store.entries, source.entries)
        session.motion.cancel()
    }

    func testDashboardAndPerformanceFirstVisitCachesAreIndependent() {
        let (source, _) = makeSource(), dashboardMotion = StudioPeriodMotion()
        dashboardMotion.remember(source)
        dashboardMotion.select(source) { source.selectedMonth = 9 }
        complete(dashboardMotion)
        dashboardMotion.select(source) { source.selectedMonth = 10 }
        XCTAssertFalse(dashboardMotion.loading)

        let session = StudioPerformanceSession(source: source)
        session.motion.select(session.store) { session.store.selectedMonth = 9 }
        XCTAssertTrue(session.motion.loading, "A dashboard visit must not prewarm Performance")
        XCTAssertFalse(dashboardMotion.loading)
        complete(session.motion)
        session.motion.select(session.store) { session.store.selectedMonth = 10 }
        XCTAssertFalse(session.motion.loading, "The Performance entry period is remembered locally")
        dashboardMotion.select(source) { source.selectedMonth = 11 }
        XCTAssertTrue(dashboardMotion.loading)
        XCTAssertFalse(session.motion.loading)
        session.motion.select(session.store) { session.store.selectedMonth = 11 }
        XCTAssertTrue(session.motion.loading, "Each screen independently loads a new November visit")
        dashboardMotion.cancel()
        session.motion.cancel()
    }

    func testLiveClockIsRestoredBeforeHistoricalSelectionWithoutDroppingFutureMoney() throws {
        let (source, defaults) = makeSource()
        source.useLiveCalendar(now: RewardsStore.date("2026-11-18")!, timeZone: TimeZone(secondsFromGMT: 0)!)
        source.selectedMonth = 10
        let original = try source.exportData(), persisted = defaults.data(forKey: storageKey)
        let session = StudioPerformanceSession(source: source)
        XCTAssertTrue(session.store.isLiveCalendar)
        XCTAssertEqual(session.store.currentDateID, "2026-11-18")
        XCTAssertEqual(session.store.effectiveReferenceDate, "2026-11-17")
        XCTAssertEqual(session.store.selectedMonth, 10)
        XCTAssertEqual(session.store.total, 18, accuracy: 0.000001)
        XCTAssertEqual(session.store.entries, source.entries)
        XCTAssertEqual(session.store.entries.last?.id, "2026-12-05")
        XCTAssertEqual(try source.exportData(), original)
        XCTAssertEqual(defaults.data(forKey: storageKey), persisted)
    }

    func testActualSourceEntryEditRefreshesReadModelWithoutReplacingPerformancePeriod() throws {
        let (source, defaults) = makeSource(), session = StudioPerformanceSession(source: source)
        session.motion.select(session.store) { session.store.selectedMonth = 9 }
        complete(session.motion)
        source.updateEntry(id: "2026-09-03", standard: 21.45, additional: 67.89)
        XCTAssertEqual(session.store.total, 89.34, accuracy: 0.000001)
        XCTAssertEqual(session.store.selectedMonth, 9)
        XCTAssertEqual(source.selectedMonth, 10)
        XCTAssertEqual(session.store.entries, source.entries,
                       "Use the emitted entries, not the stale source value from Published willSet")
        let edited = try source.exportData(), persisted = defaults.data(forKey: storageKey)
        session.motion.select(session.store) { session.store.period = .year }
        XCTAssertEqual(try source.exportData(), edited)
        XCTAssertEqual(defaults.data(forKey: storageKey), persisted)
        session.motion.cancel()
    }

    func testCalendarFollowKeepsHistoricalPerformanceMonthAndAllDatedAmounts() throws {
        let (source, defaults) = makeSource()
        source.useLiveCalendar(now: RewardsStore.date("2026-11-30")!, timeZone: TimeZone(secondsFromGMT: 0)!)
        source.selectedMonth = 10
        let session = StudioPerformanceSession(source: source), money = source.entries
        source.useLiveCalendar(now: RewardsStore.date("2026-12-02")!, timeZone: TimeZone(secondsFromGMT: 0)!)
        let advanced = try source.exportData(), persisted = defaults.data(forKey: storageKey)
        session.followCalendar(from: source)
        XCTAssertEqual(session.store.currentDateID, "2026-12-02")
        XCTAssertEqual(session.store.effectiveReferenceDate, "2026-12-01")
        XCTAssertEqual(session.store.selectedMonth, 10)
        XCTAssertEqual(session.store.entries, money)
        XCTAssertEqual(try source.exportData(), advanced)
        XCTAssertEqual(defaults.data(forKey: storageKey), persisted)
    }

    func testDateSheetSelectionSynchronizesOnlyLocalMotionAfterThePublishedChange() async {
        let (source, _) = makeSource(), session = StudioPerformanceSession(source: source)
        session.store.selectedMonth = 9
        for _ in 0..<10 { await Task.yield() }
        XCTAssertTrue(session.motion.loading)
        XCTAssertEqual(session.motion.previous?.month, 10)
        XCTAssertEqual(source.selectedMonth, 10)
        complete(session.motion)
        session.store.selectedMonth = 10
        for _ in 0..<10 { await Task.yield() }
        XCTAssertFalse(session.motion.loading)
        session.motion.cancel()
    }
}
