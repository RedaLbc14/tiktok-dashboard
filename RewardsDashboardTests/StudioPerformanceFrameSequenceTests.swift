import XCTest
@testable import RewardsDashboard

@MainActor final class StudioPerformanceFrameSequenceTests: XCTestCase {
    func testInspectionFollowsTheFirstSubmittedBarsFrame() {
        var sequence = StudioPerformanceFrameSequence()
        sequence.advance(timestamp: 10, targetTimestamp: 10 + 1.0 / 60,
                         requestedStage: .values, ready: true)
        XCTAssertEqual(sequence.surface, .bars)
        sequence.advance(timestamp: 10 + 1.0 / 60, targetTimestamp: 10 + 2.0 / 60,
                         requestedStage: .values, ready: true)
        XCTAssertEqual(sequence.surface, .inspected)
        XCTAssertFalse(sequence.finished)
        sequence.advance(timestamp: 10 + 3.0 / 60, targetTimestamp: 10 + 4.0 / 60,
                         requestedStage: .values, ready: true)
        XCTAssertFalse(sequence.finished, "Do not tear down the warming surfaces on the reveal frame")
        sequence.advance(timestamp: 10 + 4.0 / 60, targetTimestamp: 10 + 5.0 / 60,
                         requestedStage: .values, ready: true)
        XCTAssertTrue(sequence.finished)
    }

    func testUnreadyInspectionDoesNotRevealBarsBeforeItsContentIsPrepared() {
        var sequence = StudioPerformanceFrameSequence()
        sequence.advance(timestamp: 1, targetTimestamp: 1.016,
                         requestedStage: .gray, ready: false)
        XCTAssertEqual(sequence.surface, .gray)
        sequence.advance(timestamp: 1.5, targetTimestamp: 1.516,
                         requestedStage: .values, ready: false)
        XCTAssertEqual(sequence.surface, .gray)
        sequence.advance(timestamp: 1.516, targetTimestamp: 1.532,
                         requestedStage: .values, ready: true)
        XCTAssertEqual(sequence.surface, .bars)
        sequence.advance(timestamp: 1.532, targetTimestamp: 1.548,
                         requestedStage: .values, ready: true)
        XCTAssertEqual(sequence.surface, .inspected)
    }

    func testARepeatedCallbackBeforeTheSubmittedFrameDoesNotRevealInspection() {
        var sequence = StudioPerformanceFrameSequence()
        sequence.advance(timestamp: 2, targetTimestamp: 2.016667,
                         requestedStage: .values, ready: true)
        sequence.advance(timestamp: 2.008333, targetTimestamp: 2.016667,
                         requestedStage: .values, ready: true)
        XCTAssertEqual(sequence.surface, .bars)
        sequence.advance(timestamp: 2.016667, targetTimestamp: 2.033334,
                         requestedStage: .values, ready: true)
        XCTAssertEqual(sequence.surface, .inspected)
    }

    func testALateCallbackConsumesTheFrameDeadlineRatherThanSleepingAgain() {
        var sequence = StudioPerformanceFrameSequence()
        sequence.advance(timestamp: 3, targetTimestamp: 3.016667,
                         requestedStage: .values, ready: true)
        sequence.advance(timestamp: 3.1, targetTimestamp: 3.116667,
                         requestedStage: .values, ready: true)
        XCTAssertEqual(sequence.surface, .inspected)
    }

    func testManualPressCancelsThePendingAutomaticFrameGate() {
        var sequence = StudioPerformanceFrameSequence()
        sequence.advance(timestamp: 4, targetTimestamp: 4.016667,
                         requestedStage: .values, ready: true)
        sequence.releaseManualInspection()
        XCTAssertEqual(sequence.surface, .inspected)
        XCTAssertTrue(sequence.manual)
        sequence.advance(timestamp: 4.016667, targetTimestamp: 4.033334,
                         requestedStage: .values, ready: true)
        XCTAssertEqual(sequence.surface, .inspected)
    }

    func testManualCancellationDuringGrayDoesNotExposeTheRealPageEarly() {
        var sequence = StudioPerformanceFrameSequence()
        sequence.advance(timestamp: 5, targetTimestamp: 5.016667,
                         requestedStage: .gray, ready: true)
        sequence.releaseManualInspection()
        XCTAssertEqual(sequence.surface, .gray)
        sequence.advance(timestamp: 5.1, targetTimestamp: 5.116667,
                         requestedStage: .gray, ready: true)
        XCTAssertEqual(sequence.surface, .gray)
        sequence.advance(timestamp: 5.5, targetTimestamp: 5.516667,
                         requestedStage: .values, ready: true)
        XCTAssertEqual(sequence.surface, .inspected)
    }

    func testPopFreezesTheOutgoingPixelsAndRejectsOldTicks() {
        var sequence = StudioPerformanceFrameSequence()
        sequence.advance(timestamp: 6, targetTimestamp: 6.016667,
                         requestedStage: .gray, ready: true)
        sequence.cancel()
        sequence.advance(timestamp: 7, targetTimestamp: 7.016667,
                         requestedStage: .values, ready: true)
        sequence.releaseManualInspection()
        XCTAssertEqual(sequence.surface, .gray)
        XCTAssertTrue(sequence.cancelled)
        XCTAssertFalse(sequence.finished)
    }
}
