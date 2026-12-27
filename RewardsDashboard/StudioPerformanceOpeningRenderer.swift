import SwiftUI
import UIKit
import QuartzCore

/// Observe the incoming page in presentation coordinates. Preparation time is
/// excluded; P50 is the same independent visible anchor used by the video audit.
struct StudioPerformanceNavigationSampler {
    private var previous: (time: CFTimeInterval, progress: Double)?
    private var resolved = false

    mutating func observe(x: CGFloat, width: CGFloat, timestamp: CFTimeInterval) -> CFTimeInterval? {
        guard !resolved, x.isFinite, width.isFinite, width > 0, timestamp.isFinite else { return nil }
        if let previous, timestamp <= previous.time { return nil }
        let progress = min(1, max(0, Double(1 - x / width)))
        defer { previous = (timestamp, progress) }
        guard progress >= 0.5 else { return nil }
        resolved = true
        if let previous, previous.progress < 0.5, progress > previous.progress {
            return previous.time + (timestamp - previous.time) * (0.5 - previous.progress) / (progress - previous.progress)
        }
        return timestamp
    }
}

/// The opening clock and the display clock have different jobs: the former
/// supplies absolute deadlines; this sequence reserves one submitted frame for
/// bars before revealing an already-laid-out inspection. It never owns data.
struct StudioPerformanceFrameSequence {
    enum Surface: Equatable { case white, gray, bars, inspected }
    private(set) var surface: Surface = .white
    private(set) var manual = false
    private(set) var finished = false
    private(set) var cancelled = false
    private var barsTarget: CFTimeInterval?
    private var inspectedTarget: CFTimeInterval?

    mutating func advance(timestamp: CFTimeInterval, targetTimestamp: CFTimeInterval,
                          requestedStage: StudioPerformanceOpening.Stage,
                          ready: Bool) {
        guard !cancelled, !finished else { return }
        let interval = max(1.0 / 240.0, targetTimestamp - timestamp)
        if let inspectedTarget {
            if timestamp + 0.000001 >= inspectedTarget + interval * 2 { finished = true }
            return
        }
        if surface == .inspected {
            inspectedTarget = targetTimestamp
            return
        }
        if let barsTarget {
            // targetTimestamp belongs to the frame submitted by the preceding
            // callback. Do not start another Task or reconstruct a hosted view.
            if timestamp + 0.000001 >= barsTarget {
                surface = .inspected
                inspectedTarget = targetTimestamp
            }
            return
        }
        switch requestedStage {
        case .white: surface = .white
        case .gray: surface = .gray
        case .values:
            guard ready else { return }
            if manual {
                surface = .inspected
                inspectedTarget = targetTimestamp
            } else {
                surface = .bars
                barsTarget = targetTimestamp
            }
        }
    }

    mutating func releaseManualInspection() {
        guard !cancelled else { return }
        manual = true
        barsTarget = nil
        if surface == .bars || surface == .inspected {
            surface = .inspected
            inspectedTarget = nil
        }
    }

    mutating func cancel() { cancelled = true }
}

/// A reference held by @State, deliberately not ObservableObject. Display-link
/// ticks only change native layer opacity; they cannot reroot the SwiftUI page.
@MainActor final class StudioPerformanceFrameCoordinator {
    enum Role: Hashable { case normalChart, inspectedChart, tooltip }
    var permitsInspection: Bool { sequence.surface == .bars || sequence.surface == .inspected }
    var shouldPrepareOpeningBitmap: Bool { !sequence.manual && !sequence.finished && !sequence.cancelled }
    private final class WeakView {
        weak var view: UIView?
        var ready = false
        init(_ view: UIView) { self.view = view }
    }

    private weak var opening: StudioPerformanceOpening?
    private var token: StudioPerformanceOpening.Token?
    private weak var renderer: StudioPerformanceOpeningViewController?
    private var views: [Role: WeakView] = [:]
    private var sequence = StudioPerformanceFrameSequence()
    private var displayLink: CADisplayLink?
    private var displayTarget: StudioPerformanceOpeningDisplayTarget?
    private var expectsTooltip = true
    private var completedCallback = false
    private var onFinished: (() -> Void)?
    private var navigationSettled = false
    private var navigationProbeCount = 0
    private var navigationSampler = StudioPerformanceNavigationSampler()
    private var scheduledOrigin: CFTimeInterval?
    private var rolesScheduled = false
    private var opacityTraceCount = 0
    private var opacityScheduleTraces = Set<ObjectIdentifier>()
    private var normalBitmapExportReserved = false

