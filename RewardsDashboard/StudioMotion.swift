import SwiftUI
import UIKit
import QuartzCore

/// Opt-in profiling for the native replay. No diagnostics appear in the app UI.
@MainActor enum StudioMotionProbe {
    private static let enabled = ProcessInfo.processInfo.arguments.contains("-studio-motion-probe")
    static var isEnabled: Bool { enabled }
    private static let origin = ProcessInfo.processInfo.systemUptime
    private static var events: [[String: Any]] = []
    private static var measures: [String: (count: Int, total: Double, maximum: Double)] = [:]
    private static var presentationSamples: [[String: Any]] = []

    static func mark(_ name: String) {
        guard enabled else { return }
        let start = origin
        // Client-frame probes retain both staging and commit evidence.
        if events.count < 4096 {
            events.append(["event": name, "elapsed": ProcessInfo.processInfo.systemUptime - start])
        }
    }

    static func measure<T>(_ name: String, _ operation: () -> T) -> T {
        guard enabled else { return operation() }
        let start = ProcessInfo.processInfo.systemUptime
        let result = operation()
        let duration = ProcessInfo.processInfo.systemUptime - start
        let old = measures[name] ?? (0, 0, 0)
        measures[name] = (old.count + 1, old.total + duration, max(old.maximum, duration))
        return result
    }

    static func sampleOpacity(timestamp: Double, opacity: Float, generation: Int) {
        guard enabled, presentationSamples.count < 1024 else { return }
        presentationSamples.append(["timestamp": timestamp, "opacity": Double(opacity), "generation": generation])
    }

    static func flushAfterReplay() {
        guard enabled else { return }
        Task { @MainActor in
            try? await StudioMotion.pause(2)
            let metrics = measures.mapValues { ["count": Double($0.count), "total_seconds": $0.total, "max_seconds": $0.maximum] }
            let report: [String: Any] = ["origin_uptime": origin, "events": events, "measurements": metrics,
                                         "presentation_opacity_samples": presentationSamples]
            guard let data = try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]) else { return }
            try? data.write(to: URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("studio-motion-probe.json"), options: .atomic)
        }
    }
}

private struct StudioMovingChromeKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var studioMovingChrome: Bool {
        get { self[StudioMovingChromeKey.self] }
        set { self[StudioMovingChromeKey.self] = newValue }
    }
}

/// Time/displacement samples measured from the supplied recordings. The curve
/// is interpolated in time, rather than approximated with an unrelated spring.
struct StudioMotionSample: Codable, Hashable, Sendable {
    let time: Double
    let progress: Double
}

struct StudioMotionCurve: Codable, Hashable, Sendable {
    let duration: Double
    let samples: [StudioMotionSample]

    func progress(at time: Double) -> Double {
        guard time > 0, duration > 0 else { return 0 }
        guard time < duration else { return 1 }
        guard let upper = samples.firstIndex(where: { $0.time >= time }) else { return 1 }
        guard upper > 0 else { return samples[upper].progress }
        let a = samples[upper - 1], b = samples[upper]
        let fraction = (time - a.time) / max(0.000001, b.time - a.time)
        return a.progress + (b.progress - a.progress) * fraction
    }
}

private struct StudioRecordedAnimation: CustomAnimation {
    let curve: StudioMotionCurve

    func animate<V: VectorArithmetic>(value: V, time: TimeInterval, context: inout AnimationContext<V>) -> V? {
        guard time < curve.duration else { return nil }
        var result = value
        result.scale(by: curve.progress(at: time))
        return result
    }
}

enum StudioMotion {
    private static let curves: [String: StudioMotionCurve] = {
        guard let data = NSDataAsset(name: "Studio-MotionCurves")?.data,
              let decoded = try? JSONDecoder().decode([String: StudioMotionCurve].self, from: data) else { return [:] }
        return decoded
    }()

