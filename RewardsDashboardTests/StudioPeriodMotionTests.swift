import XCTest
import SwiftUI
import QuartzCore
import UIKit
@testable import RewardsDashboard

@MainActor final class StudioPeriodMotionTests: XCTestCase {
    func testReferenceViewportRetainsTheOriginalCanvasExactly() {
        let layout = DashboardViewport.reference
        XCTAssertEqual(layout.scale, 1)
        XCTAssertEqual(layout.logicalHeight, 926)
        XCTAssertEqual(layout.topInset, 44)
        XCTAssertEqual(layout.bottomInset, 34)
        XCTAssertEqual(layout.sheetHeight(342), 342)
        XCTAssertEqual(layout.canvasWidth, 428)
        XCTAssertEqual(layout.cardWidth, 404)
        XCTAssertEqual(layout.chartWidth, 372)
        XCTAssertEqual(layout.topInset + 55, 99)
    }

    func testNative17ViewportUsesMeasuredChromeAndUnscaledTypography() {
        let layout = DashboardViewport(size: CGSize(width: 440, height: 956),
            safeAreaInsets: EdgeInsets(top: 62, leading: 0, bottom: 34, trailing: 0))
        XCTAssertEqual(layout.scale, 1)
        XCTAssertEqual(layout.canvasWidth, 440)
        XCTAssertEqual(layout.cardWidth, 416)
        XCTAssertEqual(layout.chartWidth, 384)
        XCTAssertEqual(layout.topInset, 51)
        XCTAssertEqual(layout.topAdjustment, 7)
        XCTAssertEqual(layout.bottomInset, 34)
        XCTAssertEqual(layout.logicalHeight, 956)
        // The new native recording places the dashboard’s white card at318px.
        XCTAssertEqual(layout.topInset + 55, 106)
    }

    func testBottomSheetKeepsItsActionAboveTheNativeHomeIndicator() {
        let layout = DashboardViewport(size: CGSize(width: 440, height: 956),
            safeAreaInsets: EdgeInsets(top: 62, leading: 0, bottom: 34, trailing: 0))
        let buttonBottom = 956 - (layout.sheetHeight(342) - 308) * layout.scale
        XCTAssertEqual(buttonBottom, 956 - 34, accuracy: 0.000001)
        XCTAssertEqual(layout.sheetHeight(676) - layout.bottomAdjustment, 676)
    }

    func testViewportHasFiniteFallbackInsetsBeforeItsFirstWindowLayout() {
        let layout = DashboardViewport(size: .zero, safeAreaInsets: EdgeInsets())
        XCTAssertTrue(layout.scale.isFinite)
        XCTAssertEqual(layout.cardWidth, 404)
        XCTAssertEqual(layout.chartWidth, 372)
        XCTAssertEqual(layout.topInset, 44)
        XCTAssertEqual(layout.bottomInset, 34)
    }

    private func creator() -> RewardsStore {
        let name = "StudioPeriodMotionTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        let store = RewardsStore(defaults: defaults, loadSaved: false)
        StudioStore(defaults: defaults, loadSaved: false).selectProfile(.creator, rewards: store)
        return store
    }

    func testCreatorLiveCalendarUsesTheRecordedChartGridWithoutADateOverride() {
        let store = creator()
        let amounts = store.entries
        store.referenceDateOverride = nil
        store.useLiveCalendar(now: ISO8601DateFormatter().date(from: "2026-11-03T12:00:00Z")!,
                              timeZone: TimeZone(secondsFromGMT: 0)!, selectCurrentPeriod: true)
        XCTAssertEqual(store.effectiveReferenceDate, "2026-11-02")
        XCTAssertEqual(store.chartMaximum, 66)
        XCTAssertEqual(StudioPeriodMotion.plotLeft(store), 20)
        store.period = .year
        XCTAssertEqual(store.chartMaximum, 2139)
        XCTAssertEqual(StudioPeriodMotion.plotLeft(store), 28)
        XCTAssertEqual(store.entries, amounts)
    }

    func testPinnedCalendarDoesNotSwitchTheOriginalScreenshotGrid() {
        let suite = "OriginalGridTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let store = RewardsStore(defaults: defaults, loadSaved: false)
        let amounts = store.entries
        store.period = .year
        let originalLeft = StudioPeriodMotion.plotLeft(store)
        store.referenceDateOverride = "2026-11-14"
        XCTAssertEqual(StudioPeriodMotion.plotLeft(store), originalLeft)
        XCTAssertEqual(originalLeft, 22.666667, accuracy: 0.000001)
        XCTAssertEqual(store.entries, amounts)
    }

    func testEditedOriginalAmountsUseTheSameVideoGridAsCreatorAmounts() {
        for (period, count, maximum, left) in [(DashboardPeriod.month, 30, 75.0, 20.0),
            (.month, 31, 156, 25.333333), (.year, 12, 2139, 28)] {
            let original = StudioChartLayout.plotLeft(profile: "original", period: period, count: count, maximum: maximum)
            let creator = StudioChartLayout.plotLeft(profile: "creator", period: period, count: count, maximum: maximum)
            XCTAssertEqual(Double(original), left, accuracy: 0.000001)
            XCTAssertEqual(original, creator)
        }
    }

    func testSameStoredAmountsHaveTheSameRenderedScaleInBothProfiles() {
        let store = creator()
        store.period = .year
        let saved = store.entries
        let expected = StudioChartLayout.maximum(store.visibleEntries)
        XCTAssertEqual(expected, 2139)
        store.referenceProfile = "original"
        XCTAssertEqual(StudioChartLayout.maximum(store.visibleEntries), expected)
        XCTAssertEqual(StudioPeriodMotion.plotLeft(store), 28)
        let motion = StudioPeriodMotion()
        motion.remember(store)
        motion.select(store) { store.period = .month; store.selectedMonth = 11 }
        XCTAssertEqual(motion.previous?.maximum, expected)
        XCTAssertEqual(StudioChartLayout.maximum(store.visibleEntries), 66)
        XCTAssertEqual(store.entries, saved)
    }