    func configure(opening: StudioPerformanceOpening, token: StudioPerformanceOpening.Token,
                   renderer: StudioPerformanceOpeningViewController, expectsTooltip: Bool,
                   onFinished: (() -> Void)?) {
        let changed = self.opening !== opening || self.token != token
        if changed {
            freezeScheduledLayers()
            stopDisplayLink()
            self.opening = opening
            self.token = token
            sequence = StudioPerformanceFrameSequence()
            completedCallback = false
            navigationProbeCount = 0
            navigationSampler = StudioPerformanceNavigationSampler()
            scheduledOrigin = nil
            rolesScheduled = false
            navigationSettled = false
            opacityTraceCount = 0
            opacityScheduleTraces.removeAll()
            normalBitmapExportReserved = false
        }
        self.renderer = renderer
        self.expectsTooltip = expectsTooltip
        self.onFinished = onFinished
        renderer.loadViewIfNeeded()
        opening.navigation.registerIncoming(renderer.navigationSurface, token: token)
        applySurface()
        resumeIfMounted()
    }

    func register(_ view: UIView, role: Role) {
        if views[role]?.view !== view {
            views[role] = WeakView(view)
            if let origin = scheduledOrigin, !sequence.manual, !sequence.finished, !sequence.cancelled {
                schedule(view.layer, role: role, origin: origin)
            }
        }
        applyRole(role)
    }

    func layerReady(_ view: UIView, role: Role) {
        register(view, role: role)
        let contentReady = (view as? StudioPerformanceOpeningChartBitmapHost)?.hasUsableContent ?? true
        views[role]?.ready = contentReady && view.window != nil && view.bounds.width > 0 && view.bounds.height > 0
        resumeIfMounted()
    }

    func unregister(_ view: UIView, role: Role) {
        guard views[role]?.view === view else { return }
        views.removeValue(forKey: role)
    }

    func rendererDidLayout() {
        opening?.navigation.didLayout()
        resumeIfMounted()
    }

    func reserveNormalBitmapExport() -> Bool {
        guard StudioMotionProbe.isEnabled, token != nil, !normalBitmapExportReserved else { return false }
        normalBitmapExportReserved = true
        return true
    }

    func detachRenderer(_ view: StudioPerformanceOpeningViewController) {
        if let opening, let token { opening.navigation.unregisterIncoming(view.navigationSurface, token: token) }
        cancel()
    }

    /// Cancel the automatic pending reveal before a real press/dismissal. A
    /// press during a loader does not prematurely expose the page underneath.
    func releaseManualInspection() {
        for item in views.values {
            if let view = item.view { StudioPerformanceOpacitySchedule.freeze(layer: view.layer) }
        }
        sequence.releaseManualInspection()
        applySurface()
        resumeIfMounted()
    }

    /// Called at pop initiation, not only after the outgoing transition ends.
    /// Preserve its current pixels while rejecting every stale callback.
    func cancel() {
        freezeScheduledLayers()
        sequence.cancel()
        stopDisplayLink()
        onFinished = nil
    }

