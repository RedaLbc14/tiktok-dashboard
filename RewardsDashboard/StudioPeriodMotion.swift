import SwiftUI
import UIKit
import QuartzCore

/// Simulator-only opt-in replay input. It exercises the real inspection and
/// period handlers without changing normal gestures or saved financial data.
struct StudioChartReplayEvent: Decodable {
    let time: Double
    let action: String
    var x: Double?
    var y: Double?
    var index: Int?
    var immediate: Bool?
    var period: DashboardPeriod?
    var month: Int?
    var year: Int?
}

struct StudioChartSnapshot: Equatable {
    let entries: [RewardEntry]
    let maximum: Double
    let period: DashboardPeriod
    let year: Int
    let month: Int
    let plotLeft: CGFloat
}

/// Keep the inspected record until the next inspection event. A new period's
/// entries must not relabel the old index as an unrelated day or month.
struct StudioChartInspection: Equatable {
    let index: Int
    let entry: RewardEntry
    let period: DashboardPeriod
}

enum StudioChartLayout {
    /// The axis is presentation geometry. Saved monetary records and their
    /// profile remain untouched when choosing the video-derived headroom.
    static func maximum(_ entries: [RewardEntry]) -> Double {
        let top = entries.map(\.total).max() ?? 0
        return top > 0 ? ceil(top * 1.1 / 3) * 3 : 3
    }

    static func usesOriginalGrid(profile: String, period: DashboardPeriod, count: Int, maximum: Double) -> Bool {
        guard profile == "original" else { return false }
        if period == .year { return abs(maximum - 141) < 0.0001 }
        return period == .month && count == 31 && (abs(maximum - 3) < 0.0001 || abs(maximum - 6) < 0.0001)
    }

    static func plotLeft(profile: String, period: DashboardPeriod, count: Int, maximum: Double) -> CGFloat {
        if usesOriginalGrid(profile: profile, period: period, count: count, maximum: maximum) {
            return period == .year ? 22.666667 : 13
        }
        if maximum >= 1_000 { return 28 }
        if maximum >= 100 { return 25.333333 }
        if maximum >= 10 { return 20 }
        return 13
    }
}

/// Creator-video stack endpoints: the cyan endpoint stays fractional while
/// the painted blue height is truncated to a logical pixel. Their difference
/// produces the small white stack gaps visible in the native recordings.
struct StudioStackRaster {
    let top: CGFloat
    let cyanBottom: CGFloat
    let blueTop: CGFloat
    let blueBottom: CGFloat

    init(total: Double, standard: Double, maximum: Double) {
        let base: CGFloat = 158.166667
        let totalHeight = CGFloat(max(0, total) / max(maximum, 1)) * 149
        let standardHeight = CGFloat(max(0, standard) / max(maximum, 1)) * 149
        top = base - totalHeight
        cyanBottom = base - standardHeight
        blueTop = base - floor(standardHeight)
        // Cyan no longer sits beneath this edge. Extend the blue rectangle by
        // one native pixel so its antialiased final row matches the recording.
        blueBottom = base + (floor(standardHeight) > 0 ? 1.0 / 3.0 : 0)
    }
}

/// The recording has a 250 ms placeholder only on a first visit to a period.
/// Cached visits update the numbers immediately; both then tween chart rects.
@MainActor final class StudioPeriodMotion: ObservableObject {
    @Published private(set) var loading = false
    @Published private(set) var previous: StudioChartSnapshot?
    private(set) var generation = 0
    private var visited: Set<String> = []
    private var task: Task<Void, Never>?
    private var lastKey: String?
    private var displayed: StudioChartSnapshot?
    private var pendingKey: String?
    private var presentationGeneration: Int?

    func remember(_ store: RewardsStore) {
        let value = key(store)
        visited.insert(value)
        lastKey = value
        displayed = snapshot(store)
    }

    func sync(_ store: RewardsStore) {
        let value = key(store), next = snapshot(store)
        guard let lastKey else { remember(store); return }
        guard value != lastKey else {
            if !loading { displayed = next }
            return
        }
        let old = loading ? previous : displayed
        advanceGeneration()
        self.lastKey = value
        displayed = next
        guard !visited.contains(value), let old else { loading = false; previous = nil; return }
        beginLoading(previous: old, key: value)
    }

    func select(_ store: RewardsStore, change: () -> Void) {
        StudioMotionProbe.mark("fetch.select.begin")
        // An interrupted request must not be cached as a completed visit.
        if !loading { visited.insert(key(store)) }
        let old = loading ? previous ?? snapshot(store) : snapshot(store)
        advanceGeneration()
        change()
        let target = key(store)
        lastKey = target
        displayed = snapshot(store)
        guard !visited.contains(target) else { loading = false; previous = nil; return }
        beginLoading(previous: old, key: target)
    }

    private func advanceGeneration() {
        task?.cancel()
        task = nil
        generation &+= 1
        presentationGeneration = nil
        pendingKey = nil
    }

    private func beginLoading(previous old: StudioChartSnapshot, key target: String) {
        previous = old
        pendingKey = target
        loading = true
        StudioMotionProbe.mark("fetch.loading.true")
        let request = generation
        // Model-only clients have no displayed surface. A mounted native amount
        // view takes ownership below, starting its250ms hold at CA composition.
        task = Task { @MainActor in
            do {
                StudioMotionProbe.mark("fetch.task.begin")
                try await StudioMotion.pause(0.25)
                StudioMotionProbe.mark("fetch.timer.resumed")
                complete(generation: request)
            } catch { }
        }
    }

    func attachPresentation(generation request: Int) {
        guard request == generation, loading else { return }
        presentationGeneration = request
        task?.cancel()
        task = nil
    }