    func testFirstVisitKeepsOldChartUntilReadyAndCachedVisitsAreImmediate() async throws {
        let store = creator(), motion = StudioPeriodMotion()
        let saved = store.entries
        motion.remember(store)
        motion.select(store) { store.selectedMonth = 10 }
        XCTAssertTrue(motion.loading)
        XCTAssertEqual(store.total, 1942.84)
        XCTAssertEqual(RewardEntry.money(motion.previous!.entries.reduce(0) { $0 + $1.total }), 100.31)
        try await Task.sleep(nanoseconds: 350_000_000)
        XCTAssertFalse(motion.loading)
        motion.select(store) { store.selectedMonth = 11 }
        XCTAssertFalse(motion.loading)
        XCTAssertEqual(store.total, 100.31)
        motion.select(store) { store.selectedMonth = 10 }
        XCTAssertFalse(motion.loading)
        XCTAssertEqual(store.entries, saved, "Presentation must never rewrite the financial values")
    }

    func testReturningToCachedPeriodCancelsAnUnfinishedLoadingPhase() async throws {
        let store = creator(), motion = StudioPeriodMotion()
        motion.remember(store)
        motion.select(store) { store.period = .year }
        XCTAssertTrue(motion.loading)
        motion.select(store) { store.period = .month }
        XCTAssertFalse(motion.loading)
        try await Task.sleep(nanoseconds: 350_000_000)
        XCTAssertFalse(motion.loading)
        XCTAssertNil(motion.previous)
        XCTAssertEqual(store.total, 100.31)
    }

    func testMountedPresentationOwnsCompletionInsteadOfThePreparationTimer() async throws {
        let store = creator(), motion = StudioPeriodMotion()
        let saved = store.entries
        motion.remember(store)
        motion.select(store) { store.period = .year }
        let request = motion.generation
        motion.attachPresentation(generation: request)
        try await Task.sleep(nanoseconds: 350_000_000)
        XCTAssertTrue(motion.loading, "A mounted surface completes from its native presentation, not a timer started before rendering")
        motion.presentationDidStart(generation: request)
        motion.presentationDidFinish(generation: request)
        XCTAssertFalse(motion.loading)
        XCTAssertNil(motion.previous)
        XCTAssertEqual(store.total, 2204.61)
        XCTAssertEqual(store.entries, saved)
        motion.select(store) { store.period = .month; store.selectedMonth = 10 }
        let interrupted = motion.generation
        motion.attachPresentation(generation: interrupted)
        motion.presentationDidInterrupt(generation: interrupted)
        XCTAssertFalse(motion.loading, "Removing a mounted surface must not strand its prepared chart")
        XCTAssertEqual(store.total, 1942.84)
        XCTAssertEqual(store.entries, saved)
    }

    func testCancelledPresentationIsNotCachedAndCannotCompleteItsReplacement() {
        let store = creator(), motion = StudioPeriodMotion()
        motion.remember(store)
        motion.select(store) { store.period = .year }
        let abandoned = motion.generation
        motion.attachPresentation(generation: abandoned)
        motion.select(store) { store.period = .month }
        XCTAssertFalse(motion.loading)
        motion.select(store) { store.period = .year }
        XCTAssertTrue(motion.loading, "An interrupted period has not finished its first load")
        let replacement = motion.generation
        motion.attachPresentation(generation: replacement)
        motion.presentationDidFinish(generation: abandoned)
        XCTAssertTrue(motion.loading, "A stale CA completion must not hide a newer placeholder")
        motion.presentationDidFinish(generation: replacement)
        XCTAssertFalse(motion.loading)
        motion.select(store) { store.period = .month }
        motion.select(store) { store.period = .year }
        XCTAssertFalse(motion.loading, "The completed replacement is now cached")
    }
    func testTooltipScrubStartsAtItsVisiblePositionWhenInterrupted() {
        let curve = StudioMotion.curve("chart-tooltip")
        let first = StudioTooltipTransition(from: .zero, to: CGPoint(x: 100, y: 40), started: 10, curve: curve)
        let visible = first.position(at: 10.08)
        XCTAssertGreaterThan(visible.x, 0)
        XCTAssertLessThan(visible.x, 100)
        let reversed = first.retarget(to: CGPoint(x: -20, y: 60), at: 10.08, curve: curve)
        XCTAssertEqual(reversed.position(at: 10.08), visible, "A rapid scrub must continue from the displayed card, not jump to the previous target")
        XCTAssertEqual(reversed.position(at: 10.30), CGPoint(x: -20, y: 60))
    }

    func testTooltipCurveMatchesRecordedDailyScrubPositions() {
        let curve = StudioMotion.curve("chart-tooltip")
        XCTAssertEqual(curve.duration, 0.2)
        let motion = StudioTooltipTransition(from: CGPoint(x: 210, y: 0), to: CGPoint(x: 236, y: 0), started: 0, curve: curve)
        let observed: [(Double, Double)] = [(1.0/60,216),(2.0/60,221),(3.0/60,225),(4.0/60,229),(5.0/60,231),(6.0/60,233),(7.0/60,234),(11.0/60,236)]
        for (time,x) in observed { XCTAssertEqual(Double(motion.position(at: time).x), x, accuracy: 1.0) }
    }

    func testTooltipPeriodReflowMatchesNativeBorderTrace() {
        let curve = StudioMotion.curve("chart-tooltip-reflow")
        let motion = StudioTooltipTransition(from: CGPoint(x: -22, y: 0), to: CGPoint(x: 440, y: 0), started: 0, curve: curve)
        XCTAssertEqual(curve.duration, 0.3)
        for (time,x) in [(0.016667,82.0),(0.05,242.0),(0.083333,350.0),(0.15,414.0),(0.233333,438.0)] {
            XCTAssertEqual(Double(motion.position(at: time).x), x, accuracy: 0.01)
        }
        XCTAssertEqual(motion.position(at: 1), CGPoint(x: 440, y: 0))
    }

    func testFirstTooltipSelectionIsImmediateWithoutAnimatingFromScreenOrigin() {
        let point = CGPoint(x: 84, y: 32)
        let motion = StudioTooltipTransition(from: point, to: point, started: 0,
                                             curve: StudioMotionCurve(duration: 0, samples: []))
        XCTAssertEqual(motion.position(at: 0), point)
        XCTAssertEqual(motion.position(at: 10), point)
    }

    func testTooltipTracksTwoPointsInsideTheSameCategory() {
        let first = StudioTooltipPlacement.origin(at: CGPoint(x: 42, y: 76))
        let second = StudioTooltipPlacement.origin(at: CGPoint(x: 46, y: 120))
        XCTAssertEqual(second.x - first.x, 4, accuracy: 0.0001)
        XCTAssertEqual(second.y - first.y, 44, accuracy: 0.0001)
    }

