import SwiftUI
import UIKit
import QuartzCore

/// A single measured curve supplies navigation and every opening deadline.
/// Invalid recordings are rejected rather than replaced by a guessed easing.
struct StudioPerformanceNavigationPlan {
    let begin: TimeInterval
    let width: CGFloat
    let duration: TimeInterval
    let normalizedTimes: [Double]
    let progress: [Double]
    let elapsedP50: TimeInterval
    var end: TimeInterval { begin + duration }
    var p50: TimeInterval { begin + elapsedP50 }
    var openingOrigin: TimeInterval { p50 - StudioPerformanceOpening.sourceP50FromEpoch }
    var grayAt: TimeInterval { openingOrigin + 47.0 / 60 }
    var valuesAt: TimeInterval { grayAt + 43.0 / 60 }
    var panelAt: TimeInterval { valuesAt + 1.0 / 60 }

    init?(begin: TimeInterval, width: CGFloat, curve: StudioMotionCurve) {
        let samples = curve.samples
        let tolerance = 0.000001
        guard begin.isFinite, width.isFinite, width > 0,
              curve.duration.isFinite, curve.duration > 0, samples.count >= 2,
              let first = samples.first, let last = samples.last,
              abs(first.time) <= tolerance, abs(last.time - curve.duration) <= tolerance,
              abs(first.progress) <= tolerance, abs(last.progress - 1) <= tolerance,
              samples.allSatisfy({ $0.time.isFinite && $0.progress.isFinite &&
                  $0.time >= 0 && $0.time <= curve.duration && $0.progress >= 0 && $0.progress <= 1 }),
              zip(samples, samples.dropFirst()).allSatisfy({ $0.0.time < $0.1.time && $0.0.progress <= $0.1.progress }),
              let upper = samples.firstIndex(where: { $0.progress >= 0.5 }), upper > 0 else { return nil }
        let a = samples[upper - 1], b = samples[upper]
        let crossing = a.time + (b.time - a.time) * (0.5 - a.progress) / (b.progress - a.progress)
        self.begin = begin
        self.width = width
        duration = curve.duration
        normalizedTimes = samples.enumerated().map { index, value in
            index == 0 ? 0 : (index == samples.count - 1 ? 1 : value.time / curve.duration)
        }
        progress = samples.enumerated().map { index, value in
            index == 0 ? 0 : (index == samples.count - 1 ? 1 : value.progress)
        }
        elapsedP50 = crossing
    }
}

/// Navigation is presentation-only. Main/page translation, dimming and their
/// corners share one CA beginTime; no SwiftUI animation drives this route.
@MainActor final class StudioPerformanceNavigationCoordinator {
    private enum Phase { case idle, waitingPush, pushing, shown, waitingPop, popping }
    private static let transformKey = "studio.performance.navigation.transform"
    private static let dimKey = "studio.performance.navigation.dim"
    private static let cornerKey = "studio.performance.navigation.corner"
    private weak var main: UIView?
    private weak var dim: CALayer?
    private weak var page: UIView?
    private weak var opening: StudioPerformanceOpening?
    private var token: StudioPerformanceOpening.Token?
    private var phase: Phase = .idle
    private var width: CGFloat = 440
    private var curve = StudioMotionCurve(duration: 0, samples: [])
    private var plan: StudioPerformanceNavigationPlan?
    private var onSettled: (() -> Void)?
    private var popCompletion: (() -> Void)?
    private var link: CADisplayLink?
    private var displayTarget: StudioPerformanceNavigationDisplayTarget?

    func requestPush(opening: StudioPerformanceOpening, token: StudioPerformanceOpening.Token,
                     width: CGFloat, curve: StudioMotionCurve, onSettled: (() -> Void)?) {
        freezeNavigation()
        stopLink()
        self.opening = opening
        self.token = token
        self.width = width
        self.curve = curve
        self.onSettled = onSettled
        popCompletion = nil
        plan = nil
        phase = .waitingPush
        // The incoming destination registers separately. An old destination
        // retained during its outgoing SwiftUI teardown cannot start this one.
        page = nil
        setModel(main?.layer, x: 0)
        setModelOpacity(dim, value: 0)
        setMainAvailable(false)
        resume()
    }

