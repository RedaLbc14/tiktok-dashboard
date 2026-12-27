import XCTest
import CoreGraphics
@testable import RewardsDashboard

@MainActor final class StudioPerformanceNavigationPlanTests: XCTestCase {
    private func curve(_ points: [(Double, Double)], duration: Double = 1) -> StudioMotionCurve {
        StudioMotionCurve(duration: duration,
                         samples: points.map { StudioMotionSample(time: $0.0, progress: $0.1) })
    }

    func testP50InterpolatesTheProgressCrossingAtItsNonuniformSampleTimes() throws {
        let source = curve([(0, 0), (0.03, 0.1), (0.18, 0.35), (0.42, 0.8), (1.2, 1)], duration: 1.2)
        let plan = try XCTUnwrap(StudioPerformanceNavigationPlan(begin: 100, width: 440, curve: source))
        // Half progress is one third of the way from t=0.18 to t=0.42, not
        // half of the duration or the time of a nearest sampled progress.
        XCTAssertEqual(plan.elapsedP50, 0.26, accuracy: 0.000000001)
        XCTAssertEqual(plan.p50, 100.26, accuracy: 0.000000001)
        XCTAssertEqual(plan.normalizedTimes.count, 5)
        XCTAssertEqual(plan.normalizedTimes[1], 0.025, accuracy: 0.000000001)
        XCTAssertEqual(plan.normalizedTimes[2], 0.15, accuracy: 0.000000001)
        XCTAssertEqual(plan.normalizedTimes[3], 0.35, accuracy: 0.000000001)
        XCTAssertEqual(plan.progress, [0, 0.1, 0.35, 0.8, 1])
    }

    func testP50UsesTheBeginningOfAnExactlyHalfwayPlateau() throws {
        let source = curve([(0, 0), (0.1, 0.5), (0.3, 0.5), (0.9, 1)], duration: 0.9)
        let plan = try XCTUnwrap(StudioPerformanceNavigationPlan(begin: 10, width: 440, curve: source))
        XCTAssertEqual(plan.elapsedP50, 0.1, accuracy: 0.000000001)
        XCTAssertEqual(plan.p50, 10.1, accuracy: 0.000000001)
    }

    func testAPlateauBelowHalfwayDoesNotInventAnEarlierCrossing() throws {
        let source = curve([(0, 0), (0.12, 0.3), (0.5, 0.3), (0.7, 0.7), (1, 1)])
        let plan = try XCTUnwrap(StudioPerformanceNavigationPlan(begin: 0, width: 440, curve: source))
        XCTAssertEqual(plan.elapsedP50, 0.6, accuracy: 0.000000001)
    }

    func testOneCommonBeginProducesAbsoluteNavigationLoadingAndPanelDeadlines() throws {
        let source = curve([(0, 0), (0.07, 0.5), (0.6, 1)], duration: 0.6)
        let plan = try XCTUnwrap(StudioPerformanceNavigationPlan(begin: 500, width: 440, curve: source))
        XCTAssertEqual(plan.begin, 500)
        XCTAssertEqual(plan.width, 440)
        XCTAssertEqual(plan.end, 500.6, accuracy: 0.000000001)
        XCTAssertEqual(plan.p50, 500.07, accuracy: 0.000000001)
        XCTAssertEqual(plan.openingOrigin, 500.07 - (47.0 / 60 - 0.71625207296848), accuracy: 0.000000001)
        XCTAssertEqual(plan.grayAt - plan.openingOrigin, 47.0 / 60, accuracy: 0.000000001)
        XCTAssertEqual(plan.grayAt - plan.p50, 0.71625207296848, accuracy: 0.000000001)
        XCTAssertEqual(plan.valuesAt - plan.grayAt, 43.0 / 60, accuracy: 0.000000001)
        XCTAssertEqual(plan.valuesAt - plan.openingOrigin, 1.5, accuracy: 0.000000001)
        XCTAssertEqual(plan.panelAt - plan.valuesAt, 1.0 / 60, accuracy: 0.000000001)
    }

