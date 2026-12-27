import XCTest
@testable import RewardsDashboard

@MainActor final class StudioPerformanceOpeningTests: XCTestCase {
    private final class Clock {
        var now: TimeInterval
        init(_ now: TimeInterval) { self.now = now }
    }

    func testMountingOneHundredMillisecondsLateKeepsTheHandlerDeadlines() throws {
        let clock = Clock(100), opening = StudioPerformanceOpening(now: { clock.now })
        let request = opening.start()
        clock.now = 100.1
        let initial = try XCTUnwrap(opening.refresh(request))
        XCTAssertEqual(initial.stage, .white)
        XCTAssertEqual(initial.nextDeadline!, 100 + 47.0 / 60, accuracy: 0.000000001)
        XCTAssertEqual(initial.grayPhaseOrigin, 100 + 47.0 / 60, accuracy: 0.000000001)
        XCTAssertEqual(initial.nextDeadline! - clock.now, 47.0 / 60 - 0.1, accuracy: 0.000000001)
        clock.now = 100 + 47.0 / 60
        let gray = try XCTUnwrap(opening.refresh(request))
        XCTAssertEqual(gray.stage, .gray)
        XCTAssertEqual(gray.nextDeadline!, 101.5, accuracy: 0.000000001)
        clock.now = 101.5
        XCTAssertEqual(opening.refresh(request)?.stage, .values)
    }

    func testLateGrayWakeConsumesDelayInsteadOfExtendingGrayOrResettingItsPulse() throws {
        let clock = Clock(20), opening = StudioPerformanceOpening(now: { clock.now })
        let request = opening.start()
        clock.now = 21
        let gray = try XCTUnwrap(opening.refresh(request))
        XCTAssertEqual(gray.stage, .gray)
        XCTAssertEqual(gray.grayPhaseOrigin, 20 + 47.0 / 60, accuracy: 0.000000001)
        XCTAssertEqual(gray.grayElapsed, 1 - 47.0 / 60, accuracy: 0.000000001)
        XCTAssertEqual(gray.nextDeadline!, 21.5, accuracy: 0.000000001)
        clock.now = 21.5
        let ready = try XCTUnwrap(opening.refresh(request))
        XCTAssertEqual(ready.stage, .values)
        XCTAssertNil(ready.nextDeadline)
    }

    func testMountAfterBothDeadlinesRevealsValuesWithoutReplayingWhiteOrGray() async {
        let clock = Clock(10), opening = StudioPerformanceOpening(now: { clock.now })
        let request = opening.start()
        clock.now = 11.6
        var waits: [TimeInterval] = []
        await opening.run(request, sleepUntil: { waits.append($0) })
        XCTAssertEqual(opening.stage, .values)
        XCTAssertTrue(waits.isEmpty)
    }

    func testRunnerWaitsForAbsoluteDeadlinesEvenWhenTheFirstWaitResumesLate() async {
        let clock = Clock(100), opening = StudioPerformanceOpening(now: { clock.now })
        let request = opening.start()
        clock.now = 100.1
        var waits: [TimeInterval] = []
        var stages: [StudioPerformanceOpening.Stage] = []
        await opening.run(request, sleepUntil: { deadline in
            waits.append(deadline)
            stages.append(opening.stage)
            clock.now = waits.count == 1 ? 101 : deadline
        })
        XCTAssertEqual(waits.count, 2)
        XCTAssertEqual(waits[0], 100 + 47.0 / 60, accuracy: 0.000000001)
        XCTAssertEqual(waits[1], 101.5, accuracy: 0.000000001)
        XCTAssertEqual(stages, [.white, .gray])
        XCTAssertEqual(opening.stage, .values)
    }

    func testCloseAndReopenRejectBothStaleGrayAndValuesCallbacks() throws {
        let clock = Clock(0), opening = StudioPerformanceOpening(now: { clock.now })
        let old = opening.start()
        clock.now = 0.4
        opening.cancel()
        XCTAssertEqual(opening.stage, .white, "Closing must not flash values into the outgoing loader")
        let current = opening.start()
        XCTAssertGreaterThan(current.id, old.id)
        clock.now = 47.0 / 60
        XCTAssertNil(opening.refresh(old))
        XCTAssertEqual(opening.stage, .white)
        clock.now = 1.5
        XCTAssertNil(opening.refresh(old))
        XCTAssertEqual(opening.refresh(current)?.stage, .gray)
        clock.now = 1.9
        XCTAssertEqual(opening.refresh(current)?.stage, .values)
        let grayOrigin = try XCTUnwrap(opening.snapshot(for: current)).grayPhaseOrigin
        opening.cancel()
        XCTAssertNil(opening.refresh(current))
        XCTAssertEqual(opening.token, current, "Retain the outgoing pulse origin while invalidating its callbacks")
        XCTAssertEqual(grayOrigin, current.startedAt + 47.0 / 60, accuracy: 0.000000001)
    }