    func testTooltipFlipsAtTheCardEdgeRatherThanTheChartMidpoint() {
        let right = StudioTooltipPlacement.origin(at: CGPoint(x: 158.666667, y: 91))
        XCTAssertEqual(right.x, 172.666667, accuracy: 0.0001)
        XCTAssertLessThan(right.x + StudioTooltipPlacement.size.width, StudioTooltipPlacement.right)
        let left = StudioTooltipPlacement.origin(at: CGPoint(x: 166.666667, y: 92))
        XCTAssertEqual(left.x, -16, accuracy: 0.0001)
        XCTAssertLessThan(left.x, right.x)
    }

    func testTooltipFitsItsContainingCardAtBothHorizontalExtremes() {
        for x in stride(from: CGFloat(13), through: CGFloat(372), by: 0.5) {
            let point = StudioTooltipPlacement.origin(at: CGPoint(x: x, y: 70))
            XCTAssertGreaterThanOrEqual(point.x, StudioTooltipPlacement.left)
            XCTAssertLessThanOrEqual(point.x + StudioTooltipPlacement.size.width, StudioTooltipPlacement.right + 0.0001)
        }
    }

    func testNative17LargeTapMoveMatchesTheRecordedReleaseRetargetTrajectory() {
        // First video frames592...606: a284px downward move changes its
        // deceleration when the tap is released about102ms after contact.
        // The input phase is inferred; the listed separator pixels are measured.
        let curve = StudioMotion.curve("chart-tooltip")
        let target = CGPoint(x: 0, y: 1400.0 / 3)
        let press = StudioTooltipTransition(from: CGPoint(x: 0, y: 1116.0 / 3),
                                           to: target, started: 0.001, curve: curve)
        let release = press.retarget(to: target, at: 0.103, curve: curve)
        let samples: [(Double, Double)] = [
            (0.016667,1179), (0.033334,1232), (0.05,1278),
            (0.066667,1315), (0.083334,1342), (0.1,1364),
            (0.116667,1373), (0.133334,1379), (0.15,1385),
            (0.166667,1390), (0.183334,1394), (0.2,1396),
            (0.216667,1398), (0.233334,1400)
        ]
        for (time, nativePixelY) in samples {
            let position = time < 0.103 ? press.position(at: time) : release.position(at: time)
            XCTAssertEqual(position.y * 3, nativePixelY, accuracy: 1.5,
                           "Native encoded border is quantized to raster pixels")
        }
    }

    func testNative17TooltipKeepsItsSizeWhileUsingTheWiderCardBoundary() {
        XCTAssertEqual(StudioTooltipPlacement.size.width * 3, 634, accuracy: 0.00001)
        XCTAssertEqual(StudioTooltipPlacement.size.height * 3, 259, accuracy: 0.00001)
        // At this touch x, the 428pt device flips left. The extra native12pt
        // of the440pt phone allows the same card to remain on the right.
        let reference = StudioTooltipPlacement.origin(at: CGPoint(x: 170, y: 110))
        let native17 = StudioTooltipPlacement.origin(at: CGPoint(x: 170, y: 110), chartWidth: 384)
        XCTAssertEqual(reference.x, -16, accuracy: 0.00001)
        XCTAssertEqual(native17.x, 184, accuracy: 0.00001)
        XCTAssertEqual(reference.y, native17.y)
        XCTAssertEqual(StudioTooltipPlacement.origin(at: CGPoint(x: 175, y: 110), chartWidth: 384).x,
                       -16, accuracy: 0.00001)
    }

    func testNative17TooltipFitsWiderCardWithoutRestrictingTouchHeight() {
        for x in stride(from: CGFloat(13), through: CGFloat(384), by: 0.5) {
            let lower = StudioTooltipPlacement.origin(at: CGPoint(x: x, y: 155), chartWidth: 384)
            let upper = StudioTooltipPlacement.origin(at: CGPoint(x: x, y: 12), chartWidth: 384)
            XCTAssertGreaterThanOrEqual(lower.x, -16)
            XCTAssertLessThanOrEqual(lower.x + StudioTooltipPlacement.size.width, 400.00001)
            XCTAssertEqual(lower.y - upper.y, 143, accuracy: 0.00001)
        }
    }

    func testLowerTouchesDoNotPinTheTooltipAboveTheAxisBaseline() {
        let point = StudioTooltipPlacement.origin(at: CGPoint(x: 240, y: 130))
        XCTAssertEqual(point.y, 86.8333335, accuracy: 0.0001)
        XCTAssertGreaterThan(point.y, 159.166667 - StudioTooltipPlacement.size.height)
    }

    func testAutomaticMonthlyInspectionMatchesBothRecordedNovemberDashboards() {
        // Video3: cached Nov2 panel left54/top50 in chart points. Nov14 video:
        // Nov13 panel pinned to the card's left edge, top49, despite a lower bar.
        let early = StudioTooltipPlacement.automaticOrigin(barCenter: 37.6, standard: 2.91, maximum: 66)
        XCTAssertEqual(early, CGPoint(x: 54, y: 50))
        let later = StudioTooltipPlacement.automaticOrigin(barCenter: 166.666667, standard: 3.81, maximum: 75)
        XCTAssertEqual(later, CGPoint(x: -16, y: 49))
    }

    func testClosedMonthAutomaticInspectionUsesTheRecordedOppositeSideAndHeight() {
        let september = StudioTooltipPlacement.automaticOrigin(barCenter: 366.133333, standard: 2.27, maximum: 90)
        let october = StudioTooltipPlacement.automaticOrigin(barCenter: 366.408602, standard: 2.82, maximum: 156)
        XCTAssertEqual(september.x, 139)
        XCTAssertEqual(october.x, 139)
        XCTAssertEqual(september.y, 52.666667, accuracy: 0.5, "Native source separator is within one raster row")
        XCTAssertEqual(october.y, 54, accuracy: 0.000001)
    }

    func testNative17AutomaticAnchorsMatchThreeRecordedPeriodsWithinOnePixel() {
        // Independent native source frames120.50,121.45 and123.20s. Compare
        // global origins with measured visible borders, allowing their raster
        // phase; rounding horizontally to a whole point failsSep andOct.
        let samples: [(center: CGFloat, standard: Double, maximum: Double, x: CGFloat, y: CGFloat)] = [
            (377.9333333333, 2.27, 90, 534.91505, 1165.39239),
            (378.2150537581, 3.82, 216, 535.38513, 1168.83397),
            (222.59999985, 0.84, 138, 68.49065, 1173.95162)
        ]
        for sample in samples {
            let point = StudioTooltipPlacement.automaticOrigin(barCenter: sample.center,
                standard: sample.standard, maximum: sample.maximum, chartWidth: 384)
            XCTAssertEqual(84 + point.x * 3, sample.x, accuracy: 1)
            XCTAssertEqual(1008 + point.y * 3, sample.y, accuracy: 1)
        }
    }

