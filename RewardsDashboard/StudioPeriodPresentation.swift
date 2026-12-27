import SwiftUI
import UIKit
import QuartzCore

extension View {
    /// A displayed first fetch is timed by Core Animation composition, so a
    /// busy main actor cannot extend the recorded placeholder opacity.
    @ViewBuilder
    func studioFetchOpacity(_ motion: StudioPeriodMotion, during: Float,
                            after: Float = 1, enabled: Bool,
                            anchorsClock: Bool = false) -> some View {
        if enabled {
            StudioFetchPresentation(content: self, motion: motion, during: during,
                                    after: after, anchorsClock: anchorsClock)
        } else {
            opacity(motion.loading ? Double(during) : Double(after))
        }
    }
}

private struct StudioFetchPresentation<Content: View>: UIViewRepresentable {
    var content: Content
    @ObservedObject var motion: StudioPeriodMotion
    var during: Float
    var after: Float
    var anchorsClock: Bool

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> StudioFetchPresentationHost {
        let view = StudioFetchPresentationHost(content: hostedContent(context))
        view.setPresentedOpacity(after)
        return view
    }

    func updateUIView(_ view: StudioFetchPresentationHost, context: Context) {
        view.setContent(hostedContent(context))
        view.setPresentedOpacity(after)

        let coordinator = context.coordinator
        let generation = motion.generation
        if coordinator.generation != generation {
            coordinator.opacitySampler?.stop()
            coordinator.opacitySampler = nil
            coordinator.animationDelegate?.presentationInterrupted()
            view.layer.removeAnimation(forKey: Self.animationKey)
            coordinator.animationDelegate = nil
            coordinator.generation = generation
            coordinator.scheduled = false
        }

        // loading=false in the same generation may arrive before the render
        // server has finished its hold. Its model opacity is already final;
        // leave the presentation animation in charge until it removes itself.
        guard motion.loading, !coordinator.scheduled else { return }
        coordinator.scheduled = true

        let hold = CABasicAnimation(keyPath: "opacity")
        hold.fromValue = during
        hold.toValue = during
        hold.duration = 0.25
        hold.beginTime = 0
        hold.isRemovedOnCompletion = true
        if anchorsClock {
            motion.attachPresentation(generation: generation)
            let delegate = StudioFetchPresentationDelegate(motion: motion, generation: generation)
            coordinator.animationDelegate = delegate
            hold.delegate = delegate
        }
        view.layer.add(hold, forKey: Self.animationKey)
        if anchorsClock, ProcessInfo.processInfo.arguments.contains("-studio-motion-probe") {
            let sampler = StudioFetchOpacitySampler(view: view, generation: generation) { [weak coordinator] in
                guard coordinator?.generation == generation else { return }
                coordinator?.opacitySampler = nil
            }
            coordinator.opacitySampler = sampler
            sampler.start()
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: StudioFetchPresentationHost,
                     context: Context) -> CGSize? {
        uiView.fittingSize(width: proposal.width, height: proposal.height)
    }

    static func dismantleUIView(_ view: StudioFetchPresentationHost, coordinator: Coordinator) {
        coordinator.opacitySampler?.stop()
        coordinator.opacitySampler = nil
        coordinator.animationDelegate?.presentationInterrupted()
        view.layer.removeAnimation(forKey: animationKey)
        coordinator.animationDelegate = nil
    }

    private func hostedContent(_ context: Context) -> AnyView {
        // Text and HStack must inherit the same fonts, scale, layout direction
        // and locale as their former SwiftUI parent, including intrinsic width.
        AnyView(content.environment(\.self, context.environment)
            .environment(\.colorScheme, .light)
            .transaction { transaction in
                transaction.animation = nil
                transaction.disablesAnimations = true
            })
    }

    private static var animationKey: String { "studio.period.fetch.opacity" }

    final class Coordinator {
        var generation: Int?
        var scheduled = false
        var animationDelegate: StudioFetchPresentationDelegate?
        var opacitySampler: StudioFetchOpacitySampler?
    }
}

private final class StudioFetchPresentationHost: UIView {
    private let hosting: UIHostingController<AnyView>