    private func resumeIfMounted() {
        guard displayLink == nil, !sequence.cancelled, !sequence.finished,
              renderer?.viewIfLoaded?.window != nil, opening != nil, token != nil else { return }
        let target = StudioPerformanceOpeningDisplayTarget(owner: self)
        let link = CADisplayLink(target: target,
                                 selector: #selector(StudioPerformanceOpeningDisplayTarget.tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 60, preferred: 60)
        displayTarget = target
        displayLink = link
        link.add(to: .main, forMode: .common)
    }

    fileprivate func tick(_ link: CADisplayLink) {
        guard let opening, let token, opening.snapshot(for: token) != nil,
              renderer?.viewIfLoaded?.window != nil else { cancel(); return }
        // Use the callback's actual submission deadline, not a 16.7 ms sleep
        // added to the time SwiftUI happened to mount the destination.
        let instant = link.targetTimestamp
        let presentedX = renderer?.presentedOriginX()
        if navigationProbeCount < 90, let x = presentedX {
            StudioMotionProbe.mark("perf.navigation.x=\(x),timestamp=\(link.timestamp),target=\(instant)")
            navigationProbeCount += 1
        }
        guard opening.navigation.hasStartedPush(for: token) else { return }
        let shouldPrepareReal = !navigationSettled && opening.navigation.hasSettledPush(for: token)
        if shouldPrepareReal {
            navigationSettled = true
            StudioMotionProbe.mark("perf.navigation.settled")
        }
        // Do not consume loader time while the page is still being mounted.
        guard opening.presentedNavigationAnchor != nil, let origin = opening.effectiveOrigin(for: token) else { return }
        let requested: StudioPerformanceOpening.Stage =
            instant < origin + StudioPerformanceOpening.whiteDuration ? .white :
            (instant < origin + StudioPerformanceOpening.valuesDuration ? .gray : .values)
        if scheduledOrigin == nil {
            scheduledOrigin = origin
            renderer?.scheduleOpeningOpacity(grayAt: origin + StudioPerformanceOpening.whiteDuration,
                                              valuesAt: origin + StudioPerformanceOpening.valuesDuration)
            StudioMotionProbe.mark("perf.opacity.masks.scheduled")
        }
        if shouldPrepareReal {
            // Install the white deadline before doing any expensive layout.
            // Real content is not evaluated until the page is at rest.
            renderer?.prepareRealContent()
        }
        let chartReady = views[.normalChart]?.ready == true && views[.inspectedChart]?.ready == true
        let tooltipReady = !expectsTooltip || sequence.manual || views[.tooltip]?.ready == true
        if !rolesScheduled && chartReady && tooltipReady {
            rolesScheduled = true
            // Keep gray opaque until a real page is laid out. The original
            // absolute deadline is retained if preparation finishes late.
            renderer?.scheduleRealReveal(valuesAt: origin + StudioPerformanceOpening.valuesDuration)
            if !sequence.manual {
                for (role, item) in views {
                    if let view = item.view { schedule(view.layer, role: role, origin: origin) }
                }
            }
            StudioMotionProbe.mark("perf.opacity.scheduled")
        }
        let opacityBefore = captureOpacity(link)
        var opacityAfter = ""
        let old = sequence.surface
        sequence.advance(timestamp: link.timestamp, targetTimestamp: instant,
                         requestedStage: requested, ready: chartReady && tooltipReady)
        if sequence.surface != old {
            StudioMotionProbe.mark("perf.frame.\(sequence.surface)")
            applySurface()
            if opacityBefore != nil { opacityAfter += " post.\(sequence.surface)=[\(opacityLayerFields())]" }
        }
        // Keep the model clock useful for non-observing diagnostics. No view
        // in this renderer subscribes to its @Published stage.
        _ = opening.refresh(token)
        if sequence.finished {
            stopDisplayLink()
            guard !completedCallback else { return }
            completedCallback = true
            renderer?.discardOpeningMasks()
            if opacityBefore != nil { opacityAfter += " post.discard=[\(opacityLayerFields())]" }
            let finished = onFinished
            onFinished = nil
            finished?()
        }
        if let opacityBefore { StudioMotionProbe.mark("perf.opacity.trace " + opacityBefore + opacityAfter) }
    }

    private func applySurface() {
        guard !sequence.cancelled else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        renderer?.present(sequence.surface)
        for role in [Role.normalChart, .inspectedChart, .tooltip] { applyRole(role) }
        CATransaction.commit()
    }

    private func applyRole(_ role: Role) {
        guard !sequence.cancelled else { return }
        guard let view = views[role]?.view else { return }
        let inspected: Bool
        switch sequence.surface {
        // Warm every real view behind the opaque white surface. Keep selected
        // content mounted when the gray loader subsequently covers the chart.
        case .white: inspected = true
        case .gray, .bars: inspected = sequence.manual
        case .inspected: inspected = true
        }
        let visible = sequence.surface == .white || (role == .normalChart ? !inspected : inspected)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        view.layer.opacity = visible ? 1 : 0
        CATransaction.commit()
        // These layers render decoration; gestures remain on RewardChart.
        view.isUserInteractionEnabled = false
        view.accessibilityElementsHidden = !visible || sequence.surface == .white || sequence.surface == .gray
    }

    private func schedule(_ layer: CALayer, role: Role, origin: CFTimeInterval) {
        let values = origin + StudioPerformanceOpening.valuesDuration
        let panel = values + 1.0 / 60
        switch role {
        case .normalChart: StudioPerformanceOpacitySchedule.normalChart(layer: layer, panelAt: panel)
        case .inspectedChart, .tooltip:
            StudioPerformanceOpacitySchedule.inspection(layer: layer, valuesAt: values, panelAt: panel)
        }
        traceSchedule(layer, role: String(describing: role))
    }

    /// Diagnostic text only: compare the layer's model and render-server
    /// presentation in the same callback, before and after metadata updates.
    private func captureOpacity(_ link: CADisplayLink) -> String? {
        guard StudioMotionProbe.isEnabled, opacityTraceCount < 90 else { return nil }
        opacityTraceCount += 1
        let fields = ["phase=pre", "timestamp=\(link.timestamp)",
                      "target=\(link.targetTimestamp)", "uptime=\(ProcessInfo.processInfo.systemUptime)",
                      "caNow=\(CACurrentMediaTime())", opacityLayerFields()]
        return fields.joined(separator: " ")
    }

    private func opacityLayerFields() -> String {
        var fields = ["sampleTime=\(CACurrentMediaTime())"]
        if let renderer { fields.append(renderer.opacityDiagnostic()) }
        for role in [Role.normalChart, .inspectedChart, .tooltip] {
            fields.append(StudioPerformanceOpacityDiagnostic.layer(views[role]?.view?.layer,
                                                                   name: String(describing: role)))
        }
        return fields.joined(separator: " ")
    }

    fileprivate func traceSchedule(_ layer: CALayer, role: String) {
        guard StudioMotionProbe.isEnabled,
              opacityScheduleTraces.insert(ObjectIdentifier(layer)).inserted else { return }
        let animation = layer.animationKeys()?.first(where: {
            $0.hasPrefix("studio.performance.opening.opacity.")
        }).flatMap { layer.animation(forKey: $0) as? CAKeyframeAnimation }
        guard let animation else {
            StudioMotionProbe.mark("perf.opacity.schedule role=\(role) animation=nil")
            return
        }
        let keys = animation.keyTimes?.map { $0.stringValue }.joined(separator: ",") ?? "nil"
        let values = animation.values?.map { String(describing: $0) }.joined(separator: ",") ?? "nil"
        StudioMotionProbe.mark("perf.opacity.schedule role=\(role) begin=\(animation.beginTime) duration=\(animation.duration) globalBegin=\(layer.convertTime(animation.beginTime, to: nil)) globalEnd=\(layer.convertTime(animation.beginTime + animation.duration, to: nil)) keyTimes=[\(keys)] values=[\(values)] mode=\(animation.calculationMode.rawValue) speed=\(layer.speed) layerBegin=\(layer.beginTime) layerOffset=\(layer.timeOffset)")
    }

    private func freezeScheduledLayers() {
        renderer?.freezeOpeningOpacity()
        for item in views.values {
            if let view = item.view { StudioPerformanceOpacitySchedule.freeze(layer: view.layer) }
        }
    }

    private func stopDisplayLink() {
        displayLink?.invalidate()
        displayLink = nil
        displayTarget = nil
    }
}

@MainActor private final class StudioPerformanceOpeningDisplayTarget: NSObject {
    private weak var owner: StudioPerformanceFrameCoordinator?
    init(owner: StudioPerformanceFrameCoordinator) { self.owner = owner }
    @objc func tick(_ link: CADisplayLink) {
        guard let owner else { link.invalidate(); return }
        owner.tick(link)
    }
}

/// Three separate, fully laid-out pages, in real/gray/white order. Native
/// opacity switches do not recreate the real page or its UILabel inspection.
struct StudioPerformanceOpeningRenderer<Real: View, Gray: View, White: View>: UIViewControllerRepresentable {
    let opening: StudioPerformanceOpening
    let token: StudioPerformanceOpening.Token
    let frameCoordinator: StudioPerformanceFrameCoordinator
    var expectsTooltip = true
    var onFinished: (() -> Void)?
    @ViewBuilder var real: () -> Real
    @ViewBuilder var gray: () -> Gray
    @ViewBuilder var white: () -> White