    func presentationDidStart(generation request: Int) {
        guard presentationGeneration == request, request == generation, loading else { return }
        StudioMotionProbe.mark("fetch.presentation.started")
    }

    func presentationDidFinish(generation request: Int) {
        guard presentationGeneration == request else { return }
        StudioMotionProbe.mark("fetch.presentation.finished")
        complete(generation: request)
    }

    func presentationDidInterrupt(generation request: Int) {
        guard request == generation, presentationGeneration == request, loading else { return }
        // The values were prepared before presentation. If the mounted surface
        // disappears or CA cancels its hold, release it rather than strand the
        // chart in an unfinished loading state.
        StudioMotionProbe.mark("fetch.presentation.interrupted")
        complete(generation: request)
    }

    private func complete(generation request: Int) {
        guard request == generation, loading, let target = pendingKey else { return }
        visited.insert(target)
        pendingKey = nil
        presentationGeneration = nil
        loading = false
        previous = nil
        StudioMotionProbe.mark("fetch.loading.false")
        StudioMotionProbe.flushAfterReplay()
    }

    func cancel() {
        advanceGeneration()
        loading = false
        previous = nil
    }

    private func snapshot(_ store: RewardsStore) -> StudioChartSnapshot {
        StudioChartSnapshot(entries: store.visibleEntries, maximum: StudioChartLayout.maximum(store.visibleEntries),
                            period: store.period, year: store.selectedYear, month: store.selectedMonth, plotLeft: Self.plotLeft(store))
    }

    private func key(_ store: RewardsStore) -> String {
        let period: String
        switch store.period {
        case .month: period = "month-\(store.selectedYear)-\(store.selectedMonth)"
        case .year: period = "year-\(store.selectedYear)"
        case .custom: period = "custom-\(store.customStart)-\(store.customEnd)"
        }
        return "\(store.referenceProfile)-\(period)"
    }
    static func plotLeft(_ store: RewardsStore) -> CGFloat {
        let entries = store.visibleEntries
        let maximum = StudioChartLayout.maximum(entries)
        if store.isNovemberDemo && maximum >= 1_000 { return 35 }
        // Calendar overrides select dates, never a different renderer. Keep
        // the measured original-screenshot grid tied to its layout profile.
        return StudioChartLayout.plotLeft(profile: store.referenceProfile, period: store.period,
            count: entries.count, maximum: maximum)
    }
}

/// Explicit animatable input keeps Canvas drawing at the display clock.
struct StudioAnimatedCanvas: View, Animatable {
    var progress: Double
    var draw: (inout GraphicsContext, CGSize, Double) -> Void
    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }
    var body: some View {
        Canvas { context, size in draw(&context, size, progress) }
    }
}

/// Data redraws use the event's wall clock. A delayed run-loop callback cannot
/// restart the 300 ms tween late and stretch the visible transition.
struct StudioTimedCanvas: View {
    var started: Date?
    var curve: StudioMotionCurve
    var draw: (inout GraphicsContext, CGSize, Double) -> Void
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 120.0, paused: started == nil)) { context in
            let progress = started.map { curve.progress(at: max(0, context.date.timeIntervalSince($0))) } ?? 1
            Canvas { graphics, size in draw(&graphics, size, progress) }
        }
    }
}

/// A new category changes the text and highlight immediately. Only the card's
/// position glides; a second gesture starts at its currently visible position.
/// Coordinates are local to the372pt plot. The containing white card spans
/// x12...416 on the428pt screen, while the plot starts at x28. The recording
/// permits the tooltip into that padding and flips it when the right side
/// would cross the containing card, not when the selected category is central.
enum StudioTooltipPlacement {
    static let size = CGSize(width: 211.333333, height: 86.333333)
    static let left: CGFloat = -16
    static let right: CGFloat = 388
    static let gap: CGFloat = 14

    static func origin(at pointer: CGPoint, gap: CGFloat = gap, chartWidth: CGFloat = 372) -> CGPoint {
        // The tooltip keeps its native point size on wider iPhones. Only the
        // containing card boundary moves with the chart’s horizontal extent.
        let right = chartWidth + 16
        var x = pointer.x + gap
        if x + size.width > right { x = pointer.x - size.width - gap }
        x = min(max(x, left), right - size.width)
        return CGPoint(x: x, y: pointer.y - size.height / 2)
    }

    static func automaticOrigin(barCenter: CGFloat, standard: Double, maximum: Double, chartWidth: CGFloat = 372) -> CGPoint {
        let point = origin(at: CGPoint(x: barCenter, y: 93), gap: 16, chartWidth: chartWidth)
        // The recording anchors the automatic panel above the standard-series
        // endpoint, not above the whole stack. Layout uses the unsnapped data
        // coordinate; the painted rectangles have their own raster rounding.
        let standardTop = 159.166667 - CGFloat(max(0, standard) / max(maximum, 1)) * 149
        let y = floor((standardTop - size.height - 16) * 3) / 3
        if chartWidth >= 384 {
            // Sep30, Oct31 and Nov17 on the native17 recordings retain
            // subpoint horizontal anchors and sit one native pixel higher.
            return CGPoint(x: floor(point.x * 3) / 3, y: max(6, y - 1.0 / 3))
        }
        return CGPoint(x: point.x.rounded(), y: max(6, y))
    }
}

struct StudioTooltipTransition: Equatable {
    let from: CGPoint
    let to: CGPoint
    let started: TimeInterval
    let curve: StudioMotionCurve

    func position(at time: TimeInterval) -> CGPoint {
        guard curve.duration > 0 else { return to }
        let p = curve.progress(at: max(0, time - started))
        return CGPoint(x: from.x + (to.x - from.x) * p,
                       y: from.y + (to.y - from.y) * p)
    }