    init(content: AnyView) {
        hosting = UIHostingController(rootView: content)
        super.init(frame: .zero)
        backgroundColor = .clear
        clipsToBounds = false
        isUserInteractionEnabled = false
        overrideUserInterfaceStyle = .light
        hosting.safeAreaRegions = []
        hosting.overrideUserInterfaceStyle = .light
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

    func setPresentedOpacity(_ opacity: Float) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.opacity = opacity
        CATransaction.commit()
    }

    func fittingSize(width: CGFloat?, height: CGFloat?) -> CGSize {
        hosting.sizeThatFits(in: CGSize(width: width ?? UIView.layoutFittingExpandedSize.width,
                                       height: height ?? UIView.layoutFittingExpandedSize.height))
    }

    override var intrinsicContentSize: CGSize {
        fittingSize(width: nil, height: nil)
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        fittingSize(width: size.width, height: size.height)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        hosting.view.frame = bounds
    }
}

@MainActor
private final class StudioFetchPresentationDelegate: NSObject, CAAnimationDelegate {
    private weak var motion: StudioPeriodMotion?
    private let generation: Int
    private var terminalEventDelivered = false

    init(motion: StudioPeriodMotion, generation: Int) {
        self.motion = motion
        self.generation = generation
    }

    nonisolated func animationDidStart(_ anim: CAAnimation) {
        Task { @MainActor [self] in
            guard let motion, motion.generation == generation else { return }
            motion.presentationDidStart(generation: self.generation)
        }
    }

    nonisolated func animationDidStop(_ anim: CAAnimation, finished flag: Bool) {
        Task { @MainActor [self] in
            deliverTerminalEvent(finished: flag)
        }
    }

    func presentationInterrupted() {
        // Teardown can occur inside a SwiftUI update. Retain the delegate until
        // delivery, but defer any observable model change to the main actor.
        Task { @MainActor [self] in
            deliverTerminalEvent(finished: false)
        }
    }

    private func deliverTerminalEvent(finished: Bool) {
        guard !terminalEventDelivered else { return }
        terminalEventDelivered = true
        guard let motion, motion.generation == generation else { return }
        if finished { motion.presentationDidFinish(generation: generation) }
        else { motion.presentationDidInterrupt(generation: generation) }
    }
}

/// Diagnostic-only reads of the render server's presentation opacity. A weak
/// display-link target avoids retaining the sampler through its own link.
@MainActor
private final class StudioFetchOpacitySampler {
    private weak var view: UIView?
    private let generation: Int
    private let finished: () -> Void
    private var displayLink: CADisplayLink?
    private var proxy: StudioFetchOpacityDisplayTarget?
    private var started: CFTimeInterval?
    private var stopped = false

    init(view: UIView, generation: Int, finished: @escaping () -> Void) {
        self.view = view
        self.generation = generation
        self.finished = finished
    }

    func start() {
        guard displayLink == nil, !stopped else { return }
        let target = StudioFetchOpacityDisplayTarget(owner: self)
        let link = CADisplayLink(target: target, selector: #selector(StudioFetchOpacityDisplayTarget.tick(_:)))
        proxy = target
        displayLink = link
        started = CACurrentMediaTime()
        link.add(to: .main, forMode: .common)
    }

    fileprivate func sample(_ link: CADisplayLink) {
        guard let view else { stop(); return }
        if let opacity = view.layer.presentation()?.opacity {
            StudioMotionProbe.sampleOpacity(timestamp: link.timestamp, opacity: opacity, generation: generation)
        }
        if let started, link.timestamp - started >= 0.6 { stop() }
    }

    func stop() {
        guard !stopped else { return }
        stopped = true
        displayLink?.invalidate()
        displayLink = nil
        proxy = nil
        finished()
    }
}

@MainActor
private final class StudioFetchOpacityDisplayTarget: NSObject {
    private weak var owner: StudioFetchOpacitySampler?

    init(owner: StudioFetchOpacitySampler) { self.owner = owner }

    @objc func tick(_ link: CADisplayLink) {
        guard let owner else { link.invalidate(); return }
        owner.sample(link)
    }
}