    func testRunnerRejectsAnOldWakeAfterANewOpeningStartsEvenWithoutACancellationError() async {
        let clock = Clock(0), opening = StudioPerformanceOpening(now: { clock.now })
        let old = opening.start()
        var current: StudioPerformanceOpening.Token?
        var waits = 0
        await opening.run(old, sleepUntil: { _ in
            waits += 1
            opening.cancel()
            clock.now = 0.4
            current = opening.start()
            clock.now = 0.8
            // Simulate an already-queued callback which returns normally despite
            // cancellation. The old runner must not advance the new destination.
        })
        XCTAssertEqual(waits, 1)
        XCTAssertNotNil(current)
        XCTAssertEqual(opening.stage, .white)
        XCTAssertEqual(opening.token, current)
    }

    func testCancellingDuringGrayKeepsTheOutgoingStageAndOriginalPulseOrigin() throws {
        let clock = Clock(10), opening = StudioPerformanceOpening(now: { clock.now })
        let request = opening.start()
        clock.now = 11
        XCTAssertEqual(opening.refresh(request)?.stage, .gray)
        opening.cancel()
        clock.now = 11.1
        XCTAssertEqual(opening.stage, .gray)
        XCTAssertEqual(try XCTUnwrap(opening.grayPhaseOrigin), 10 + 47.0 / 60, accuracy: 0.000000001)
        XCTAssertEqual(opening.grayElapsed, 1.1 - 47.0 / 60, accuracy: 0.000000001)
        XCTAssertNil(opening.refresh(request))
    }

    func testFirstPresentedP50IsUniqueAndKeepsTheRequestTimestampImmutable() throws {
        let clock = Clock(100), opening = StudioPerformanceOpening(now: { clock.now })
        let request = opening.start()
        XCTAssertFalse(opening.anchorPresentedNavigation(request, atP50: .nan))
        XCTAssertFalse(opening.anchorPresentedNavigation(request, atP50: .infinity))
        XCTAssertFalse(opening.anchorPresentedNavigation(request, atP50: 99))
        clock.now = 100.4
        XCTAssertTrue(opening.anchorPresentedNavigation(request, atP50: 100.4))
        XCTAssertEqual(opening.presentedNavigationAnchor, 100.4)
        XCTAssertEqual(request.startedAt, 100)
        let origin = try XCTUnwrap(opening.effectiveOrigin(for: request))
        XCTAssertEqual(origin, 100.4 - (47.0 / 60 - 0.71625207296848), accuracy: 0.000000001)
        XCTAssertFalse(opening.anchorPresentedNavigation(request, atP50: 100.7))
        XCTAssertEqual(opening.effectiveOrigin(for: request), origin)
    }

    func testPreMountingDelayDoesNotChangeDurationsAfterThePresentedNavigationP50() throws {
        for preMountDelay in [0.0, 0.4, 1.8] {
            let clock = Clock(10), opening = StudioPerformanceOpening(now: { clock.now })
            let request = opening.start()
            let p50 = 10 + preMountDelay + (47.0 / 60 - 0.71625207296848)
            clock.now = p50
            XCTAssertTrue(opening.anchorPresentedNavigation(request, atP50: p50))
            let first = try XCTUnwrap(opening.snapshot(for: request))
            let grayDeadline = try XCTUnwrap(first.nextDeadline)
            XCTAssertEqual(first.stage, .white)
            XCTAssertEqual(grayDeadline - p50, 0.71625207296848, accuracy: 0.000000001)
            clock.now = grayDeadline - 0.0000001
            XCTAssertEqual(opening.refresh(request)?.stage, .white)
            clock.now = grayDeadline
            let gray = try XCTUnwrap(opening.refresh(request))
            XCTAssertEqual(gray.stage, .gray)
            let valuesDeadline = try XCTUnwrap(gray.nextDeadline)
            XCTAssertEqual(valuesDeadline - grayDeadline, 43.0 / 60, accuracy: 0.000000001)
            XCTAssertEqual(valuesDeadline - p50, 0.71625207296848 + 43.0 / 60, accuracy: 0.000000001)
            clock.now = valuesDeadline
            XCTAssertEqual(opening.refresh(request)?.stage, .values)
            XCTAssertEqual(opening.token?.startedAt, 10)
        }
    }