    static func curve(_ name: String) -> StudioMotionCurve {
        // A missing recording curve is immediate, never a guessed spring.
        curves[name] ?? StudioMotionCurve(duration: 0, samples: [])
    }
    static func animation(_ name: String) -> Animation {
        Animation(StudioRecordedAnimation(curve: curve(name)))
    }
    static var pagePush: Animation { animation("page-push") }
    static var pagePop: Animation { animation("page-pop") }
    static var sheetRise: Animation { animation("sheet-rise") }
    static var sheetFall: Animation { animation("sheet-fall") }
    static var tutorialRise: Animation { animation("tutorial-rise") }
    static var tutorialFall: Animation { animation("tutorial-fall") }
    static var tutorialPage: Animation { animation("tutorial-page") }
    static var cover: AnyTransition {
        .modifier(active: StudioPageDisplacement(progress: 0), identity: StudioPageDisplacement(progress: 1))
    }
    static var bottom: AnyTransition {
        .asymmetric(insertion: .move(edge: .bottom).animation(sheetRise),
                    removal: .move(edge: .bottom).animation(sheetFall)
                        .combined(with: .opacity.animation(animation("sheet-dim-out"))))
    }
    static var dimmer: AnyTransition {
        .asymmetric(insertion: .opacity.animation(animation("sheet-dim-in")),
                    removal: .opacity.animation(animation("sheet-dim-out")))
    }

    static func pause(_ seconds: Double) async throws {
        try await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000))
    }
}

private struct StudioPageDisplacement: AnimatableModifier {
    @Environment(\.dashboardViewport) private var viewport
    var progress: CGFloat
    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }
    func body(content: Content) -> some View {
        content
            .clipShape(RoundedRectangle(cornerRadius: progress < 0.999999 ? viewport.pageCornerRadius : 0, style: .continuous))
            .offset(x: viewport.canvasWidth * (1 - progress))
    }
}

struct StudioBottomPresenter<Content: View>: View {
    @Environment(\.dashboardViewport) private var viewport
    var presented: Bool
    var height: CGFloat
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            if presented { content().frame(width: viewport.canvasWidth, height: viewport.sheetHeight(height)).transition(StudioMotion.bottom) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(presented)
    }
}

/// Only the small two-dot widgets are sprites. Each native variant keeps its
/// observed palette, compositing and timing; pages and controls remain native.
enum StudioLoaderStyle: Hashable {
    case recordedWhite, recordedF5, recordedHome, documentSDK, verification

    fileprivate var asset: String {
        switch self {
        case .recordedWhite: "Studio-LoadingCycle"
        case .recordedF5: "Studio-LoadingCycleF5"
        case .recordedHome: "Studio-LoadingCycleHome"
        case .documentSDK: "Studio-DocumentSDKLoading"
        case .verification: "Studio-VerificationLoading"
        }
    }
    fileprivate var frameCount: Int {
        switch self {
        case .recordedWhite: 54
        case .recordedF5: 40
        case .recordedHome: 61
        case .documentSDK: 32
        case .verification: 192
        }
    }
    fileprivate var repeats: Bool { self == .recordedWhite }
}

struct StudioLoader: View {
    var phaseOffset: Double = 0
    var style: StudioLoaderStyle = .recordedWhite
    var openingClock: StudioPerformanceOpening? = nil
    var openingToken: StudioPerformanceOpening.Token? = nil
    @State private var started = Date()
    fileprivate static let spriteFrames: [StudioLoaderStyle: [UIImage]] = {
        let styles: [StudioLoaderStyle] = [.recordedWhite, .recordedF5, .recordedHome, .documentSDK, .verification]
        return Dictionary(uniqueKeysWithValues: styles.map { style in
            guard let atlas = UIImage(named: style.asset)?.cgImage else { return (style, []) }
            let columns = max(1, atlas.width / 96)
            let frames = (0..<style.frameCount).compactMap { index in
                atlas.cropping(to: CGRect(x: (index % columns) * 96, y: (index / columns) * 64, width: 96, height: 64))
                    .map { UIImage(cgImage: $0, scale: 3, orientation: .up) }
            }
            return (style, frames)
        })
    }()
    private var sampleTime: Double? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-studio-loader-phase"), args.indices.contains(i + 1) else { return nil }
        return Double(args[i + 1])
    }
    var body: some View {
        Group {
            if style == .recordedWhite, sampleTime == nil,
               let openingClock, let openingToken {
                StudioPerformanceLoaderSprite(opening: openingClock, token: openingToken,
                                              phaseOffset: phaseOffset)
            } else { legacyFrames }
        }
        .frame(width: 32, height: 64.0 / 3.0)
        .accessibilityLabel("Chargement")
        .accessibilityIdentifier("studioLoadingIndicator")
        .allowsHitTesting(false)
    }

    private var legacyFrames: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: sampleTime != nil)) { context in
            let time = sampleTime ?? max(0, context.date.timeIntervalSince(started) + phaseOffset)
            let tick = Int(max(0, time) * 60)
            // Only the web loader has a complete, measured repeat period.
            // Shorter native sequences hold their last source frame until the
            // corresponding resource phase changes.
            let frame = style.repeats ? tick % style.frameCount : min(style.frameCount - 1, tick)
            let frames = Self.spriteFrames[style] ?? []
            if frames.indices.contains(frame) {
                Image(uiImage: frames[frame]).resizable().interpolation(.none)
                    .frame(width: 32, height: 64.0 / 3.0)
            }
        }
    }
}

