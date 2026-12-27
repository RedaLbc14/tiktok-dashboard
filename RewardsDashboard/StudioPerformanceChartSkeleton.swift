import SwiftUI

/// Presentation colors measured during the first native17 Performance fetch.
/// The observed window is clamped; no unobserved pulse cycle is invented.
struct StudioPerformanceSkeletonStyle {
    let elapsed: TimeInterval
    static let legacy = Self(elapsed: -1)
    private static let samples: [(Double, Double, Double, Double)] = [
        (0.000000, 249, 249, 249),
        (0.016666, 249, 249, 249),
        (0.033333, 248, 248, 248),
        (0.050000, 248, 205, 188),
        (0.066666, 248, 205, 187),
        (0.083333, 248, 205, 187),
        (0.100000, 248, 205, 187),
        (0.116666, 248, 205, 187),
        (0.133333, 246, 205, 187),
        (0.150000, 246, 204, 187),
        (0.166666, 246, 204, 187),
        (0.183333, 246, 204, 187),
        (0.200000, 246, 204, 187),
        (0.216666, 246, 204, 187),
        (0.233333, 245, 204, 187),
        (0.250000, 245, 204, 187),
        (0.266666, 245, 203, 187),
        (0.283333, 245, 203, 187),
        (0.300000, 245, 203, 187),
        (0.316666, 245, 203, 187),
        (0.333333, 245, 203, 187),
        (0.350000, 245, 203, 186),
        (0.366666, 245, 203, 186),
        (0.383333, 245, 203, 186),
        (0.400000, 245, 202, 186),
        (0.416666, 245, 202, 186),
        (0.433333, 244, 202, 186),
        (0.450000, 244, 202, 186),
        (0.466666, 244, 202, 186),
        (0.483333, 244, 202, 185),
        (0.500000, 244, 202, 185),
        (0.516666, 244, 201, 185),
        (0.533333, 244, 201, 185),
        (0.550000, 243, 201, 185),
        (0.566666, 243, 201, 185),
        (0.583333, 243, 201, 185),
        (0.600000, 243, 201, 185),
        (0.616666, 243, 201, 184),
        (0.633333, 243, 201, 184),
        (0.650000, 242, 199, 184),
        (0.666666, 242, 199, 184),
        (0.683333, 242, 199, 184),
        (0.700000, 242, 199, 184),
    ]
    private func component(_ channel: Int) -> Double {
        guard elapsed >= 0 else { return channel == 1 ? 247 : (channel == 2 ? 221 : 187) }
        func value(_ s: (Double, Double, Double, Double)) -> Double { channel == 1 ? s.1 : (channel == 2 ? s.2 : s.3) }
        guard let upper = Self.samples.firstIndex(where: { $0.0 >= elapsed }) else { return value(Self.samples.last!) }
        guard upper > 0 else { return value(Self.samples[0]) }
        let a = Self.samples[upper - 1], b = Self.samples[upper]
        let t = (elapsed - a.0) / max(0.000001, b.0 - a.0)
        return value(a) + (value(b) - value(a)) * t
    }
    private func gray(_ channel: Int) -> Color {
        let value = component(channel) / 255
        return Color(red: value, green: value, blue: value)
    }
    var placeholder: Color { gray(1) }
    var grid: Color { gray(2) }
    var label: Color { gray(3) }
}

/// Pending axes are 0…3 and taller than the loaded chart. No monetary entries
/// or real bars are read or painted before the response becomes visible.
struct StudioPerformanceChartSkeleton: View {
    let style: StudioPerformanceSkeletonStyle
    let chartWidth: CGFloat
    var body: some View {
        Canvas { context, _ in
            let fill = CGRect(x: 0, y: 10.0 / 3, width: chartWidth, height: 182)
            context.fill(Path(roundedRect: fill, cornerRadius: 2), with: .color(style.placeholder))
            let rows: [CGFloat] = [29.5 / 3, 197.5 / 3, 368.5 / 3, 539.5 / 3]
            for index in rows.indices {
                let y = rows[index]
                context.draw(Text(String(3 - index)).font(DashboardStyle.font(11)).foregroundStyle(style.label),
                             at: CGPoint(x: 7, y: y), anchor: .trailing)
                var line = Path()
                line.move(to: CGPoint(x: 40.0 / 3, y: y))
                line.addLine(to: CGPoint(x: chartWidth, y: y))
                context.stroke(line, with: .color(style.grid),
                               style: StrokeStyle(lineWidth: 0.5, dash: index == 3 ? [] : [1.5, 1.5]))
            }
        }.frame(width: chartWidth, height: 186).accessibilityHidden(true)
    }
}
