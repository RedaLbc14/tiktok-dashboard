import QuartzCore

/// Absolute render-server switches for already-mounted opening surfaces.
/// Times use CACurrentMediaTime's global clock, not a display-link callback.
enum StudioPerformanceOpacitySchedule {
    private static let animationKey = "studio.performance.opening.opacity.schedule"
    private static let hold: CFTimeInterval = 1.0 / 60.0

    static func hide(layer: CALayer, at deadline: CFTimeInterval) {
        schedule(layer: layer, changes: [(deadline, 0)])
    }

    /// Warm under white/gray, suppress inspection for the first values frame,
    /// then expose the prepared selected Canvas or tooltip without rerooting.
    static func inspection(layer: CALayer, valuesAt: CFTimeInterval,
                           panelAt: CFTimeInterval) {
        guard panelAt > valuesAt else { return }
        schedule(layer: layer, changes: [(valuesAt, 0), (panelAt, 1)])
    }

    static func normalChart(layer: CALayer, panelAt: CFTimeInterval) {
        hide(layer: layer, at: panelAt)
    }

    /// A manual press/pop keeps the presented opacity and removes only this
    /// opening schedule. Tooltip-position/fetch/other animations remain intact.
    static func freeze(layer: CALayer) {
        let presented = layer.presentation()?.opacity ?? layer.opacity
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.opacity = presented
        layer.removeAnimation(forKey: animationKey)
        CATransaction.commit()
    }

    private static func schedule(layer: CALayer, changes: [(CFTimeInterval, Float)]) {
        guard let first = changes.first, let last = changes.last,
              changes.allSatisfy({ $0.0.isFinite }),
              zip(changes, changes.dropFirst()).allSatisfy({ $0.0.0 < $0.1.0 }) else { return }
        // Each discrete value occupies an actual interval. N values require
        // N+1 key times, including the final segment's end; a key at1 alone
        // must not be mistaken for a zero-length terminal segment.
        let begin = layer.convertTime(first.0 - hold, from: nil)
        let end = layer.convertTime(last.0 + hold, from: nil)
        let duration = end - begin
        guard begin.isFinite, duration.isFinite, duration > 0 else { return }
        let keyTimes = [NSNumber(value: 0)] + changes.map {
            NSNumber(value: (layer.convertTime($0.0, from: nil) - begin) / duration)
        } + [NSNumber(value: 1)]
        let animation = CAKeyframeAnimation(keyPath: "opacity")
        animation.values = [NSNumber(value: Float(1))] + changes.map { NSNumber(value: $0.1) }
        animation.keyTimes = keyTimes
        animation.calculationMode = .discrete
        animation.timingFunction = CAMediaTimingFunction(name: .linear)
        animation.beginTime = begin
        animation.duration = duration
        animation.fillMode = .forwards
        animation.isRemovedOnCompletion = false
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // Before beginTime, forwards fill leaves the model value in charge.
        layer.opacity = 1
        layer.add(animation, forKey: animationKey)
        CATransaction.commit()
    }
}