/// Only the native Performance white loader uses this render-server sprite.
/// Its recorded pixels keep advancing while SwiftUI lays out the real chart.
private struct StudioPerformanceLoaderSprite: UIViewRepresentable {
    let opening: StudioPerformanceOpening
    let token: StudioPerformanceOpening.Token
    let phaseOffset: Double

    func makeUIView(context: Context) -> StudioPerformanceLoaderSpriteHost {
        let view = StudioPerformanceLoaderSpriteHost(frame: .zero)
        view.configure(opening: opening, token: token, phaseOffset: phaseOffset)
        return view
    }

    func updateUIView(_ view: StudioPerformanceLoaderSpriteHost, context: Context) {
        view.configure(opening: opening, token: token, phaseOffset: phaseOffset)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: StudioPerformanceLoaderSpriteHost,
                     context: Context) -> CGSize? {
        CGSize(width: 32, height: 64.0 / 3.0)
    }

    static func dismantleUIView(_ view: StudioPerformanceLoaderSpriteHost, coordinator: ()) {
        view.tearDown()
    }
}

@MainActor private final class StudioPerformanceLoaderSpriteHost: UIView {
    private static let animationKey = "studio.performance.opening.loader.contents"
    private weak var opening: StudioPerformanceOpening?
    private var token: StudioPerformanceOpening.Token?
    private var phaseOffset = 0.0
    private var installed = false
    private var disposed = false
    private var displayLink: CADisplayLink?
    private var displayTarget: StudioPerformanceLoaderDisplayTarget?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        isUserInteractionEnabled = false
        contentScaleFactor = 3
        layer.contentsScale = 3
        layer.contentsGravity = .resize
        layer.minificationFilter = .nearest
        layer.magnificationFilter = .nearest
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(opening: StudioPerformanceOpening, token: StudioPerformanceOpening.Token,
                   phaseOffset: Double) {
        guard !disposed else { return }
        let offset = phaseOffset.isFinite ? phaseOffset : 0
        let changed = self.opening !== opening || self.token != token || self.phaseOffset != offset
        if changed {
            stopWaiting()
            layer.removeAnimation(forKey: Self.animationKey)
            self.opening = opening
            self.token = token
            self.phaseOffset = offset
            installed = false
            let frames = StudioLoader.spriteFrames[.recordedWhite] ?? []
            let frame = Int((max(0, offset) * 60).truncatingRemainder(dividingBy: Double(max(1, frames.count))))
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.contents = frames.indices.contains(frame) ? frames[frame].cgImage : nil
            CATransaction.commit()
        }
        installOrWait()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { stopWaiting() }
        else { installOrWait() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        installOrWait()
    }

    private func installOrWait() {
        guard !disposed, !installed, window != nil, let opening, let token else { return }
        guard opening.effectiveOrigin(for: token) != nil else { stopWaiting(); return }
        // effectiveOrigin has a request-time fallback. Wait for the actual
        // common CA navigation epoch rather than starting a second phase here.
        if opening.presentedNavigationAnchor != nil, let origin = opening.effectiveOrigin(for: token) {
            let frames = (StudioLoader.spriteFrames[.recordedWhite] ?? []).compactMap(\.cgImage)
            guard frames.count == StudioLoaderStyle.recordedWhite.frameCount else { stopWaiting(); return }
            let epoch = origin - phaseOffset
            let duration = Double(frames.count) / 60
            let begin = layer.convertTime(epoch, from: nil)
            let localDuration = layer.convertTime(epoch + duration, from: nil) - begin
            guard begin.isFinite, localDuration.isFinite, localDuration > 0 else { stopWaiting(); return }
            let animation = CAKeyframeAnimation(keyPath: "contents")
            animation.values = frames
            // Discrete animation needs one segment-end time after the final
            // image, so all54 source frames occupy exactly1/60second each.
            animation.keyTimes = (0...frames.count).map { NSNumber(value: Double($0) / Double(frames.count)) }
            animation.calculationMode = .discrete
            animation.timingFunction = CAMediaTimingFunction(name: .linear)
            animation.beginTime = begin
            animation.duration = localDuration
            animation.repeatCount = .infinity
            animation.fillMode = .backwards
            animation.isRemovedOnCompletion = false
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.add(animation, forKey: Self.animationKey)
            CATransaction.commit()
            installed = true
            stopWaiting()
            StudioMotionProbe.mark("perf.loader.contents.epoch=\(epoch),duration=\(duration),frames=\(frames.count)")
            return
        }
        guard displayLink == nil else { return }
        let target = StudioPerformanceLoaderDisplayTarget(owner: self)
        let link = CADisplayLink(target: target, selector: #selector(StudioPerformanceLoaderDisplayTarget.tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 60, preferred: 60)
        displayTarget = target
        displayLink = link
        link.add(to: .main, forMode: .common)
    }

    fileprivate func tick() { installOrWait() }

    private func stopWaiting() {
        displayLink?.invalidate()
        displayLink = nil
        displayTarget = nil
    }

    func tearDown() {
        disposed = true
        stopWaiting()
        layer.removeAnimation(forKey: Self.animationKey)
        opening = nil
    }
}

@MainActor private final class StudioPerformanceLoaderDisplayTarget: NSObject {
    private weak var owner: StudioPerformanceLoaderSpriteHost?
    init(owner: StudioPerformanceLoaderSpriteHost) { self.owner = owner }
    @objc func tick(_ link: CADisplayLink) {
        guard let owner else { link.invalidate(); return }
        owner.tick()
    }
}

struct StudioLoadingScreen: View {
    @Environment(\.dashboardViewport) private var viewport
    /// nil means the white, pre-navigation phase visible in the recordings.
    var title: String? = nil
    var time = "13:56"
    var battery = 81
    var background: Color = .white
    var centerY: CGFloat? = nil
    var phaseOffset: Double = 0
    var loaderStyle: StudioLoaderStyle? = nil
    var openingClock: StudioPerformanceOpening? = nil
    var openingToken: StudioPerformanceOpening.Token? = nil
    var back: (() -> Void)? = nil

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                background
                StudioStatusBar(time: time, battery: battery).frame(width: viewport.canvasWidth)
                if let title {
                    if let back {
                        Button(action: back) {
                            DashboardChevron().stroke(.black, lineWidth: 2)
                                .frame(width: 8, height: 15).frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain).position(x: 22, y: 69 + viewport.topAdjustment)
                            .accessibilityLabel("Retour").accessibilityIdentifier("studioBack")
                    }
                    Text(title).font(StudioFont.bold(17)).lineLimit(1)
                        .frame(width: 310, height: 44).position(x: viewport.centerX, y: 66 + viewport.topAdjustment)
                }
                StudioLoader(phaseOffset: phaseOffset, style: loaderStyle ?? (background == StudioPalette.background ? .recordedF5 : .recordedWhite),
                             openingClock: openingClock, openingToken: openingToken)
                    .id(loaderStyle ?? (background == StudioPalette.background ? .recordedF5 : .recordedWhite))
                    .position(x: viewport.centerX, y: centerY ?? (geometry.size.height + (title == nil ? 0 : 91 + viewport.topAdjustment)) / 2)
            }.frame(width: viewport.canvasWidth, height: geometry.size.height)
        }.accessibilityIdentifier("studioLoadingScreen")
    }
}