    func makeUIViewController(context: Context) -> StudioPerformanceOpeningViewController {
        StudioPerformanceOpeningViewController(real: { hosted(real(), context) },
                                               gray: hosted(gray(), context),
                                               white: hosted(white(), context))
    }

    func updateUIViewController(_ view: StudioPerformanceOpeningViewController, context: Context) {
        // Called for actual SwiftUI data/interaction updates, never by the
        // display link. Visible-page content must still track edited amounts.
        view.setContent(real: { hosted(real(), context) }, gray: hosted(gray(), context),
                        white: hosted(white(), context))
        frameCoordinator.configure(opening: opening, token: token, renderer: view,
                                   expectsTooltip: expectsTooltip, onFinished: onFinished)
        view.frameCoordinator = frameCoordinator
    }

    static func dismantleUIViewController(_ view: StudioPerformanceOpeningViewController, coordinator: ()) {
        view.frameCoordinator?.detachRenderer(view)
        view.frameCoordinator = nil
    }

    private func hosted<V: View>(_ content: V, _ context: Context) -> AnyView {
        AnyView(content.environment(\.self, context.environment)
            .environment(\.colorScheme, .light))
    }
}

@MainActor final class StudioPerformanceOpeningViewController: UIViewController {
    weak var frameCoordinator: StudioPerformanceFrameCoordinator?
    private var real: UIHostingController<AnyView>?
    private var latestRealContent: () -> AnyView
    private let gray: UIHostingController<AnyView>
    private let white: UIHostingController<AnyView>
    private var masksDiscarded = false
    private var previousSurface: StudioPerformanceFrameSequence.Surface = .white
    let navigationSurface = UIView()