    func testCancelledAndStaleAnchorsCannotRebaseANewOpeningOrResetOutgoingGray() throws {
        let clock = Clock(0), opening = StudioPerformanceOpening(now: { clock.now })
        let old = opening.start()
        clock.now = 0.5
        XCTAssertTrue(opening.anchorPresentedNavigation(old, atP50: 0.5))
        let grayOrigin = try XCTUnwrap(opening.grayPhaseOrigin)
        clock.now = grayOrigin + 0.1
        XCTAssertEqual(opening.refresh(old)?.stage, .gray)
        opening.cancel()
        XCTAssertFalse(opening.anchorPresentedNavigation(old, atP50: clock.now))
        XCTAssertNil(opening.effectiveOrigin(for: old))
        XCTAssertNil(opening.snapshot(for: old))
        XCTAssertEqual(opening.presentedNavigationAnchor, 0.5)
        XCTAssertEqual(opening.grayPhaseOrigin, grayOrigin)
        XCTAssertEqual(opening.stage, .gray)
        let current = opening.start()
        XCTAssertNil(opening.presentedNavigationAnchor)
        XCTAssertFalse(opening.anchorPresentedNavigation(old, atP50: clock.now + 0.2))
        clock.now += 0.4
        XCTAssertTrue(opening.anchorPresentedNavigation(current, atP50: clock.now))
        let currentOrigin = opening.effectiveOrigin(for: current)
        XCTAssertFalse(opening.anchorPresentedNavigation(old, atP50: clock.now + 2))
        XCTAssertNil(opening.refresh(old))
        XCTAssertEqual(opening.effectiveOrigin(for: current), currentOrigin)
    }

    func testRunnerUsesPresentedNavigationDeadlinesAfterALateGrayWake() async {
        let clock = Clock(100), opening = StudioPerformanceOpening(now: { clock.now })
        let request = opening.start()
        let p50 = 100.4 + (47.0 / 60 - 0.71625207296848)
        clock.now = p50
        XCTAssertTrue(opening.anchorPresentedNavigation(request, atP50: p50))
        var waits: [TimeInterval] = []
        await opening.run(request, sleepUntil: { deadline in
            waits.append(deadline)
            clock.now = waits.count == 1 ? deadline + 0.1 : deadline
        })
        XCTAssertEqual(waits.count, 2)
        XCTAssertEqual(waits[0], 100.4 + 47.0 / 60, accuracy: 0.000000001)
        XCTAssertEqual(waits[1], 101.9, accuracy: 0.000000001)
        XCTAssertEqual(opening.stage, .values)
        XCTAssertEqual(request.startedAt, 100)
    }

    func testOpeningClockNeverChangesCalendarOrPersistedDashboardMoney() async throws {
        let suite = "StudioPerformanceOpeningTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let source = RewardsStore(defaults: defaults, loadSaved: false)
        source.entries = [RewardEntry(id: "2026-10-31", standard: 12.34, additional: 56.78),
                          RewardEntry(id: "2026-12-05", standard: 90.12, additional: 34.56)]
        source.useLiveCalendar(now: RewardsStore.date("2026-11-18")!, timeZone: TimeZone(secondsFromGMT: 0)!)
        source.selectedMonth = 10
        let original = try source.exportData(), persisted = defaults.data(forKey: "RewardsDashboard.snapshot.v1")
        let session = StudioPerformanceSession(source: source)
        let localSnapshot = try session.store.exportData()
        let clock = Clock(100), opening = StudioPerformanceOpening(now: { clock.now })
        let request = opening.start()
        clock.now = 100.4
        XCTAssertTrue(opening.anchorPresentedNavigation(request, atP50: clock.now))
        await opening.run(request, sleepUntil: { clock.now = $0 })
        opening.cancel()
        let next = opening.start()
        clock.now += 1
        _ = opening.refresh(next)
        opening.cancel()
        XCTAssertEqual(try source.exportData(), original)
        XCTAssertEqual(defaults.data(forKey: "RewardsDashboard.snapshot.v1"), persisted)
        XCTAssertEqual(try session.store.exportData(), localSnapshot)
        XCTAssertEqual(source.currentDateID, "2026-11-18")
        XCTAssertEqual(session.store.currentDateID, source.currentDateID)
        XCTAssertEqual(source.entries.last?.id, "2026-12-05")
    }
}
