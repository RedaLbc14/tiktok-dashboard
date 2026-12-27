import Foundation
import Combine

/// Capture the request at navigation, then anchor to its first presented P50.
/// View mounting and task wakeups never become a new phase origin.
@MainActor final class StudioPerformanceOpening: ObservableObject {
    let navigation = StudioPerformanceNavigationCoordinator()
    nonisolated static let whiteDuration: TimeInterval = 47.0 / 60
    nonisolated static let grayDuration: TimeInterval = 43.0 / 60
    nonisolated static let valuesDuration: TimeInterval = 1.5
    nonisolated static let sourceGrayAfterP50: TimeInterval = 0.71625207296848
    nonisolated static let sourceP50FromEpoch = whiteDuration - sourceGrayAfterP50

    enum Stage: Int, Equatable { case white, gray, values }
    struct Token: Equatable, Identifiable {
        let id: UInt64
        let startedAt: TimeInterval
    }
    struct Snapshot: Equatable {
        let stage: Stage
        let elapsed: TimeInterval
        let grayPhaseOrigin: TimeInterval
        let grayElapsed: TimeInterval
        let nextDeadline: TimeInterval?
    }

    @Published private(set) var stage: Stage = .values
    @Published private(set) var token: Token?
    private(set) var presentedNavigationAnchor: TimeInterval?
    private let now: () -> TimeInterval
    private var generation: UInt64 = 0
    private var cancelled = true

    /// Retained after cancellation so an outgoing gray view never resets phase.
    var effectiveStartedAt: TimeInterval? {
        guard let token else { return nil }
        return presentedNavigationAnchor.map { $0 - Self.sourceP50FromEpoch } ?? token.startedAt
    }
    var grayPhaseOrigin: TimeInterval? { effectiveStartedAt.map { $0 + Self.whiteDuration } }
    var grayElapsed: TimeInterval { grayPhaseOrigin.map { max(0, now() - $0) } ?? 0 }

    init(now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.now = now
    }

    /// Call synchronously from openDestination, before its animation/render work.
    @discardableResult
    func start(at origin: TimeInterval? = nil) -> Token {
        generation += 1
        let request = Token(id: generation, startedAt: origin ?? now())
        cancelled = false
        presentedNavigationAnchor = nil
        token = request
        _ = refresh(request)
        return request
    }

    /// Keep the outgoing frame and its gray origin stable during an animated pop.
    /// Both a stale callback and a task that ignores cancellation are rejected.
    func cancel() {
        generation += 1
        cancelled = true
    }

    /// The first visual P50 wins. Neither a repeated layout callback nor an old
    /// destination may move the origin or rebase a newer opening's deadlines.
    @discardableResult
    func anchorPresentedNavigation(_ request: Token, atP50 instant: TimeInterval) -> Bool {
        guard effectiveOrigin(for: request) != nil, presentedNavigationAnchor == nil,
              instant.isFinite, instant >= request.startedAt else { return false }
        presentedNavigationAnchor = instant
        _ = refresh(request)
        return true
    }

    func effectiveOrigin(for request: Token) -> TimeInterval? {
        guard !cancelled, request == token, request.id == generation else { return nil }
        return effectiveStartedAt
    }

    func snapshot(for request: Token) -> Snapshot? {
        guard let origin = effectiveOrigin(for: request) else { return nil }
        let instant = now()
        let grayOrigin = origin + Self.whiteDuration
        let valuesOrigin = origin + Self.valuesDuration
        let next: Stage = instant < grayOrigin ? .white : (instant < valuesOrigin ? .gray : .values)
        return Snapshot(stage: next, elapsed: max(0, instant - origin),
                        grayPhaseOrigin: grayOrigin, grayElapsed: max(0, instant - grayOrigin),
                        nextDeadline: next == .white ? grayOrigin : (next == .gray ? valuesOrigin : nil))
    }

    @discardableResult
    func refresh(_ request: Token) -> Snapshot? {
        guard let value = snapshot(for: request) else { return nil }
        if stage != value.stage { stage = value.stage }
        return value
    }

    /// May be started by a destination .task even after mounting was delayed.
    /// Inject sleepUntil for deterministic tests; the production clock is uptime.
    func run(_ request: Token, sleepUntil: ((TimeInterval) async throws -> Void)? = nil) async {
        while !Task.isCancelled {
            guard let value = refresh(request), let deadline = value.nextDeadline else { return }
            do {
                if let sleepUntil { try await sleepUntil(deadline) }
                else {
                    let remaining = max(0, deadline - now())
                    try await Task.sleep(nanoseconds: UInt64((remaining * 1_000_000_000).rounded(.up)))
                }
            } catch { return }
        }
    }
}