    init(real: @escaping () -> AnyView, gray: AnyView, white: AnyView) {
        latestRealContent = real
        self.gray = UIHostingController(rootView: gray)
        self.white = UIHostingController(rootView: white)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        view.clipsToBounds = false
        navigationSurface.backgroundColor = .clear
        view.addSubview(navigationSurface)
        overrideUserInterfaceStyle = .light
        for child in [gray, white] { mount(child) }
        present(.white)
    }

    func setContent(real: @escaping () -> AnyView, gray: AnyView, white: AnyView) {
        latestRealContent = real
        if let mounted = self.real { mounted.rootView = real() }
        if !masksDiscarded {
            self.gray.rootView = gray
            self.white.rootView = white
        }
    }

    /// Called once at native navigation settlement. Subsequent source updates
    /// use the latest closure and retain the same real controller/state.
    func prepareRealContent() {
        guard real == nil else { return }
        StudioMotionProbe.mark("perf.real.prepare.begin")
        let child = UIHostingController(rootView: latestRealContent())
        real = child
        mount(child, below: gray.view)
        child.view.accessibilityElementsHidden = true
        child.view.isUserInteractionEnabled = false
        child.view.bounds = CGRect(origin: .zero, size: navigationSurface.bounds.size)
        child.view.center = CGPoint(x: navigationSurface.bounds.midX, y: navigationSurface.bounds.midY)
        child.view.layoutIfNeeded()
        view.setNeedsLayout()
        StudioMotionProbe.mark("perf.real.prepare.end")
    }

    private func mount(_ child: UIHostingController<AnyView>, below sibling: UIView? = nil) {
        child.safeAreaRegions = []
        child.overrideUserInterfaceStyle = .light
        addChild(child)
        child.view.backgroundColor = .clear
        child.view.clipsToBounds = false
        if let sibling { navigationSurface.insertSubview(child.view, belowSubview: sibling) }
        else { navigationSurface.addSubview(child.view) }
        child.didMove(toParent: self)
    }

    private var hostedChildren: [UIHostingController<AnyView>] {
        (real.map { [$0] } ?? []) + [gray, white]
    }

    func discardOpeningMasks() {
        guard !masksDiscarded else { return }
        masksDiscarded = true
        for child in [gray, white] {
            child.willMove(toParent: nil)
            child.view.removeFromSuperview()
            child.removeFromParent()
            child.rootView = AnyView(EmptyView())
        }
    }

    func scheduleOpeningOpacity(grayAt: CFTimeInterval, valuesAt: CFTimeInterval) {
        StudioPerformanceOpacitySchedule.hide(layer: white.view.layer, at: grayAt)
        frameCoordinator?.traceSchedule(white.view.layer, role: "white")
    }

    func scheduleRealReveal(valuesAt: CFTimeInterval) {
        StudioPerformanceOpacitySchedule.hide(layer: gray.view.layer, at: valuesAt)
        frameCoordinator?.traceSchedule(gray.view.layer, role: "gray")
    }

    func freezeOpeningOpacity() {
        guard isViewLoaded else { return }
        StudioPerformanceOpacitySchedule.freeze(layer: white.view.layer)
        StudioPerformanceOpacitySchedule.freeze(layer: gray.view.layer)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        navigationSurface.bounds = CGRect(origin: .zero, size: view.bounds.size)
        navigationSurface.center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        for child in hostedChildren where child.parent === self {
            child.view.bounds = CGRect(origin: .zero, size: navigationSurface.bounds.size)
            child.view.center = CGPoint(x: navigationSurface.bounds.midX, y: navigationSurface.bounds.midY)
            child.view.layoutIfNeeded()
        }
        frameCoordinator?.rendererDidLayout()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        frameCoordinator?.rendererDidLayout()
    }