    func retarget(to point: CGPoint, at time: TimeInterval, curve: StudioMotionCurve) -> Self {
        Self(from: position(at: time), to: point, started: time, curve: curve)
    }
}

/// A native-ready epoch is paired once for the model and Core Animation.
/// This is not a measured physical presentation timestamp.
struct StudioTooltipDeliveryEpoch {
    let uptime: TimeInterval
    let caTime: CFTimeInterval

    static func current() -> Self {
        Self(uptime: ProcessInfo.processInfo.systemUptime, caTime: CACurrentMediaTime())
    }

    /// Causal ordering, not an empirical delay: a newly installed transition
    /// cannot begin before the previous transition it is replacing.
    func notBefore(_ minimumUptime: TimeInterval?) -> Self {
        let delta = max(0, (minimumUptime ?? uptime) - uptime)
        return Self(uptime: uptime + delta, caTime: caTime + delta)
    }
}

/// Value-only seam for the public UIUpdateInfo contract and deterministic
/// tests. modelTime is UIKit's animation reference time when the update is on
/// time. A missed deadline must not backdate a full curve into a stale update.
struct StudioTooltipCommitContext {
    let modelTime: CFTimeInterval
    let completionDeadline: CFTimeInterval
    let estimatedPresentation: CFTimeInterval

    func frameEpoch(sampled: StudioTooltipDeliveryEpoch,
                    minimumUptime: TimeInterval?) -> StudioTooltipDeliveryEpoch {
        let reference = modelTime.isFinite ? modelTime : sampled.caTime
        return StudioTooltipDeliveryEpoch(
            uptime: sampled.uptime + (reference - sampled.caTime), caTime: reference)
            .notBefore(minimumUptime)
    }

    func epoch(sampled: StudioTooltipDeliveryEpoch,
               minimumUptime: TimeInterval?) -> StudioTooltipDeliveryEpoch {
        let reference = modelTime.isFinite && completionDeadline.isFinite &&
            sampled.caTime <= completionDeadline ? modelTime : sampled.caTime
        return StudioTooltipDeliveryEpoch(
            uptime: sampled.uptime + (reference - sampled.caTime), caTime: reference)
            .notBefore(minimumUptime)
    }
}

/// The host prepares content before asking this driver to commit. Returning
/// true acknowledges that no prepared request remains; false keeps one update
/// requested. The protocol itself is available to the iOS17 fallback and tests.
@MainActor protocol StudioTooltipCommitDriving: AnyObject {
    var onCommit: ((StudioTooltipCommitContext) -> Bool)? { get set }
    func setAttached(_ attached: Bool)
    func requestCommit()
    func cancelPending()
    func invalidate()
    func noteResolvedDelivery(revision: UInt64, modelTime: CFTimeInterval)
}

extension StudioTooltipCommitDriving {
    // Injected test drivers and the iOS17 synchronous fallback need no probe.
    func noteResolvedDelivery(revision: UInt64, modelTime: CFTimeInterval) { }
}

/// Register before the first input, with view affinity. The driver observes
/// normal UIKit updates passively and asks for updates only while work waits.
/// No preferred rate, immediate presentation, or low latency mode is requested.
@available(iOS 18.0, *)
@MainActor final class StudioTooltipCommitDriver: StudioTooltipCommitDriving {
    var onCommit: ((StudioTooltipCommitContext) -> Bool)?
    private weak var view: UIView?
    private var link: UIUpdateLink?
    private var pending = false
    private var draining = false
    private var updateModelTime: CFTimeInterval?
    private var beforeCommitHasRun = false
    private var afterCommitHasRun = false
    private var probedCommitRevisions: [UInt64] = []

    init(view: UIView) {
        self.view = view
        makeLink(view)
    }

    private func makeLink(_ view: UIView) {
        let link = UIUpdateLink(view: view)
        link.addAction(to: .afterUpdateScheduled) { [weak self] _, info in
            self?.beginUpdate(info.modelTime)
        }
        link.addAction(to: .beforeCATransactionCommit) { [weak self] _, info in
            guard let self else { return }
            if updateModelTime != info.modelTime { beginUpdate(info.modelTime) }
            beforeCommitHasRun = true
            drain(info)
        }
        link.addAction(to: .afterCATransactionCommit) { [weak self] _, info in
            guard let self else { return }
            if updateModelTime != info.modelTime { beginUpdate(info.modelTime) }
            afterCommitHasRun = true
            (self.view as? StudioTooltipHost)?.clientFrameDidCommit(modelTime: info.modelTime)
            // Only an update that actually installed a resolved delivery logs
            // this post-flush sample. Late beforeCommit callbacks append to
            // this same update via noteResolvedDelivery below.
            if StudioMotionProbe.isEnabled, !probedCommitRevisions.isEmpty {
                let afterCA = CACurrentMediaTime()
                let afterUptime = ProcessInfo.processInfo.systemUptime
                StudioMotionProbe.mark("tooltip.delivery.afterCommit model=\(info.modelTime) revisions=\(probedCommitRevisions) afterCA=\(afterCA) afterUptime=\(afterUptime)")
                probedCommitRevisions.removeAll(keepingCapacity: true)
            }
        }
        self.link = link
        link.isEnabled = view.window != nil
    }

    private func beginUpdate(_ modelTime: CFTimeInterval) {
        updateModelTime = modelTime
        probedCommitRevisions.removeAll(keepingCapacity: true)
        beforeCommitHasRun = false
        afterCommitHasRun = false
    }