    func pop(curve: StudioMotionCurve, completion: @escaping () -> Void) {
        onSettled = nil
        // Opening.cancel() intentionally precedes this call. Navigation uses
        // its own phase/token, never the cancelled opening snapshot.
        guard phase != .idle, let main, let page,
              main.window != nil, page.window != nil else {
            restoreMain()
            phase = .idle
            plan = nil
            popCompletion = nil
            completion()
            return
        }
        freezeNavigation()
        stopLink()
        self.curve = curve
        popCompletion = completion
        plan = nil
        phase = .waitingPop
        page.isUserInteractionEnabled = false
        resume()
    }

    func registerMain(_ view: UIView, dimLayer: CALayer) {
        if main !== view {
            main = view
            dim = dimLayer
            setModel(view.layer, x: phase == .shown ? -0.3 * width : 0)
            setModelOpacity(dimLayer, value: phase == .shown ? 0.1 : 0)
        }
        setMainAvailable(phase == .idle)
        resume()
    }

    func unregisterMain(_ view: UIView) {
        guard main === view else { return }
        main = nil
        dim = nil
    }

    func registerIncoming(_ view: UIView, token request: StudioPerformanceOpening.Token) {
        guard token == request else { return }
        if page !== view {
            page = view
            // Set this before the first window commit. The full white page
            // must never flash at its resting position while awaiting layout.
            setModel(view.layer, x: phase == .shown ? 0 : width)
            view.isUserInteractionEnabled = phase == .shown
        }
        resume()
    }

    func unregisterIncoming(_ view: UIView, token request: StudioPerformanceOpening.Token) {
        guard token == request, page === view else { return }
        if phase != .idle {
            restoreMain()
            phase = .idle
            plan = nil
            onSettled = nil
            popCompletion = nil
        }
        page = nil
    }

    func didLayout() { resume() }

    func hasStartedPush(for request: StudioPerformanceOpening.Token) -> Bool {
        token == request && (phase == .pushing || phase == .shown)
    }

    func hasSettledPush(for request: StudioPerformanceOpening.Token) -> Bool {
        token == request && phase == .shown
    }