    func testMovingTheCommonBeginTranslatesEveryDeadlineWithoutRetimingTheCurve() throws {
        let source = curve([(0, 0), (0.05, 0.2), (0.2, 0.7), (0.7, 1)], duration: 0.7)
        let first = try XCTUnwrap(StudioPerformanceNavigationPlan(begin: 100, width: 440, curve: source))
        let late = try XCTUnwrap(StudioPerformanceNavigationPlan(begin: 100.4, width: 440, curve: source))
        for (a, b) in [(first.end, late.end), (first.p50, late.p50),
                       (first.openingOrigin, late.openingOrigin), (first.grayAt, late.grayAt),
                       (first.valuesAt, late.valuesAt), (first.panelAt, late.panelAt)] {
            XCTAssertEqual(b - a, 0.4, accuracy: 0.000000001)
        }
        XCTAssertEqual(first.duration, late.duration)
        XCTAssertEqual(first.elapsedP50, late.elapsedP50)
        XCTAssertEqual(first.normalizedTimes, late.normalizedTimes)
        XCTAssertEqual(first.progress, late.progress)
    }

    func testRecordedNative17CurveIsValidAndHasItsMeasuredP50() throws {
        let source = StudioMotion.curve("performance-push17pm")
        let plan = try XCTUnwrap(StudioPerformanceNavigationPlan(begin: 100, width: 440, curve: source),
                                 "The native driver must use the packaged measured curve, not an empty fallback")
        XCTAssertEqual(plan.duration, 32.0 / 60, accuracy: 0.000000001)
        XCTAssertEqual(plan.elapsedP50, 0.0670812604, accuracy: 0.000000001)
        XCTAssertEqual(plan.progress.first, 0)
        XCTAssertEqual(plan.progress.last, 1)
        XCTAssertEqual(plan.normalizedTimes.first, 0)
        XCTAssertEqual(plan.normalizedTimes.last, 1)
    }

    func testInvalidClockWidthAndDurationAreRejectedBeforeScheduling() {
        let valid = curve([(0, 0), (1, 1)])
        for value in [Double.nan, .infinity, -.infinity] {
            XCTAssertNil(StudioPerformanceNavigationPlan(begin: value, width: 440, curve: valid))
        }
        for value in [Double.nan, .infinity, -.infinity, 0, -1] {
            XCTAssertNil(StudioPerformanceNavigationPlan(begin: 100, width: CGFloat(value), curve: valid))
            XCTAssertNil(StudioPerformanceNavigationPlan(begin: 100, width: 440,
                curve: curve([(0, 0), (1, 1)], duration: value)))
        }
    }

    func testMissingOrInvalidSampleTimesAreRejected() {
        let invalid: [[(Double, Double)]] = [
            [], [(0, 0)], [(0, 0), (0.5, 0.3), (0.5, 0.7), (1, 1)],
            [(0, 0), (0.6, 0.3), (0.4, 0.7), (1, 1)],
            [(0, 0), (-0.1, 0.5), (1, 1)], [(0, 0), (1.1, 0.5), (1, 1)],
            [(0, 0), (.nan, 0.5), (1, 1)], [(0, 0), (.infinity, 0.5), (1, 1)],
        ]
        for (index, points) in invalid.enumerated() {
            XCTAssertNil(StudioPerformanceNavigationPlan(begin: 100, width: 440, curve: curve(points)), "Invalid time case \(index)")
        }
    }

    func testNonfiniteOutOfRangeOrDecreasingProgressIsRejected() {
        for value in [Double.nan, .infinity, -.infinity, -0.001, 1.001] {
            XCTAssertNil(StudioPerformanceNavigationPlan(begin: 100, width: 440,
                curve: curve([(0, 0), (0.5, value), (1, 1)])))
        }
        XCTAssertNil(StudioPerformanceNavigationPlan(begin: 100, width: 440,
            curve: curve([(0, 0), (0.25, 0.6), (0.75, 0.5), (1, 1)])))
    }

    func testEndpointToleranceMatchesThePlanValidationUsedByTheDriver() {
        let withinTolerance = curve([(0.0000005, 0.0000005), (0.5, 0.5), (0.9999995, 0.9999995)])
        XCTAssertNotNil(StudioPerformanceNavigationPlan(begin: 100, width: 440, curve: withinTolerance))
        for points in [[(0.000002, 0.0), (1.0, 1.0)],
                       [(0.0, 0.0), (0.999998, 1.0)],
                       [(0.0, 0.000002), (1.0, 1.0)],
                       [(0.0, 0.0), (1.0, 0.999998)]] {
            XCTAssertNil(StudioPerformanceNavigationPlan(begin: 100, width: 440, curve: curve(points)))
        }
    }
}