    func setAttached(_ attached: Bool) {
        if attached {
            if link == nil, let view { makeLink(view) }
            link?.isEnabled = true
            link?.requiresContinuousUpdates = pending
        } else {
            cancelPending()
            link?.isEnabled = false
            // Release the affinity link when detached, even if UIKit retains
            // the affinity view internally. Reattachment registers it again.
            link = nil
            updateModelTime = nil
            beforeCommitHasRun = false
            afterCommitHasRun = false
        }
    }

    func requestCommit() {
        pending = true
        link?.requiresContinuousUpdates = true
        guard let link, link.isEnabled, let info = link.currentUpdateInfo() else { return }
        if updateModelTime != info.modelTime {
            beginUpdate(info.modelTime)
        }
        // A different beforeCommit callback may deliver a newer SwiftUI
        // request after ours. It still belongs to THIS unflushed transaction.
        // Requests outside this interval wait for the next normal UI update.
        if beforeCommitHasRun && !afterCommitHasRun { drain(info) }
    }

    private func drain(_ info: UIUpdateInfo) {
        guard pending, !draining, beforeCommitHasRun, !afterCommitHasRun else { return }
        draining = true
        let context = StudioTooltipCommitContext(modelTime: info.modelTime,
            completionDeadline: info.completionDeadlineTime,
            estimatedPresentation: info.estimatedPresentationTime)
        // The host drains its latest revision, including any replacement
        // delivered reentrantly. It reports whether work still remains.
        pending = !(onCommit?(context) ?? true)
        draining = false
        link?.requiresContinuousUpdates = pending
    }

    func noteResolvedDelivery(revision: UInt64, modelTime: CFTimeInterval) {
        guard StudioMotionProbe.isEnabled, updateModelTime == modelTime,
              beforeCommitHasRun, !afterCommitHasRun else { return }
        probedCommitRevisions.append(revision)
    }

    func cancelPending() {
        pending = false
        link?.requiresContinuousUpdates = false
    }

    func invalidate() {
        setAttached(false)
        onCommit = nil
        view = nil
    }
}

/// Input requests change content/target. Only the owning native host resolves
/// their animated trajectory at the native commit, after content is prepared.
/// It is deliberately not ObservableObject: resolution must not reroot SwiftUI.
@MainActor final class StudioTooltipDeliveryCoordinator {
    struct Request: Equatable {
        let revision: UInt64
        let target: CGPoint
        let curve: StudioMotionCurve
        let immediate: Bool
    }

    struct Resolution: Equatable {
        let revision: UInt64
        let transition: StudioTooltipTransition
        let caEpoch: CFTimeInterval
    }

    private weak var nativeOwner: AnyObject?
    private var revision: UInt64 = 0
    private var pending: Request?
    private var resolved: Resolution?
    private var active: StudioTooltipTransition?
    private var ownsManualPresentation = false

    func attachNativeOwner(_ owner: AnyObject) { nativeOwner = owner }

    func detachNativeOwner(_ owner: AnyObject) {
        if nativeOwner === owner { nativeOwner = nil }
    }

    func effectiveTransition(fallback: StudioTooltipTransition?) -> StudioTooltipTransition? {
        ownsManualPresentation ? active : fallback
    }

    var minimumDeliveryUptime: TimeInterval? { active?.started }

    func request(target: CGPoint, curve: StudioMotionCurve,
                 seed: StudioTooltipTransition?, immediate: Bool = false) -> Request {
        // Seed only on the ownership handoff. A second pending input must not
        // turn the previous, never-presented requested target into its origin.
        if !ownsManualPresentation { active = seed }
        ownsManualPresentation = true
        revision &+= 1
        let next = Request(revision: revision, target: target,
                           curve: curve, immediate: immediate)
        pending = next
        resolved = nil
        return next
    }

    func isCurrent(_ request: Request, owner: AnyObject) -> Bool {
        nativeOwner === owner && ownsManualPresentation && revision == request.revision
    }

    func resolve(_ request: Request, owner: AnyObject,
                 epoch: StudioTooltipDeliveryEpoch,
                 replacingAt replacementUptime: TimeInterval? = nil) -> Resolution? {
        guard isCurrent(request, owner: owner) else { return nil }
        if let resolved, resolved.revision == request.revision { return resolved }
        guard pending?.revision == request.revision else { return nil }
        let epoch = epoch.notBefore(active?.started)

        let next: StudioTooltipTransition
        if request.immediate || active == nil {
            next = StudioTooltipTransition(from: request.target, to: request.target,
                started: epoch.uptime, curve: StudioMotionCurve(duration: 0, samples: []))
        } else {
            // Keep the outgoing trajectory on the frame clock, even when the
            // incoming trajectory starts later in the same native update.
            let from = active!.position(at: replacementUptime ?? epoch.uptime)
            next = StudioTooltipTransition(from: from, to: request.target,
                started: epoch.uptime, curve: request.curve)
        }
        active = next
        pending = nil
        let result = Resolution(revision: request.revision, transition: next,
                                caEpoch: epoch.caTime)
        resolved = result
        if StudioMotionProbe.isEnabled {
            StudioMotionProbe.mark("tooltip.delivery.resolve revision=\(request.revision) uptime=\(next.started) ca=\(epoch.caTime) from=[\(next.from.x),\(next.from.y)] to=[\(next.to.x),\(next.to.y)] duration=\(next.curve.duration)")
        }
        return result
    }

    func adoptLegacy(_ transition: StudioTooltipTransition?) {
        revision &+= 1
        pending = nil
        resolved = nil
        active = transition
        ownsManualPresentation = false
    }

    func dismiss() {
        revision &+= 1
        pending = nil
        resolved = nil
        // Retain the last effective trajectory through hiding, as build19 does.
    }