    private func resume() {
        guard link == nil, phase == .waitingPush || phase == .waitingPop || phase == .pushing || phase == .popping else { return }
        let target = StudioPerformanceNavigationDisplayTarget(owner: self)
        let link = CADisplayLink(target: target, selector: #selector(StudioPerformanceNavigationDisplayTarget.tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 60, preferred: 60)
        self.link = link
        displayTarget = target
        link.add(to: .main, forMode: .common)
    }

    fileprivate func tick(_ link: CADisplayLink) {
        switch phase {
        case .waitingPush, .waitingPop:
            guard let main, let page, main.window != nil, page.window != nil,
                  main.bounds.width > 0, main.bounds.height > 0,
                  page.bounds.width > 0, page.bounds.height > 0 else { return }
            let begin = link.targetTimestamp + max(1.0 / 240, link.targetTimestamp - link.timestamp)
            guard let next = StudioPerformanceNavigationPlan(begin: begin, width: width, curve: curve) else {
                finishImmediately()
                return
            }
            plan = next
            let pushing = phase == .waitingPush
            phase = pushing ? .pushing : .popping
            setMainAvailable(false)
            install(next, pushing: pushing)
            if pushing, let opening, let token {
                _ = opening.anchorPresentedNavigation(token, atP50: next.p50)
                StudioMotionProbe.mark("perf.navigation.common.begin=\(next.begin),p50=\(next.p50),end=\(next.end)")
            }
        case .pushing, .popping:
            guard let plan, link.timestamp + 0.000001 >= plan.end else { return }
            if phase == .pushing {
                phase = .shown
                page?.isUserInteractionEnabled = true
                stopLink()
                let callback = onSettled
                onSettled = nil
                StudioMotionProbe.mark("perf.navigation.common.settled")
                callback?()
            } else { finishPop() }
        case .idle, .shown: stopLink()
        }
    }

    private func install(_ plan: StudioPerformanceNavigationPlan, pushing: Bool) {
        guard let main, let page, let dim else { return }
        let mainFrom = main.layer.transform.m41
        let pageFrom = page.layer.transform.m41
        let dimFrom = dim.opacity
        let mainTo: CGFloat = pushing ? -0.3 * width : 0
        let pageTo: CGFloat = pushing ? 0 : width
        let dimTo: Float = pushing ? 0.1 : 0
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        animateTranslation(main.layer, from: mainFrom, to: mainTo, plan: plan)
        animateTranslation(page.layer, from: pageFrom, to: pageTo, plan: plan)
        let shade = CAKeyframeAnimation(keyPath: "opacity")
        shade.values = plan.progress.map { NSNumber(value: Double(dimFrom) + Double(dimTo - dimFrom) * $0) }
        prepare(shade, layer: dim, plan: plan)
        dim.opacity = dimTo
        dim.add(shade, forKey: Self.dimKey)
        for layer in [main.layer, page.layer] {
            layer.masksToBounds = true
            layer.cornerCurve = .continuous
            layer.cornerRadius = 0
            let corners = CABasicAnimation(keyPath: "cornerRadius")
            corners.fromValue = width >= 440 ? 187.0 / 3 : 160.0 / 3
            corners.toValue = width >= 440 ? 187.0 / 3 : 160.0 / 3
            corners.beginTime = layer.convertTime(plan.begin, from: nil)
            corners.duration = layer.convertTime(plan.end, from: nil) - corners.beginTime
            corners.fillMode = .backwards
            corners.isRemovedOnCompletion = true
            layer.add(corners, forKey: Self.cornerKey)
        }
        CATransaction.commit()
    }

    private func animateTranslation(_ layer: CALayer, from: CGFloat, to: CGFloat,
                                    plan: StudioPerformanceNavigationPlan) {
        let animation = CAKeyframeAnimation(keyPath: "transform")
        animation.values = plan.progress.map {
            NSValue(caTransform3D: CATransform3DMakeTranslation(from + (to - from) * $0, 0, 0))
        }
        prepare(animation, layer: layer, plan: plan)
        layer.transform = CATransform3DMakeTranslation(to, 0, 0)
        layer.add(animation, forKey: Self.transformKey)
    }

    private func prepare(_ animation: CAKeyframeAnimation, layer: CALayer,
                         plan: StudioPerformanceNavigationPlan) {
        animation.keyTimes = plan.normalizedTimes.map { NSNumber(value: $0) }
        animation.calculationMode = .linear
        animation.timingFunction = CAMediaTimingFunction(name: .linear)
        animation.beginTime = layer.convertTime(plan.begin, from: nil)
        animation.duration = layer.convertTime(plan.end, from: nil) - animation.beginTime
        animation.fillMode = .backwards
        animation.isRemovedOnCompletion = true
    }

    private func freezeNavigation() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for view in [main, page].compactMap({ $0 }) {
            let layer = view.layer
            layer.transform = layer.presentation()?.transform ?? layer.transform
            layer.cornerRadius = layer.presentation()?.cornerRadius ?? layer.cornerRadius
            layer.removeAnimation(forKey: Self.transformKey)
            layer.removeAnimation(forKey: Self.cornerKey)
        }
        if let dim {
            dim.opacity = dim.presentation()?.opacity ?? dim.opacity
            dim.removeAnimation(forKey: Self.dimKey)
        }
        CATransaction.commit()
    }

    private func finishImmediately() {
        if phase == .waitingPush {
            setModel(main?.layer, x: -0.3 * width)
            setModel(page?.layer, x: 0)
            setModelOpacity(dim, value: 0.1)
            if let opening, let token { _ = opening.anchorPresentedNavigation(token, atP50: CACurrentMediaTime()) }
            phase = .shown
            page?.isUserInteractionEnabled = true
            stopLink()
            let callback = onSettled
            onSettled = nil
            callback?()
        } else { finishPop() }
    }

