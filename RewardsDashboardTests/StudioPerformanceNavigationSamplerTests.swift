import XCTest
@testable import RewardsDashboard

final class StudioPerformanceNavigationSamplerTests: XCTestCase {
    func testTheVisibleMidpointInterpolatesBetweenNativePresentationFrames() throws {
        var sampler = StudioPerformanceNavigationSampler()
        XCTAssertNil(sampler.observe(x: 440, width: 440, timestamp: 100))
        XCTAssertNil(sampler.observe(x: 300, width: 440, timestamp: 100.01))
        let p50 = try XCTUnwrap(sampler.observe(x: 140, width: 440, timestamp: 100.02))
        XCTAssertEqual(p50, 100.015, accuracy: 0.00000001)
        XCTAssertNil(sampler.observe(x: 0, width: 440, timestamp: 100.03), "Later ticks must not move the anchor")
    }

    func testSlowMountingDoesNotBackdateTheFirstVisibleMidpointToTheRequest() {
        var sampler = StudioPerformanceNavigationSampler()
        XCTAssertNil(sampler.observe(x: 440, width: 440, timestamp: 102))
        XCTAssertEqual(sampler.observe(x: 220, width: 440, timestamp: 102.1), 102.1)
    }

    func testAFirstPresentedFrameAlreadyPastHalfwayUsesThatFrame() {
        var sampler = StudioPerformanceNavigationSampler()
        XCTAssertEqual(sampler.observe(x: 0, width: 440, timestamp: 5), 5)
    }

    func testInvalidAndStalePresentationSamplesCannotPrematurelyResolveTheAnchor() {
        var sampler = StudioPerformanceNavigationSampler()
        XCTAssertNil(sampler.observe(x: .nan, width: 440, timestamp: 1))
        XCTAssertNil(sampler.observe(x: 0, width: 0, timestamp: 1))
        XCTAssertNil(sampler.observe(x: 440, width: 440, timestamp: 2))
        XCTAssertNil(sampler.observe(x: 0, width: 440, timestamp: 1.9))
        XCTAssertEqual(sampler.observe(x: 220, width: 440, timestamp: 2.1), 2.1)
    }
}