    func invalidate() {
        dismiss()
        active = nil
        ownsManualPresentation = false
    }
}


/// The exact strings and style branches consumed by inspectionCard. This is
/// both the content model and its cache identity, so formatting cannot drift
/// between the cache key and the actual Text/UILabel content.
struct StudioTooltipCardContent: Equatable {
    var title: String
    var total: String
    var standardTitle: String
    var standard: String
    var additionalTitle: String
    var additional: String
    var wideLayout: Bool
    var loadingBackground: Bool
}

/// Only environment values that can affect this fixed card's native content,
/// inherited Text layout, accessibility or rasterization are compared. The
/// card forces light appearance; the inherited colorScheme is normalized out.
struct StudioTooltipContentEnvironment: Equatable {
    var layout: StudioPerformanceOpeningEnvironment
    var contrast: ColorSchemeContrast
    var legibilityWeight: LegibilityWeight?
    var isEnabled: Bool
    var lineLimit: Int?
    var minimumScaleFactor: CGFloat
    var allowsTightening: Bool
    var lineSpacing: CGFloat
    var multilineTextAlignment: TextAlignment

    init(_ environment: EnvironmentValues) {
        layout = StudioPerformanceOpeningEnvironment(environment)
        contrast = environment.colorSchemeContrast
        legibilityWeight = environment.legibilityWeight
        isEnabled = environment.isEnabled
        lineLimit = environment.lineLimit
        minimumScaleFactor = environment.minimumScaleFactor
        allowsTightening = environment.allowsTightening
        lineSpacing = environment.lineSpacing
        multilineTextAlignment = environment.multilineTextAlignment
    }
}

struct StudioTooltipPresentationContentID: Equatable {
    var card: StudioTooltipCardContent
    var visible: Bool
    var environment: StudioTooltipContentEnvironment
}

struct StudioTooltipLayer<Content: View>: View {
    let transition: StudioTooltipTransition
    var appliesOffset = true
    var isVisible = true
    var contentID: StudioTooltipCardContent?
    var deliveryCoordinator: StudioTooltipDeliveryCoordinator?
    var deliveryRequest: StudioTooltipDeliveryCoordinator.Request?
    @ViewBuilder var content: () -> Content

    var body: some View {
        StudioTooltipPresentation(transition: transition, isVisible: isVisible,
            contentID: contentID, deliveryCoordinator: deliveryCoordinator, deliveryRequest: deliveryRequest, content: content)
            .offset(x: appliesOffset ? transition.to.x : 0, y: appliesOffset ? transition.to.y : 0)
    }
}

private struct StudioTooltipPresentation<Content: View>: UIViewRepresentable {
    let transition: StudioTooltipTransition
    let isVisible: Bool
    let contentID: StudioTooltipCardContent?
    let deliveryCoordinator: StudioTooltipDeliveryCoordinator?
    let deliveryRequest: StudioTooltipDeliveryCoordinator.Request?
    @ViewBuilder var content: () -> Content

    func makeUIView(context: Context) -> StudioTooltipHost {
        let view = StudioTooltipHost(content: hostedContent(context),
                                     contentIdentity: presentationContentID(context))
        view.setDeliveryCoordinator(deliveryCoordinator)
        view.setPositionBasis(transition.to)
        view.setVisibility(isVisible)
        return view
    }

    func updateUIView(_ view: StudioTooltipHost, context: Context) {
        view.setDeliveryCoordinator(deliveryCoordinator)
        view.setContentIfNeeded(presentationContentID(context)) { hostedContent(context) }
        view.setPositionBasis(transition.to)
        view.setVisibility(isVisible)
        if isVisible { view.present(transition, request: deliveryRequest) }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: StudioTooltipHost, context: Context) -> CGSize? {
        CGSize(width: 211.333333, height: 86.333333)
    }

    static func dismantleUIView(_ view: StudioTooltipHost, coordinator: ()) {
        view.tearDownDelivery()
    }

    private func presentationContentID(_ context: Context) -> StudioTooltipPresentationContentID? {
        contentID.map { card in
            StudioTooltipPresentationContentID(card: card, visible: isVisible,
                environment: StudioTooltipContentEnvironment(context.environment))
        }
    }

    private func hostedContent(_ context: Context) -> AnyView {
        AnyView(content().environment(\.self, context.environment)
            .environment(\.colorScheme, .light)
            .accessibilityHidden(!isVisible)
            .transaction { $0.animation = nil; $0.disablesAnimations = true })
    }
}

/// Render-server translation keeps the tooltip moving even when SwiftUI is
/// laying out the next chart. Its content/highlight still update immediately.
final class StudioTooltipHost: UIView {
    private let hosting: UIHostingController<AnyView>
    private var contentIdentity: StudioTooltipPresentationContentID?
    private var contentCacheHits = 0
    private var contentCacheMisses = 0
    private var transition: StudioTooltipTransition?
    private weak var deliveryCoordinator: StudioTooltipDeliveryCoordinator?
    private var pendingDelivery: StudioTooltipDeliveryCoordinator.Request?
    private var installedDelivery: StudioTooltipDeliveryCoordinator.Resolution?
    private var preparedRevision: UInt64?
    private var preparingDelivery = false
    private var committingDelivery = false
    private var positionBasis: CGPoint = .zero
    private var clientTransition: StudioTooltipTransition?
    private var clientStagedPoint: CGPoint?
    private var clientStagedEpoch: TimeInterval?
    private var clientStagedModelTime: CFTimeInterval?
    private var clientCommittedPoint: CGPoint?
    private var clientCommittedEpoch: TimeInterval?
    private let deliveryEpoch: () -> StudioTooltipDeliveryEpoch
    private var commitDriver: (any StudioTooltipCommitDriving)?
    private static let animationKey = "studio.tooltip.position"