    func presentedOriginX() -> CGFloat? {
        guard let window = viewIfLoaded?.window else { return nil }
        let presented = navigationSurface.layer.presentation() ?? navigationSurface.layer
        return presented.convert(.zero, to: window.layer.presentation() ?? window.layer).x
    }

    fileprivate func opacityDiagnostic() -> String {
        [StudioPerformanceOpacityDiagnostic.layer(white.viewIfLoaded?.layer, name: "white"),
         StudioPerformanceOpacityDiagnostic.layer(gray.viewIfLoaded?.layer, name: "gray"),
         StudioPerformanceOpacityDiagnostic.layer(real?.viewIfLoaded?.layer, name: "real"),
         "masksDiscarded=\(masksDiscarded)"].joined(separator: " ")
    }

    func present(_ surface: StudioPerformanceFrameSequence.Surface) {
        guard isViewLoaded else { return }
        if (surface == .bars || surface == .inspected) && (previousSurface == .white || previousSurface == .gray) {
            carryVisibleScrollOffset()
        }
        previousSurface = surface
        let top: UIHostingController<AnyView>
        switch surface {
        case .white: white.view.layer.opacity = 1; gray.view.layer.opacity = 1; top = white
        case .gray: white.view.layer.opacity = 0; gray.view.layer.opacity = 1; top = gray
        case .bars, .inspected:
            white.view.layer.opacity = 0
            gray.view.layer.opacity = real == nil ? 1 : 0
            top = real ?? gray
        }
        real?.view.layer.opacity = 1
        for child in hostedChildren {
            child.view.accessibilityElementsHidden = child !== top
            child.view.isUserInteractionEnabled = child === top
        }
    }

    private func carryVisibleScrollOffset() {
        func primaryScroll(in root: UIView) -> UIScrollView? {
            if let scroll = root as? UIScrollView, scroll.contentSize.height > scroll.bounds.height { return scroll }
            for child in root.subviews {
                if let found = primaryScroll(in: child) { return found }
            }
            return nil
        }
        guard let real, let source = primaryScroll(in: gray.view), let target = primaryScroll(in: real.view),
              abs(source.contentOffset.y - target.contentOffset.y) > 0.01 else { return }
        let lower = -target.adjustedContentInset.top
        let upper = max(lower, target.contentSize.height - target.bounds.height + target.adjustedContentInset.bottom)
        target.setContentOffset(CGPoint(x: target.contentOffset.x,
            y: min(upper, max(lower, source.contentOffset.y))), animated: false)
    }
}

private enum StudioPerformanceOpacityDiagnostic {
    static func layer(_ layer: CALayer?, name: String) -> String {
        guard let layer else { return "\(name).m=nil \(name).p=nil \(name).attached=false" }
        let presentation = layer.presentation().map { String($0.opacity) } ?? "nil"
        return "\(name).m=\(layer.opacity) \(name).p=\(presentation) \(name).attached=\(layer.superlayer != nil)"
    }
}

/// Supply real pixels for the sole uninspected opening frame. A live Canvas
/// behind an opaque loading page can have a display list without a presented
/// backing surface; a ready CGImage has no first-visible-frame raster work.
struct StudioPerformanceOpeningChartBitmap<Content: View, Fallback: View, Key: Equatable>: UIViewRepresentable {
    let frameCoordinator: StudioPerformanceFrameCoordinator
    let snapshotKey: Key
    let size: CGSize
    @ViewBuilder var content: () -> Content
    @ViewBuilder var fallback: () -> Fallback

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> StudioPerformanceOpeningChartBitmapHost {
        let view = StudioPerformanceOpeningChartBitmapHost(size: size)
        view.frameCoordinator = frameCoordinator
        frameCoordinator.register(view, role: .normalChart)
        return view
    }