    private func finishPop() {
        restoreMain()
        setModel(page?.layer, x: width)
        phase = .idle
        plan = nil
        stopLink()
        let completion = popCompletion
        popCompletion = nil
        onSettled = nil
        completion?()
        page = nil
    }

    private func restoreMain() {
        freezeNavigation()
        stopLink()
        setModel(main?.layer, x: 0)
        setModelOpacity(dim, value: 0)
        main?.layer.cornerRadius = 0
        setMainAvailable(true)
    }

    private func setMainAvailable(_ available: Bool) {
        main?.isUserInteractionEnabled = available
        main?.accessibilityElementsHidden = !available
    }

    private func setModel(_ layer: CALayer?, x: CGFloat) {
        guard let layer else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.transform = CATransform3DMakeTranslation(x, 0, 0)
        CATransaction.commit()
    }

    private func setModelOpacity(_ layer: CALayer?, value: Float) {
        guard let layer else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.opacity = value
        CATransaction.commit()
    }

    private func stopLink() {
        link?.invalidate()
        link = nil
        displayTarget = nil
    }
}

@MainActor private final class StudioPerformanceNavigationDisplayTarget: NSObject {
    private weak var owner: StudioPerformanceNavigationCoordinator?
    init(owner: StudioPerformanceNavigationCoordinator) { self.owner = owner }
    @objc func tick(_ link: CADisplayLink) {
        guard let owner else { link.invalidate(); return }
        owner.tick(link)
    }
}

/// This wrapper stays mounted while routes change, preserving dashboard scroll
/// position and SwiftUI state. Its transparent shade belongs to the CA clock.
struct StudioPerformanceMainSurface<Content: View>: UIViewControllerRepresentable {
    let navigation: StudioPerformanceNavigationCoordinator
    @ViewBuilder var content: () -> Content

    func makeUIViewController(context: Context) -> StudioPerformanceMainSurfaceHost {
        StudioPerformanceMainSurfaceHost(content: hosted(context), navigation: navigation)
    }

    func updateUIViewController(_ view: StudioPerformanceMainSurfaceHost, context: Context) {
        view.setContent(hosted(context))
    }

    static func dismantleUIViewController(_ view: StudioPerformanceMainSurfaceHost, coordinator: ()) {
        view.navigation.unregisterMain(view.navigationSurface)
    }

    private func hosted(_ context: Context) -> AnyView {
        AnyView(content().environment(\.self, context.environment).environment(\.colorScheme, .light))
    }
}

@MainActor final class StudioPerformanceMainSurfaceHost: UIViewController {
    let navigation: StudioPerformanceNavigationCoordinator
    private let hosting: UIHostingController<AnyView>
    private let shade = UIView()
    let navigationSurface = UIView()

    init(content: AnyView, navigation: StudioPerformanceNavigationCoordinator) {
        hosting = UIHostingController(rootView: content)
        self.navigation = navigation
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        navigationSurface.backgroundColor = .clear
        view.addSubview(navigationSurface)
        hosting.safeAreaRegions = []
        hosting.view.backgroundColor = .clear
        addChild(hosting)
        navigationSurface.addSubview(hosting.view)
        hosting.didMove(toParent: self)
        shade.backgroundColor = .black
        shade.layer.opacity = 0
        shade.isUserInteractionEnabled = false
        shade.accessibilityElementsHidden = true
        navigationSurface.addSubview(shade)
        navigation.registerMain(navigationSurface, dimLayer: shade.layer)
    }

    func setContent(_ content: AnyView) { hosting.rootView = content }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // The parent layer translates independently. Never feed its transformed
        // frame back into layout or move the stored ScrollView between hosts.
        navigationSurface.bounds = CGRect(origin: .zero, size: view.bounds.size)
        navigationSurface.center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        for child in [hosting.view!, shade] {
            child.bounds = CGRect(origin: .zero, size: view.bounds.size)
            child.center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        }
        hosting.view.layoutIfNeeded()
        navigation.didLayout()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        navigation.didLayout()
    }
}