    init(content: AnyView,
         contentIdentity: StudioTooltipPresentationContentID? = nil,
         deliveryEpoch: (() -> StudioTooltipDeliveryEpoch)? = nil,
         commitDriver: (any StudioTooltipCommitDriving)? = nil) {
        self.contentIdentity = contentIdentity
        self.deliveryEpoch = deliveryEpoch ?? StudioTooltipDeliveryEpoch.current
        self.commitDriver = commitDriver
        StudioMotionProbe.mark("tooltip.host.create")
        hosting = UIHostingController(rootView: content)
        super.init(frame: .zero)
        backgroundColor = .clear
        clipsToBounds = false
        isUserInteractionEnabled = false
        hosting.safeAreaRegions = []
        hosting.view.backgroundColor = .clear
        hosting.view.clipsToBounds = false
        hosting.view.isUserInteractionEnabled = false
        addSubview(hosting.view)
        // An explicitly injected epoch retains the synchronous deterministic
        // fallback used by native tests. The normal manual path uses UIKit's
        // commit phase on iOS18+, and iOS17 keeps the synchronous fallback.
        if self.commitDriver == nil, deliveryEpoch == nil {
            if #available(iOS 18.0, *) {
                self.commitDriver = StudioTooltipCommitDriver(view: self)
            }
        }
        self.commitDriver?.onCommit = { [weak self] context in
            self?.commitPreparedDelivery(context: context) ?? true
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setContent(_ value: AnyView) {
        hosting.rootView = value
        contentIdentity = nil
        preparedRevision = nil
        if StudioMotionProbe.isEnabled {
            contentCacheMisses &+= 1
            StudioMotionProbe.mark("tooltip.content.cache result=miss hits=\(contentCacheHits) misses=\(contentCacheMisses)")
        }
    }

    @discardableResult
    func setContentIfNeeded(_ identity: StudioTooltipPresentationContentID?,
                            makeContent: () -> AnyView) -> Bool {
        // Nil preserves the legacy behavior for generic callers that cannot
        // describe all content dependencies. Only hosted content is cached:
        // visibility/coordinator/present still run in every updateUIView.
        guard identity == nil || identity != contentIdentity else {
            if StudioMotionProbe.isEnabled {
                contentCacheHits &+= 1
                StudioMotionProbe.mark("tooltip.content.cache result=hit hits=\(contentCacheHits) misses=\(contentCacheMisses)")
            }
            return false
        }
        setContent(makeContent())
        contentIdentity = identity
        return true
    }

    func setDeliveryCoordinator(_ coordinator: StudioTooltipDeliveryCoordinator?) {
        guard deliveryCoordinator !== coordinator else { return }
        deliveryCoordinator?.detachNativeOwner(self)
        deliveryCoordinator = coordinator
        coordinator?.attachNativeOwner(self)
        pendingDelivery = nil
        installedDelivery = nil
        preparedRevision = nil
        clientTransition = nil
        clientStagedPoint = nil
        clientStagedEpoch = nil
        clientStagedModelTime = nil
        clientCommittedPoint = nil
        clientCommittedEpoch = nil
        commitDriver?.cancelPending()
    }

    func tearDownDelivery() {
        setDeliveryCoordinator(nil)
        commitDriver?.invalidate()
        commitDriver = nil
    }

    func setPositionBasis(_ basis: CGPoint) {
        positionBasis = basis
        if clientTransition != nil, let point = clientStagedPoint {
            applyClientPoint(point)
        }
    }

    func clientFrameDidCommit(modelTime: CFTimeInterval) {
        guard clientStagedModelTime == modelTime, let point = clientStagedPoint else { return }
        clientCommittedPoint = point
        clientCommittedEpoch = clientStagedEpoch
        if StudioMotionProbe.isEnabled {
            StudioMotionProbe.mark("tooltip.client.afterCommit model=\(modelTime) point=[\(point.x),\(point.y)] epoch=\(clientCommittedEpoch ?? 0)")
        }
    }

    func setVisibility(_ visible: Bool) {
        let wasVisible = !isHidden
        if !visible {
            pendingDelivery = nil
            preparedRevision = nil
            commitDriver?.cancelPending()
        }
        isHidden = !visible
        accessibilityElementsHidden = !visible
        hosting.view.accessibilityElementsHidden = !visible
        if visible, !wasVisible, window != nil, clientTransition != nil {
            commitDriver?.requestCommit()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        StudioMotionProbe.mark("tooltip.host.layout")
        // Updating frame while translated would feed its transformed origin
        // back into layout. Bounds/center preserve the independent CA motion.
        hosting.view.bounds = CGRect(origin: .zero, size: bounds.size)
        hosting.view.center = CGPoint(x: bounds.midX, y: bounds.midY)
        preparePendingDeliveryIfReady()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        commitDriver?.setAttached(window != nil)
        preparePendingDeliveryIfReady()
        if window != nil, !isHidden, clientTransition != nil {
            commitDriver?.requestCommit()
        }
    }

    func present(_ next: StudioTooltipTransition,
                 request: StudioTooltipDeliveryCoordinator.Request? = nil) {
        if StudioMotionProbe.isEnabled {
            StudioMotionProbe.mark("tooltip.content.present revision=\(request?.revision ?? 0) hits=\(contentCacheHits) misses=\(contentCacheMisses)")
        }
        if let request {
            guard let deliveryCoordinator,
                  deliveryCoordinator.isCurrent(request, owner: self),
                  request.target == next.to else { return }
            if installedDelivery?.revision == request.revision { return }
            pendingDelivery = request
            preparePendingDeliveryIfReady()
        } else {
            pendingDelivery = nil
            installedDelivery = nil
            preparedRevision = nil
            let wasClientDriven = clientTransition != nil
            clientTransition = nil
            clientStagedPoint = nil
            clientStagedEpoch = nil
            clientStagedModelTime = nil
            clientCommittedPoint = nil
            clientCommittedEpoch = nil
            commitDriver?.cancelPending()
            // Force restoration of the legacy identity model transform even
            // when its nominal transition equals the final client request.
            if wasClientDriven { transition = nil }
            install(next, caEpoch: nil)
        }
    }

    private func preparePendingDeliveryIfReady() {
        guard !preparingDelivery else { return }
        preparingDelivery = true
        defer { preparingDelivery = false }
        // Prepare the latest request synchronously. Preparing UIHosting content
        // can reenter with a newer target; that target must not wait for an
        // unrelated future layout after the old revision is rejected.
        while let request = pendingDelivery {
            guard let coordinator = deliveryCoordinator,
                  !isHidden, window != nil, bounds.width > 0, bounds.height > 0 else { return }
            guard coordinator.isCurrent(request, owner: self) else {
                pendingDelivery = nil
                return
            }
            if preparedRevision != request.revision {
                // Keep expensive SwiftUI content work in the native update,
                // not inside the beforeCommit observer.
                hosting.view.setNeedsLayout()
                hosting.view.layoutIfNeeded()
            }
            guard !isHidden, window != nil, bounds.width > 0, bounds.height > 0 else { return }
            guard deliveryCoordinator === coordinator else { continue }
            guard pendingDelivery?.revision == request.revision else { continue }
            preparedRevision = request.revision
            if let commitDriver {
                commitDriver.requestCommit()
                // The late-beforeCommit path may drain synchronously here.
                // If that drain reenters with newer unprepared content, finish
                // preparing it now; a future commit cannot lay it out for us.
                if let latest = pendingDelivery,
                   preparedRevision != latest.revision { continue }
                return
            }
            // The injected-clock test seam and iOS17 fallback resolve now.
            // If the epoch provider reenters with newer content, this outer
            // preparation loop services it before returning.
            _ = commitPreparedDelivery(context: nil)
        }
    }

    @discardableResult
    private func commitPreparedDelivery(context: StudioTooltipCommitContext?) -> Bool {
        guard !committingDelivery else { return pendingDelivery == nil && clientTransition == nil }
        committingDelivery = true
        defer { committingDelivery = false }
        guard !isHidden, window != nil else { return true }
        var currentFrame: StudioTooltipDeliveryEpoch?
        func frame(_ context: StudioTooltipCommitContext) -> StudioTooltipDeliveryEpoch {
            if let currentFrame { return currentFrame }
            let floor = max(clientStagedEpoch ?? 0,
                            deliveryCoordinator?.minimumDeliveryUptime ?? 0)
            let value = context.frameEpoch(sampled: deliveryEpoch(), minimumUptime: floor)
            currentFrame = value
            return value
        }
        while let request = pendingDelivery {
            guard let coordinator = deliveryCoordinator,
                  !isHidden, window != nil, bounds.width > 0, bounds.height > 0 else {
                return false
            }
            guard coordinator.isCurrent(request, owner: self) else {
                pendingDelivery = nil
                preparedRevision = nil
                return true
            }
            guard preparedRevision == request.revision else { return false }
            // A new trajectory must not inherit a modelTime that already
            // predates this input's delivery by a missed update. Keep the raw
            // actual pair distinct for the causal start policy and diagnostics.
            let sampled = deliveryEpoch()
            let minimum = max(clientStagedEpoch ?? 0,
                              coordinator.minimumDeliveryUptime ?? 0)
            let replacement = context?.epoch(sampled: sampled,
                minimumUptime: minimum) ?? sampled
            // A UIKit model timestamp can precede content delivery, even in
            // an on-time update. The new transition starts at its first
            // submission and never consumes that preparation interval.
            let epoch = replacement.notBefore(sampled.uptime)
            guard deliveryCoordinator === coordinator,
                  pendingDelivery?.revision == request.revision else { continue }
            guard let resolved = coordinator.resolve(request, owner: self,
                                                      epoch: epoch,
                                                      replacingAt: replacement.uptime) else { continue }
            // P0 in this same commit must use the chosen start epoch, not a
            // previously cached stale model epoch. Ordinary following ticks
            // continue to use frame(modelTime), bounded by this staged epoch.
            if context != nil { currentFrame = epoch }
            pendingDelivery = nil
            preparedRevision = nil
            if installedDelivery != resolved {
                installedDelivery = resolved
                let installStart = CACurrentMediaTime()
                if let context, commitDriver != nil {
                    // Manual client frames have no autonomous CA clock. P0 of
                    // the replacement is the old trajectory evaluated at THIS
                    // frame epoch, and that exact point is staged now.
                    if clientTransition == nil {
                        hosting.view.layer.removeAnimation(forKey: Self.animationKey)
                    }
                    transition = resolved.transition
                    clientTransition = resolved.transition
                } else {
                    // iOS17 and injected direct-clock clients keep the original
                    // native keyframe fallback, including its gesture clock.
                    install(resolved.transition, caEpoch: resolved.caEpoch)
                }
                if StudioMotionProbe.isEnabled, let context {
                    let installEnd = CACurrentMediaTime()
                    let missed = sampled.caTime > context.completionDeadline
                    StudioMotionProbe.mark("tooltip.delivery.commit revision=\(request.revision) model=\(context.modelTime) deadline=\(context.completionDeadline) estimate=\(context.estimatedPresentation) sampledCA=\(sampled.caTime) sampledUptime=\(sampled.uptime) chosenCA=\(resolved.caEpoch) missed=\(missed) installStart=\(installStart) installEnd=\(installEnd) cost=\(installEnd-installStart)")
                    commitDriver?.noteResolvedDelivery(revision: request.revision,
                                                        modelTime: context.modelTime)
                }
            }
        }
        if let context, clientTransition != nil {
            stageClientFrame(at: frame(context), modelTime: context.modelTime)
            guard let clientTransition, let epoch = clientStagedEpoch else { return true }
            if clientTransition.from == clientTransition.to { return true }
            return epoch >= clientTransition.started + clientTransition.curve.duration
        }
        return true
    }

    private func stageClientFrame(at epoch: StudioTooltipDeliveryEpoch,
                                  modelTime: CFTimeInterval) {
        guard let clientTransition else { return }
        let time = max(epoch.uptime, clientStagedEpoch ?? epoch.uptime)
        let point = clientTransition.position(at: time)
        clientStagedPoint = point
        clientStagedEpoch = time
        clientStagedModelTime = modelTime
        applyClientPoint(point)
        if StudioMotionProbe.isEnabled {
            StudioMotionProbe.mark("tooltip.client.stage model=\(modelTime) epoch=\(time) point=[\(point.x),\(point.y)] basis=[\(positionBasis.x),\(positionBasis.y)] relative=[\(point.x-positionBasis.x),\(point.y-positionBasis.y)]")
        }
    }

    private func applyClientPoint(_ point: CGPoint) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        hosting.view.layer.transform = CATransform3DMakeTranslation(
            point.x - positionBasis.x, point.y - positionBasis.y, 0)
        CATransaction.commit()
    }

    private func install(_ next: StudioTooltipTransition, caEpoch: CFTimeInterval?) {
        guard transition != next else { return }
        let layer = hosting.view.layer
        transition = next
        layer.removeAnimation(forKey: Self.animationKey)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.transform = CATransform3DIdentity
        CATransaction.commit()
        guard next.curve.duration > 0 else { return }

        let from = next.from
        guard from != next.to else { return }
        let animation = CAKeyframeAnimation(keyPath: "transform")
        animation.values = next.curve.samples.map { sample in
            NSValue(caTransform3D: CATransform3DMakeTranslation(
                from.x + (next.to.x - from.x) * sample.progress - next.to.x,
                from.y + (next.to.y - from.y) * sample.progress - next.to.y, 0))
        }
        animation.keyTimes = next.curve.samples.map { NSNumber(value: $0.time / next.curve.duration) }
        animation.calculationMode = .linear
        animation.duration = next.curve.duration
        // A manual delivery passes the ready epoch shared by its model.
        // Legacy callers keep their original gesture clock. Never rebase only
        // CA or retarget from a stale presentationLayer sample.
        if let caEpoch {
            animation.beginTime = layer.convertTime(caEpoch, from: nil)
            // A reference epoch may fall after the render sample. Keep the
            // initial translation until beginTime, rather than expose the
            // final identity transform for a frame and then jump backwards.
            animation.fillMode = .backwards
        } else {
            // Legacy callers and automatic/reflow still use their gesture clock.
            let elapsed = max(0, ProcessInfo.processInfo.systemUptime - next.started)
            animation.beginTime = layer.convertTime(CACurrentMediaTime() - elapsed, from: nil)
        }
        animation.isRemovedOnCompletion = true
        layer.add(animation, forKey: Self.animationKey)
    }
}

/// Observe an outside press before another button handles its release. Failing
/// immediately leaves scrolling, navigation and native controls in charge.
struct StudioChartOutsidePress: UIViewRepresentable {
    var plot: CGRect
    var outside: () -> Void