    func updateUIView(_ view: StudioPerformanceOpeningChartBitmapHost, context: Context) {
        view.frameCoordinator = frameCoordinator
        let environment = StudioPerformanceOpeningEnvironment(context.environment)
        let cache = context.coordinator
        if frameCoordinator.shouldPrepareOpeningBitmap &&
            (cache.key != snapshotKey || cache.environment != environment || !cache.attempted) {
            cache.key = snapshotKey
            cache.environment = environment
            cache.attempted = true
            let source = content().environment(\.self, context.environment)
                .environment(\.colorScheme, .light)
                .frame(width: size.width, height: size.height)
            let renderer = ImageRenderer(content: source)
            renderer.proposedSize = ProposedViewSize(width: size.width, height: size.height)
            renderer.scale = 3
            renderer.colorMode = .nonLinear
            renderer.isOpaque = false
            if let image = renderer.cgImage,
               image.width == Int((size.width * 3).rounded()),
               image.height == Int((size.height * 3).rounded()) {
                view.setImage(image, size: size)
                StudioMotionProbe.mark("perf.normal.bitmap.ready=\(image.width)x\(image.height)")
                if frameCoordinator.reserveNormalBitmapExport() {
                    let export = StudioPerformanceNormalBitmapExport(image: image,
                        destination: FileManager.default.temporaryDirectory
                            .appendingPathComponent("studio-opening-normal.png"))
                    StudioMotionProbe.mark("perf.normal.bitmap.export.begin")
                    Task.detached(priority: .utility) {
                        let succeeded = export.writePNG()
                        await MainActor.run {
                            StudioMotionProbe.mark(succeeded ? "perf.normal.bitmap.export.complete" : "perf.normal.bitmap.export.failed")
                        }
                    }
                }
            } else {
                // A renderer failure must never strand an otherwise usable
                // dashboard behind the gray loading mask.
                let original = AnyView(fallback().environment(\.self, context.environment)
                    .environment(\.colorScheme, .light)
                    .transaction { $0.animation = nil; $0.disablesAnimations = true })
                view.setFallback(original, size: size)
                StudioMotionProbe.mark("perf.normal.bitmap.failed.fallback")
            }
        }
        frameCoordinator.register(view, role: .normalChart)
        frameCoordinator.layerReady(view, role: .normalChart)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: StudioPerformanceOpeningChartBitmapHost,
                     context: Context) -> CGSize? { size }

    static func dismantleUIView(_ view: StudioPerformanceOpeningChartBitmapHost, coordinator: Coordinator) {
        view.frameCoordinator?.unregister(view, role: .normalChart)
        view.frameCoordinator = nil
    }

    final class Coordinator {
        var key: Key?
        var environment: StudioPerformanceOpeningEnvironment?
        var attempted = false
    }
}

/// CGImage is immutable. This small ownership transfer carries only its strong
/// reference and a value URL; it never captures a UIView, store or renderer.
private struct StudioPerformanceNormalBitmapExport: @unchecked Sendable {
    let image: CGImage
    let destination: URL

    func writePNG() -> Bool {
        autoreleasepool {
            guard let png = UIImage(cgImage: image, scale: 3, orientation: .up).pngData() else { return false }
            do {
                try png.write(to: destination, options: .atomic)
                return true
            } catch { return false }
        }
    }
}

@MainActor final class StudioPerformanceOpeningChartBitmapHost: UIView {
    weak var frameCoordinator: StudioPerformanceFrameCoordinator?
    private var image: CGImage?
    private var expectedSize: CGSize
    private var fallbackHosting: UIHostingController<AnyView>?
    private var fallbackLaidOut = false
    var hasUsableContent: Bool {
        if let image {
            return image.width == Int((expectedSize.width * 3).rounded()) &&
                image.height == Int((expectedSize.height * 3).rounded())
        }
        return fallbackHosting != nil && fallbackLaidOut
    }

    init(size: CGSize) {
        expectedSize = size
        super.init(frame: .zero)
        backgroundColor = .clear
        isOpaque = false
        clipsToBounds = false
        isUserInteractionEnabled = false
        contentScaleFactor = 3
        layer.contentsScale = 3
        layer.contentsGravity = .resize
        layer.minificationFilter = .nearest
        layer.magnificationFilter = .nearest
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setImage(_ image: CGImage, size: CGSize) {
        expectedSize = size
        self.image = image
        fallbackHosting?.view.removeFromSuperview()
        fallbackHosting = nil
        fallbackLaidOut = false
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.contents = image
        CATransaction.commit()
        setNeedsLayout()
    }

    func setFallback(_ content: AnyView, size: CGSize) {
        expectedSize = size
        image = nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.contents = nil
        CATransaction.commit()
        if let hosting = fallbackHosting { hosting.rootView = content }
        else {
            let hosting = UIHostingController(rootView: content)
            hosting.safeAreaRegions = []
            hosting.view.backgroundColor = .clear
            hosting.view.clipsToBounds = false
            hosting.view.isUserInteractionEnabled = false
            fallbackHosting = hosting
            addSubview(hosting.view)
        }
        fallbackLaidOut = false
        setNeedsLayout()
    }

    override var intrinsicContentSize: CGSize { expectedSize }

    override func layoutSubviews() {
        super.layoutSubviews()
        if let hosting = fallbackHosting {
            hosting.view.bounds = CGRect(origin: .zero, size: bounds.size)
            hosting.view.center = CGPoint(x: bounds.midX, y: bounds.midY)
            hosting.view.layoutIfNeeded()
            fallbackLaidOut = bounds.width > 0 && bounds.height > 0
        }
        frameCoordinator?.layerReady(self, role: .normalChart)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        frameCoordinator?.layerReady(self, role: .normalChart)
    }
}

/// Gate an already-created Canvas or inspection without redrawing its pixels.
/// Passing an unchanged contentID also avoids rootView updates during a parent
/// update; omit it when the caller cannot describe all content dependencies.
struct StudioPerformanceOpeningLayer<Content: View>: UIViewRepresentable {
    let frameCoordinator: StudioPerformanceFrameCoordinator
    let role: StudioPerformanceFrameCoordinator.Role
    var contentID: AnyHashable?
    @ViewBuilder var content: () -> Content