    func testPaintedBlueHeightsMatchFiveIndependentNativeVideoSamples() {
        // Native source pixels: Nov1/Nov2 in video3, Nov13 in Nov14 video,
        // September/October annual stacks in both creator recordings.
        let records: [(Double, Double, Double, Double)] = [
            (58.17, 4.03, 66, 27), (42.14, 2.91, 66, 18),
            (28.79, 3.81, 75, 21), (261.77, 19.32, 2139, 3),
            (1942.84, 189.73, 2139, 39)
        ]
        for (total, standard, maximum, nativeHeight) in records {
            let raster = StudioStackRaster(total: total, standard: standard, maximum: maximum)
            // One geometric edge pixel is partially covered. Native encoded
            // captures retain exactly nativeHeight solid blue pixel rows.
            XCTAssertEqual((raster.blueBottom - raster.blueTop) * 3 - 1, nativeHeight, accuracy: 0.00001)
        }
    }

    func testFractionalCyanEndpointKeepsTheRecordedSmallStackGap() {
        let november = StudioStackRaster(total: 42.14, standard: 2.91, maximum: 66)
        XCTAssertEqual((november.blueTop - november.cyanBottom) * 3, 1.708636, accuracy: 0.001)
        let october = StudioStackRaster(total: 1942.84, standard: 189.73, maximum: 2139)
        XCTAssertLessThan((october.blueTop - october.cyanBottom) * 3, 1)
        XCTAssertEqual(november.blueBottom * 3 + 987, 1462.5, accuracy: 0.001)
    }

    func testZeroStackDoesNotPaintAnExtraBaselineBar() {
        let zero = StudioStackRaster(total: 0, standard: 0, maximum: 3)
        XCTAssertEqual(zero.top, zero.cyanBottom)
        XCTAssertEqual(zero.blueTop, zero.blueBottom)
    }

    func testNativeTooltipAnimationKeepsTheGestureClockAfterDelayedLayout() throws {
        let host = StudioTooltipHost(content: AnyView(Color.clear))
        let eventTime = ProcessInfo.processInfo.systemUptime - 0.1
        host.present(StudioTooltipTransition(from: .zero, to: CGPoint(x: 100, y: 0),
            started: eventTime, curve: StudioMotion.curve("chart-tooltip")))
        let layer = try XCTUnwrap(host.subviews.first?.layer)
        let animation = try XCTUnwrap(layer.animation(forKey: "studio.tooltip.position"))
        let now = layer.convertTime(CACurrentMediaTime(), from: nil)
        XCTAssertGreaterThan(animation.beginTime, 0)
        XCTAssertEqual(now - animation.beginTime, ProcessInfo.processInfo.systemUptime - eventTime, accuracy: 0.005)
        XCTAssertEqual(animation.duration, 0.2)
    }