    func makeUIView(context: Context) -> StudioChartPressBoundary {
        StudioChartPressBoundary(plot: plot, outside: outside)
    }
    func updateUIView(_ view: StudioChartPressBoundary, context: Context) {
        view.plot = plot
        view.outside = outside
    }
    static func dismantleUIView(_ view: StudioChartPressBoundary, coordinator: ()) {
        view.detach()
    }
}

final class StudioChartPressBoundary: UIView {
    var plot: CGRect
    var outside: () -> Void
    private weak var observedWindow: UIWindow?
    private var observer: StudioOutsidePressRecognizer?

    init(plot: CGRect, outside: @escaping () -> Void) {
        self.plot = plot
        self.outside = outside
        super.init(frame: .zero)
        backgroundColor = .clear
        isUserInteractionEnabled = false
        isAccessibilityElement = false
    }
    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window !== observedWindow else { return }
        detach()
        guard let window else { return }
        let recognizer = StudioOutsidePressRecognizer { [weak self] touch in
            guard let self else { return }
            let point = touch.location(in: self)
            let canvas = CGRect(x: StudioTooltipPlacement.left, y: 0,
                                width: self.plot.maxX + 16 - StudioTooltipPlacement.left, height: 186)
            guard canvas.contains(point), !self.plot.contains(point) else { return }
            self.outside()
        }
        window.addGestureRecognizer(recognizer)
        observedWindow = window
        observer = recognizer
    }

    func detach() {
        if let observer { observedWindow?.removeGestureRecognizer(observer) }
        observer = nil
        observedWindow = nil
    }
}

private final class StudioOutsidePressRecognizer: UIGestureRecognizer {
    private let began: (UITouch) -> Void
    init(began: @escaping (UITouch) -> Void) {
        self.began = began
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if let touch = touches.first { began(touch) }
        state = .failed
    }
}