    func makeUIView(context: Context) -> StudioPerformanceOpeningLayerHost {
        let view = StudioPerformanceOpeningLayerHost(content: hosted(context))
        view.frameCoordinator = frameCoordinator
        view.role = role
        frameCoordinator.register(view, role: role)
        return view
    }

    func updateUIView(_ view: StudioPerformanceOpeningLayerHost, context: Context) {
        view.frameCoordinator = frameCoordinator
        view.role = role
        let environment = StudioPerformanceOpeningEnvironment(context.environment)
        if contentID == nil || view.contentID != contentID || view.contentEnvironment != environment {
            view.setContent(hosted(context))
            view.contentID = contentID
            view.contentEnvironment = environment
        }
        frameCoordinator.register(view, role: role)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: StudioPerformanceOpeningLayerHost,
                     context: Context) -> CGSize? {
        uiView.fittingSize(width: proposal.width, height: proposal.height)
    }

    static func dismantleUIView(_ view: StudioPerformanceOpeningLayerHost, coordinator: ()) {
        if let role = view.role { view.frameCoordinator?.unregister(view, role: role) }
        view.frameCoordinator = nil
    }

    private func hosted(_ context: Context) -> AnyView {
        AnyView(content().environment(\.self, context.environment)
            .environment(\.colorScheme, .light)
            .transaction { $0.animation = nil; $0.disablesAnimations = true })
    }
}

struct StudioPerformanceOpeningEnvironment: Equatable {
    let viewport: DashboardViewport
    let scale: CGFloat
    let layoutDirection: LayoutDirection
    let locale: String
    let dynamicTypeSize: DynamicTypeSize
    let movingChrome: Bool
    init(_ environment: EnvironmentValues) {
        viewport = environment.dashboardViewport
        scale = environment.displayScale
        layoutDirection = environment.layoutDirection
        locale = environment.locale.identifier
        dynamicTypeSize = environment.dynamicTypeSize
        movingChrome = environment.studioMovingChrome
    }
}

@MainActor final class StudioPerformanceOpeningLayerHost: UIView {
    weak var frameCoordinator: StudioPerformanceFrameCoordinator?
    var role: StudioPerformanceFrameCoordinator.Role?
    var contentID: AnyHashable?
    var contentEnvironment: StudioPerformanceOpeningEnvironment?
    private let hosting: UIHostingController<AnyView>

    init(content: AnyView) {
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
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setContent(_ content: AnyView) {
        hosting.rootView = content
        invalidateIntrinsicContentSize()
        setNeedsLayout()
    }

    func fittingSize(width: CGFloat?, height: CGFloat?) -> CGSize {
        hosting.sizeThatFits(in: CGSize(width: width ?? UIView.layoutFittingExpandedSize.width,
                                       height: height ?? UIView.layoutFittingExpandedSize.height))
    }

    override var intrinsicContentSize: CGSize { fittingSize(width: nil, height: nil) }

    override func layoutSubviews() {
        super.layoutSubviews()
        hosting.view.bounds = CGRect(origin: .zero, size: bounds.size)
        hosting.view.center = CGPoint(x: bounds.midX, y: bounds.midY)
        hosting.view.layoutIfNeeded()
        if let role { frameCoordinator?.layerReady(self, role: role) }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if let role { frameCoordinator?.layerReady(self, role: role) }
    }
}