    func testManualNativeDeliverySharesTheReadyEpochAndRetargetsContinuously() throws {
        let coordinator = StudioTooltipDeliveryCoordinator()
        var epoch = StudioTooltipDeliveryEpoch(uptime: 100, caTime: CACurrentMediaTime())
        var sampledEpochs = 0
        var duringEpoch: (() -> Void)?
        let host = StudioTooltipHost(content: AnyView(Color.clear), deliveryEpoch: {
            sampledEpochs += 1
            let callback = duringEpoch
            duringEpoch = nil
            callback?()
            return epoch
        })
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 440, height: 956))
        window.addSubview(host)
        host.frame = CGRect(x: 0, y: 0, width: 211.333333, height: 86.333333)
        window.isHidden = false
        defer { window.isHidden = true }
        host.setDeliveryCoordinator(coordinator)
        host.setVisibility(true)
        host.layoutIfNeeded()

        let stationary = StudioTooltipTransition(from: .zero, to: .zero, started: 0,
            curve: StudioMotionCurve(duration: 0, samples: []))
        let curve = StudioMotion.curve("chart-tooltip")
        let request = coordinator.request(target: CGPoint(x: 100, y: 0), curve: curve,
                                           seed: stationary)
        XCTAssertEqual(sampledEpochs, 0, "Input must not resolve the delivery epoch")
        // An intentionally old requested timestamp must not consume the manual
        // animation before the native-ready delivery. The legacy API is tested separately.
        let placeholder = StudioTooltipTransition(from: .zero, to: CGPoint(x: 100, y: 0),
                                                   started: 99.9, curve: curve)
        host.present(placeholder, request: request)
        let active = try XCTUnwrap(coordinator.effectiveTransition(fallback: nil))
        XCTAssertEqual(active.started, 100, accuracy: 0.000001)
        XCTAssertEqual(active.from, .zero)
        let layer = try XCTUnwrap(host.subviews.first?.layer)
        let firstAnimation = try XCTUnwrap(layer.animation(forKey: "studio.tooltip.position") as? CAKeyframeAnimation)
        XCTAssertEqual(layer.convertTime(firstAnimation.beginTime, to: nil), epoch.caTime, accuracy: 0.000001)
        let firstOffset = try XCTUnwrap(firstAnimation.values?.first as? NSValue)
        XCTAssertEqual(firstOffset.caTransform3DValue.m41, -100, accuracy: 0.000001)

        // At100ms the fixed200ms recorded curve reaches87.5%. A release
        // delivered now must retarget that position, not the requested origin.
        epoch = StudioTooltipDeliveryEpoch(uptime: 100.1, caTime: CACurrentMediaTime())
        let release = coordinator.request(target: CGPoint(x: 100, y: 0), curve: curve,
                                          seed: placeholder)
        host.present(placeholder, request: release)
        let released = try XCTUnwrap(coordinator.effectiveTransition(fallback: nil))
        XCTAssertEqual(released.from.x, 87.5, accuracy: 0.000001)
        XCTAssertEqual(released.position(at: released.started).x, 87.5, accuracy: 0.000001)
        XCTAssertEqual(released.started, 100.1, accuracy: 0.000001)
        let secondAnimation = try XCTUnwrap(layer.animation(forKey: "studio.tooltip.position") as? CAKeyframeAnimation)
        let secondOffset = try XCTUnwrap(secondAnimation.values?.first as? NSValue)
        XCTAssertEqual(secondOffset.caTransform3DValue.m41, -12.5, accuracy: 0.000001)
        XCTAssertEqual(layer.convertTime(secondAnimation.beginTime, to: nil), epoch.caTime, accuracy: 0.000001)
        XCTAssertEqual(secondAnimation.duration, 0.2, accuracy: 0.000001)

        // A newer request delivered reentrantly during preparation must be
        // installed before this outer present returns, without a later layout.
        epoch = StudioTooltipDeliveryEpoch(uptime: 100.12, caTime: CACurrentMediaTime())
        let superseded = coordinator.request(target: CGPoint(x: 200, y: 0), curve: curve,
                                             seed: stationary)
        duringEpoch = {
            let newest = coordinator.request(target: CGPoint(x: 300, y: 0), curve: curve,
                                              seed: stationary)
            host.present(StudioTooltipTransition(from: .zero, to: newest.target,
                started: 99, curve: curve), request: newest)
        }
        host.present(StudioTooltipTransition(from: .zero, to: superseded.target,
            started: 99, curve: curve), request: superseded)
        let latest = try XCTUnwrap(coordinator.effectiveTransition(fallback: nil))
        XCTAssertEqual(latest.to, CGPoint(x: 300, y: 0))
        XCTAssertEqual(latest.started, 100.12, accuracy: 0.000001)
        XCTAssertEqual(sampledEpochs, 4,
                       "The rejected epoch and the latest epoch must both resolve in this call")
    }

    func testTooltipCommitEpochUsesUIKitReferenceOnlyBeforeTheDeadline() {
        let context = StudioTooltipCommitContext(modelTime: 100,
            completionDeadline: 100.016, estimatedPresentation: 100.033)
        let onTime = context.epoch(sampled: .init(uptime: 10.010, caTime: 100.010),
                                   minimumUptime: nil)
        XCTAssertEqual(onTime.caTime, 100, accuracy: 0.0000001)
        XCTAssertEqual(onTime.uptime, 10, accuracy: 0.0000001)
        let late = context.epoch(sampled: .init(uptime: 10.020, caTime: 100.020),
                                 minimumUptime: nil)
        XCTAssertEqual(late.caTime, 100.020, accuracy: 0.0000001)
        XCTAssertEqual(late.uptime, 10.020, accuracy: 0.0000001)
        // Presentation is an estimate, never a measured starting timestamp.
        XCTAssertNotEqual(onTime.caTime, context.estimatedPresentation)
        XCTAssertNotEqual(late.caTime, context.estimatedPresentation)
    }

    func testTooltipCommitEpochPreservesCausalityAcrossLateThenOnTimeUpdates() {
        let lateContext = StudioTooltipCommitContext(modelTime: 100,
            completionDeadline: 100.016, estimatedPresentation: 100.033)
        let late = lateContext.epoch(sampled: .init(uptime: 10.020, caTime: 100.020),
                                     minimumUptime: nil)
        let nextContext = StudioTooltipCommitContext(modelTime: 100.016,
            completionDeadline: 100.032, estimatedPresentation: 100.049)
        let next = nextContext.epoch(sampled: .init(uptime: 10.024, caTime: 100.024),
                                     minimumUptime: late.uptime)
        XCTAssertEqual(next.uptime, late.uptime, accuracy: 0.0000001)
        XCTAssertEqual(next.caTime, late.caTime, accuracy: 0.0000001)
        let sameUpdate = nextContext.epoch(sampled: .init(uptime: 10.025, caTime: 100.025),
                                           minimumUptime: next.uptime)
        XCTAssertEqual(sameUpdate.uptime, next.uptime, accuracy: 0.0000001)
        XCTAssertEqual(sameUpdate.caTime - sameUpdate.uptime, 90, accuracy: 0.0000001)
        // Once the next modelTime advances past the causal floor, no delay is
        // added and the normal UIKit reference clock resumes.
        let laterContext = StudioTooltipCommitContext(modelTime: 100.032,
            completionDeadline: 100.048, estimatedPresentation: 100.065)
        let later = laterContext.epoch(sampled: .init(uptime: 10.040, caTime: 100.040),
                                       minimumUptime: sameUpdate.uptime)
        XCTAssertEqual(later.caTime, 100.032, accuracy: 0.0000001)
        XCTAssertEqual(later.uptime, 10.032, accuracy: 0.0000001)
    }

    func testManualTooltipWaitsForTheCommitDriverAndCoalescesToPreparedContent() throws {
        let coordinator = StudioTooltipDeliveryCoordinator()
        let driver = StudioTooltipTestCommitDriver()
        let caBase = CACurrentMediaTime()
        var sampled = StudioTooltipDeliveryEpoch(uptime: 100, caTime: caBase)
        var duringEpoch: (() -> Void)?
        let host = StudioTooltipHost(content: AnyView(Color.clear),
            deliveryEpoch: {
                let callback = duringEpoch
                duringEpoch = nil
                callback?()
                return sampled
            }, commitDriver: driver)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 440, height: 956))
        window.addSubview(host)
        host.frame = CGRect(x: 0, y: 0, width: 211.333333, height: 86.333333)
        window.isHidden = false
        defer { window.isHidden = true }
        host.setDeliveryCoordinator(coordinator)
        host.setVisibility(true)
        host.layoutIfNeeded()
        let stationary = StudioTooltipTransition(from: .zero, to: .zero, started: 0,
            curve: StudioMotionCurve(duration: 0, samples: []))
        let curve = StudioMotion.curve("chart-tooltip")
        for x in [100.0, 200.0] {
            let request = coordinator.request(target: CGPoint(x: x, y: 0),
                curve: curve, seed: stationary)
            host.present(StudioTooltipTransition(from: .zero, to: request.target,
                started: 99.8, curve: curve), request: request)
        }
        XCTAssertTrue(driver.pending)
        XCTAssertEqual(coordinator.effectiveTransition(fallback: nil), stationary,
                       "Prepared content must not consume the curve before the commit")
        let layer = try XCTUnwrap(host.subviews.first?.layer)
        XCTAssertNil(layer.animation(forKey: "studio.tooltip.position"))
        driver.fire(.init(modelTime: caBase, completionDeadline: caBase + 0.016,
                           estimatedPresentation: caBase + 0.033))
        XCTAssertTrue(driver.pending, "Client driver stays active until the trajectory settles")
        let active = try XCTUnwrap(coordinator.effectiveTransition(fallback: nil))
        XCTAssertEqual(active.to, CGPoint(x: 200, y: 0))
        XCTAssertEqual(active.from, .zero)
        XCTAssertEqual(active.started, 100, accuracy: 0.000001)
        XCTAssertNil(layer.animation(forKey: "studio.tooltip.position"),
                     "Manual client frames must not advance on a separate render-server clock")
        XCTAssertEqual(layer.transform.m41, 0, accuracy: 0.000001)

        // A release samples the outgoing trajectory at model time and starts
        // the replacement at submission, after content preparation.
        sampled = .init(uptime: 100.1, caTime: caBase + 0.1)
        let release = coordinator.request(target: CGPoint(x: 200, y: 0), curve: curve,
                                          seed: stationary)
        host.present(StudioTooltipTransition(from: .zero, to: release.target,
            started: 100.1, curve: curve), request: release)
        driver.fire(.init(modelTime: caBase + 0.09, completionDeadline: caBase + 0.11,
                           estimatedPresentation: caBase + 0.13))
        let retargeted = try XCTUnwrap(coordinator.effectiveTransition(fallback: nil))
        XCTAssertEqual(retargeted.started, 100.1, accuracy: 0.000001)
        XCTAssertEqual(retargeted.from.x, active.position(at: 100.09).x, accuracy: 0.000001)
        XCTAssertNil(layer.animation(forKey: "studio.tooltip.position"))
        XCTAssertEqual(layer.transform.m41, active.position(at: 100.09).x, accuracy: 0.000001)

        sampled = .init(uptime: 100.115, caTime: caBase + 0.115)
        driver.fire(.init(modelTime: caBase + 0.106, completionDeadline: caBase + 0.122,
                           estimatedPresentation: caBase + 0.14))
        XCTAssertEqual(layer.transform.m41, retargeted.position(at: 100.106).x, accuracy: 0.000001,
                       "The first moving frame must consume only time since the submission")

        // Real beforeCommit late delivery drains inside requestCommit. A new
        // request delivered during that drain must be prepared and installed
        // by the outer call, without waiting for an unrelated future layout.
        sampled = .init(uptime: 100.12, caTime: caBase + 0.12)
        driver.synchronousContext = .init(modelTime: caBase + 0.12,
            completionDeadline: caBase + 0.14, estimatedPresentation: caBase + 0.16)
        let superseded = coordinator.request(target: CGPoint(x: 400, y: 0),
            curve: curve, seed: stationary)
        duringEpoch = {
            let newest = coordinator.request(target: CGPoint(x: 450, y: 0),
                curve: curve, seed: stationary)
            host.present(StudioTooltipTransition(from: .zero, to: newest.target,
                started: 100.12, curve: curve), request: newest)
        }
        host.present(StudioTooltipTransition(from: .zero, to: superseded.target,
            started: 100.12, curve: curve), request: superseded)
        XCTAssertTrue(driver.pending)
        let latest = try XCTUnwrap(coordinator.effectiveTransition(fallback: nil))
        XCTAssertEqual(latest.to, CGPoint(x: 450, y: 0))
        XCTAssertEqual(latest.started, 100.12, accuracy: 0.000001)
        driver.synchronousContext = nil

        let hidden = coordinator.request(target: CGPoint(x: 300, y: 0), curve: curve,
                                         seed: stationary)
        host.present(StudioTooltipTransition(from: .zero, to: hidden.target,
            started: 100.1, curve: curve), request: hidden)
        host.setVisibility(false)
        XCTAssertFalse(driver.pending)
        driver.fire(.init(modelTime: caBase + 0.1, completionDeadline: caBase + 0.12,
                           estimatedPresentation: caBase + 0.14))
        XCTAssertEqual(coordinator.effectiveTransition(fallback: nil), latest,
                       "A canceled pending commit cannot resurrect a hidden panel")
        host.tearDownDelivery()
        XCTAssertTrue(driver.invalidated)
    }

    func testClientFramesRetargetAtTheSubmittedFrameAndRebaseWithoutMovingThePoint() throws {
        let coordinator = StudioTooltipDeliveryCoordinator()
        let driver = StudioTooltipTestCommitDriver()
        let caBase = CACurrentMediaTime()
        var sample = StudioTooltipDeliveryEpoch(uptime: 100, caTime: caBase)
        let host = StudioTooltipHost(content: AnyView(Color.clear), deliveryEpoch: { sample }, commitDriver: driver)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 440, height: 956))
        window.addSubview(host)
        host.frame = CGRect(x: 0, y: 0, width: 211.333333, height: 86.333333)
        window.isHidden = false
        defer { window.isHidden = true }
        host.setDeliveryCoordinator(coordinator)
        host.setVisibility(true)
        host.layoutIfNeeded()
        let curve = StudioMotion.curve("chart-tooltip")
        let seed = StudioTooltipTransition(from: .zero, to: .zero, started: 0,
            curve: StudioMotionCurve(duration: 0, samples: []))
        func send(_ x: CGFloat) {
            let request = coordinator.request(target: CGPoint(x: x, y: 0), curve: curve, seed: seed)
            host.setPositionBasis(request.target)
            host.present(StudioTooltipTransition(from: .zero, to: request.target, started: 0, curve: curve), request: request)
        }
        func tick(_ elapsed: Double) {
            sample = .init(uptime: 100 + elapsed, caTime: caBase + elapsed)
            driver.fire(.init(modelTime: caBase + elapsed, completionDeadline: caBase + elapsed - 0.01,
                              estimatedPresentation: caBase + elapsed + 0.03))
        }
        send(100)
        tick(0)
        let layer = try XCTUnwrap(host.subviews.first?.layer)
        XCTAssertNil(layer.animation(forKey: "studio.tooltip.position"))
        XCTAssertEqual(100 + layer.transform.m41, 0, accuracy: 0.000001)
        tick(0.083)
        let previous = 100 + layer.transform.m41
        XCTAssertGreaterThan(previous, 70)
        send(200)
        XCTAssertEqual(200 + layer.transform.m41, previous, accuracy: 0.000001,
                       "Changing parent basis must preserve the last staged absolute point")
        tick(0.1)
        XCTAssertEqual(200 + layer.transform.m41, 87.5, accuracy: 0.000001,
                       "Retarget frame must actually stage oldP100 before new curveP0")
        tick(0.116666667)
        let beforeHide = 200 + layer.transform.m41
        XCTAssertGreaterThan(beforeHide, 87.5)
        host.setVisibility(false)
        XCTAssertFalse(driver.pending)
        tick(0.14)
        XCTAssertEqual(200 + layer.transform.m41, beforeHide, accuracy: 0.000001,
                       "Hidden views must not stage new points")
        host.setVisibility(true)
        XCTAssertTrue(driver.pending, "Showing retained content must restart frame delivery")
        tick(0.15)
        let beforeDetach = 200 + layer.transform.m41
        XCTAssertGreaterThan(beforeDetach, beforeHide)
        host.removeFromSuperview()
        XCTAssertFalse(driver.pending)
        window.addSubview(host)
        XCTAssertTrue(driver.pending, "Reattachment must resume the retained in-flight transition")
        tick(0.18)
        XCTAssertGreaterThan(200 + layer.transform.m41, beforeDetach)
        tick(0.3)
        XCTAssertEqual(layer.transform.m41, 0, accuracy: 0.000001)
        XCTAssertFalse(driver.pending, "Continuous updates stop exactly when the client reaches target")
        host.setVisibility(false)
        XCTAssertFalse(driver.pending)
    }

    func testTooltipContentCacheSkipsOnlyEqualRenderingAndKeepsReleaseRetarget() throws {
        let coordinator = StudioTooltipDeliveryCoordinator()
        let driver = StudioTooltipTestCommitDriver()
        let caBase = CACurrentMediaTime()
        var epoch = StudioTooltipDeliveryEpoch(uptime: 100, caTime: caBase)
        var identity = StudioTooltipPresentationContentID(card: StudioTooltipCardContent(
            title: "1 janv.", total: "€100.00", standardTitle: "Récompense standard",
            standard: "€20.00", additionalTitle: "Récompense supplémentaire",
            additional: "€80.00", wideLayout: true, loadingBackground: false),
            visible: true, environment: StudioTooltipContentEnvironment(EnvironmentValues()))
        let host = StudioTooltipHost(content: AnyView(Color.clear), contentIdentity: identity,
                                     deliveryEpoch: { epoch }, commitDriver: driver)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 440, height: 956))
        window.addSubview(host)
        host.frame = CGRect(x: 0, y: 0, width: 211.333333, height: 86.333333)
        window.isHidden = false
        defer { window.isHidden = true }
        host.setDeliveryCoordinator(coordinator)
        host.setVisibility(true)
        host.layoutIfNeeded()
        var constructions = 0
        func update(_ key: StudioTooltipPresentationContentID?) -> Bool {
            host.setContentIfNeeded(key) { constructions += 1; return AnyView(Color.clear) }
        }
        XCTAssertFalse(update(identity))
        XCTAssertEqual(constructions, 0, "Equal rendering must not construct a new hosted root")
        let stationary = StudioTooltipTransition(from: .zero, to: .zero, started: 0,
            curve: StudioMotionCurve(duration: 0, samples: []))
        let curve = StudioMotion.curve("chart-tooltip")
        let target = CGPoint(x: 100, y: 0)
        let press = coordinator.request(target: target, curve: curve, seed: stationary)
        let placeholder = StudioTooltipTransition(from: .zero, to: target, started: 99.9, curve: curve)
        host.setPositionBasis(target)
        host.present(placeholder, request: press)
        driver.fire(.init(modelTime: caBase, completionDeadline: caBase + 0.016,
                          estimatedPresentation: caBase + 0.033))
        epoch = .init(uptime: 100.1, caTime: caBase + 0.1)
        XCTAssertFalse(update(identity))
        let release = coordinator.request(target: target, curve: curve, seed: stationary)
        host.present(placeholder, request: release)
        driver.fire(.init(modelTime: caBase + 0.1, completionDeadline: caBase + 0.116,
                          estimatedPresentation: caBase + 0.133))
        let active = try XCTUnwrap(coordinator.effectiveTransition(fallback: nil))
        XCTAssertEqual(active.started, 100.1, accuracy: 0.000001)
        XCTAssertEqual(active.from.x, 87.5, accuracy: 0.000001)
        XCTAssertEqual(constructions, 0, "Skipping content must preserve source release retargeting")
        identity.card.total = "€101.00"
        XCTAssertTrue(update(identity))
        identity.card.title = "2 janv."
        XCTAssertTrue(update(identity))
        identity.card.standard = "€21.00"
        XCTAssertTrue(update(identity))
        identity.card.additional = "€81.00"
        XCTAssertTrue(update(identity))
        identity.card.total = "$101.00"
        identity.card.standard = "$21.00"
        identity.card.additional = "$81.00"
        XCTAssertTrue(update(identity), "A currency change must refresh unchanged numeric values")
        identity.card.wideLayout = false
        XCTAssertTrue(update(identity))
        identity.card.loadingBackground = true
        XCTAssertTrue(update(identity))
        identity.visible = false
        XCTAssertTrue(update(identity), "The hosted accessibility mask must be refreshed")
        var changedEnvironment = EnvironmentValues()
        changedEnvironment.displayScale += 1
        identity.environment = StudioTooltipContentEnvironment(changedEnvironment)
        XCTAssertTrue(update(identity), "A changed rasterization environment must refresh content")
        XCTAssertFalse(update(identity))
        XCTAssertTrue(update(nil), "Unknown generic content dependencies must never be cached")
        XCTAssertTrue(update(nil))
        XCTAssertEqual(constructions, 11)
    }

    func testMissedInitialDeadlineStartsCausallyNowBeforeFollowingModelFrames() throws {
        let coordinator = StudioTooltipDeliveryCoordinator()
        let driver = StudioTooltipTestCommitDriver()
        let caBase = CACurrentMediaTime()
        var sampled = StudioTooltipDeliveryEpoch(uptime: 100.05, caTime: caBase + 0.05)
        let host = StudioTooltipHost(content: AnyView(Color.clear), deliveryEpoch: { sampled },
                                     commitDriver: driver)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 440, height: 956))
        window.addSubview(host)
        host.frame = CGRect(x: 0, y: 0, width: 211.333333, height: 86.333333)
        window.isHidden = false
        defer { window.isHidden = true }
        host.setDeliveryCoordinator(coordinator)
        host.setVisibility(true)
        host.layoutIfNeeded()
        let curve = StudioMotion.curve("chart-tooltip")
        let seed = StudioTooltipTransition(from: .zero, to: .zero, started: 0,
            curve: StudioMotionCurve(duration: 0, samples: []))
        let target = CGPoint(x: 100, y: 0)
        let press = coordinator.request(target: target, curve: curve, seed: seed)
        host.setPositionBasis(target)
        host.present(StudioTooltipTransition(from: .zero, to: target, started: 0,
            curve: curve), request: press)
        // The update model predates the actual delivery by50ms and its
        // deadline has passed. Starting at that stale model would consume a
        // large fraction of the200ms curve before any point can be submitted.
        driver.fire(.init(modelTime: caBase, completionDeadline: caBase + 0.016,
                          estimatedPresentation: caBase + 0.033))
        let active = try XCTUnwrap(coordinator.effectiveTransition(fallback: nil))
        XCTAssertEqual(active.started, 100.05, accuracy: 0.000001)
        let layer = try XCTUnwrap(host.subviews.first?.layer)
        XCTAssertEqual(100 + layer.transform.m41, 0, accuracy: 0.000001,
                       "The first committed point must be P0 at the causal start")
        XCTAssertNil(layer.animation(forKey: "studio.tooltip.position"))
        sampled = .init(uptime: 100.075, caTime: caBase + 0.075)
        driver.fire(.init(modelTime: caBase + 0.055, completionDeadline: caBase + 0.065,
                          estimatedPresentation: caBase + 0.088))
        XCTAssertEqual(100 + layer.transform.m41, 100 * curve.progress(at: 0.005),
                       accuracy: 0.000001,
                       "Following ticks use modelTime: only5ms have elapsed since actual start")
        XCTAssertLessThan(100 + layer.transform.m41, 10,
                          "A delayed producer must not appear already near70% on its next frame")
        // A repeated/older model timestamp cannot rewind a staged point.
        let point = 100 + layer.transform.m41
        sampled = .init(uptime: 100.08, caTime: caBase + 0.08)
        driver.fire(.init(modelTime: caBase + 0.04, completionDeadline: caBase + 0.06,
                          estimatedPresentation: caBase + 0.09))
        XCTAssertEqual(100 + layer.transform.m41, point, accuracy: 0.000001)
    }

    func testPendingNativeDeliveryCoalescesAndRejectsStaleOwnersAndDismissals() throws {
        let coordinator = StudioTooltipDeliveryCoordinator()
        let oldOwner = NSObject()
        let owner = NSObject()
        let curve = StudioMotion.curve("chart-tooltip")
        coordinator.attachNativeOwner(oldOwner)
        let first = coordinator.request(target: CGPoint(x: 100, y: 30), curve: curve, seed: nil)
        let latest = coordinator.request(target: CGPoint(x: 200, y: 40), curve: curve, seed: nil)
        coordinator.attachNativeOwner(owner)
        let epoch = StudioTooltipDeliveryEpoch(uptime: 10, caTime: CACurrentMediaTime())
        XCTAssertNil(coordinator.resolve(first, owner: owner, epoch: epoch))
        XCTAssertNil(coordinator.resolve(latest, owner: oldOwner, epoch: epoch))
        let firstVisible = try XCTUnwrap(coordinator.resolve(latest, owner: owner, epoch: epoch))
        XCTAssertEqual(firstVisible.transition.from, CGPoint(x: 200, y: 40))
        XCTAssertEqual(firstVisible.transition.to, CGPoint(x: 200, y: 40))
        XCTAssertEqual(firstVisible.transition.curve.duration, 0,
                       "A coalesced first inspection must not animate from an unseen target")

        let canceled = coordinator.request(target: CGPoint(x: 300, y: 50), curve: curve,
                                            seed: firstVisible.transition)
        coordinator.dismiss()
        XCTAssertNil(coordinator.resolve(canceled, owner: owner, epoch: epoch),
                     "A queued native layout must not resurrect a dismissed inspection")
        let returned = coordinator.request(target: CGPoint(x: 400, y: 60), curve: curve,
                                           seed: firstVisible.transition)
        let resolved = try XCTUnwrap(coordinator.resolve(returned, owner: owner, epoch: epoch))
        XCTAssertEqual(resolved.transition.from, CGPoint(x: 200, y: 40),
                       "The canceled, never-presented target300 must not become the origin")
        XCTAssertEqual(resolved.transition.curve.duration, 0.2)
    }

    func testManualNativeEpochHandsBackTheEffectivePositionToLegacyReflow() throws {
        let coordinator = StudioTooltipDeliveryCoordinator()
        let owner = NSObject()
        coordinator.attachNativeOwner(owner)
        let stationary = StudioTooltipTransition(from: .zero, to: .zero, started: 0,
            curve: StudioMotionCurve(duration: 0, samples: []))
        let request = coordinator.request(target: CGPoint(x: 100, y: 0),
            curve: StudioMotion.curve("chart-tooltip"), seed: stationary)
        _ = try XCTUnwrap(coordinator.resolve(request, owner: owner,
            epoch: StudioTooltipDeliveryEpoch(uptime: 10, caTime: CACurrentMediaTime())))
        let effective = try XCTUnwrap(coordinator.effectiveTransition(fallback: stationary))
        let reflow = effective.retarget(to: CGPoint(x: 200, y: 0), at: 10.1,
                                        curve: StudioMotion.curve("chart-tooltip-reflow"))
        XCTAssertEqual(reflow.from.x, 87.5, accuracy: 0.000001)
        coordinator.adoptLegacy(reflow)
        XCTAssertEqual(coordinator.effectiveTransition(fallback: reflow), reflow)
        XCTAssertEqual(reflow.started, 10.1, accuracy: 0.000001)
        XCTAssertEqual(reflow.curve.duration, 0.3, accuracy: 0.000001)
        XCTAssertNil(coordinator.resolve(request, owner: owner,
            epoch: StudioTooltipDeliveryEpoch(uptime: 10.1, caTime: CACurrentMediaTime())),
                     "Legacy ownership must reject a stale manual presentation")
    }


}

@MainActor private final class StudioTooltipTestCommitDriver: StudioTooltipCommitDriving {
    var onCommit: ((StudioTooltipCommitContext) -> Bool)?
    var synchronousContext: StudioTooltipCommitContext?
    private(set) var pending = false
    private(set) var invalidated = false
    private var firing = false
    func setAttached(_ attached: Bool) { if !attached { cancelPending() } }
    func requestCommit() {
        pending = true
        if let synchronousContext, !firing { fire(synchronousContext) }
    }
    func cancelPending() { pending = false }
    func invalidate() { cancelPending(); onCommit = nil; invalidated = true }
    func fire(_ context: StudioTooltipCommitContext) {
        guard pending else { return }
        firing = true
        pending = !(onCommit?(context) ?? true)
        firing = false
    }
}
