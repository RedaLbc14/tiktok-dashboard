import SwiftUI

enum DashboardStyle {
    static let background = Color(hex: 0xF5F5F5)
    static let secondary = Color(hex: 0x858585)
    static let border = Color(hex: 0xE0E0E0)
    static let inactive = Color(hex: 0xF2F2F2)
    static let blue = Color(hex: 0x0075DC)
    static let cyan = Color(hex: 0x11CFE6)
    static let pink = Color(hex: 0xFE2C55)

    static func font(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        let face: String
        switch weight {
        case .bold, .heavy, .black: face = "Bold"
        case .semibold: face = "SemiBold"
        case .medium: face = "Medium"
        default: face = "Regular"
        }
        return .custom("TikTokSans16pt-\(face)", fixedSize: size)
    }

    static func money(_ value: Double) -> String { String(format: "€%.2f", value) }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 255) / 255,
                  green: Double((hex >> 8) & 255) / 255,
                  blue: Double(hex & 255) / 255, opacity: 1)
    }
}

struct DashboardChevron: Shape {
    var right = false
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: right ? 0 : rect.width, y: 0))
            path.addLine(to: CGPoint(x: right ? rect.width : 0, y: rect.midY))
            path.addLine(to: CGPoint(x: right ? 0 : rect.width, y: rect.height))
        }
    }
}

struct InformationIcon: View {
    @Environment(\.displayScale) private var displayScale
    var usesPaymentRing = false

    var body: some View {
        ZStack {
            if usesPaymentRing && displayScale == 3 {
                // Preserve the calibrated ring coverage on the white payment card.
                Color.clear.frame(width: 12, height: 12).overlay {
                    Image("PaymentInformationRing")
                        .renderingMode(.original)
                        .interpolation(.none)
                }
            } else {
                Circle().stroke(DashboardStyle.secondary, lineWidth: 1.2)
            }
            Text("i").font(.system(size: 10, weight: .semibold)).foregroundStyle(DashboardStyle.secondary).offset(y: -0.2)
        }.frame(width: 12, height: 12)
    }
}

extension View {
    func dashboardPosition(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat, alignment: Alignment = .leading) -> some View {
        frame(width: width, height: height, alignment: alignment).position(x: x + width / 2, y: y + height / 2)
    }
}

/// Map native safe areas into the measured 428-point design canvas once.
struct DashboardViewport: Equatable {
    let size: CGSize
    let scale: CGFloat
    let topInset: CGFloat
    let bottomInset: CGFloat

    init(size: CGSize, safeAreaInsets: EdgeInsets) {
        self.size = size
        scale = max(min(size.width / 428, 1), 0.001)
        // Keep native type and vertical metrics on wider phones. The measured
        // 17 Pro Max chrome ends at106pt; control glyphs clear the Island
        // while its optical spacer overlaps the empty part of the safe area.
        topInset = max(44, safeAreaInsets.top / scale - (size.width >= 440 ? 11 : 3))
        bottomInset = safeAreaInsets.bottom > 0 ? safeAreaInsets.bottom / scale : 34
    }
    var canvasWidth: CGFloat { max(428, size.width / scale) }
    var extraWidth: CGFloat { canvasWidth - 428 }
    var pageCornerRadius: CGFloat { canvasWidth >= 440 ? 187.0 / 3 : 160.0 / 3 }
    var cardWidth: CGFloat { canvasWidth - 24 }
    var chartWidth: CGFloat { canvasWidth - 56 }
    var calendarSheetHeight: CGFloat { max(676, (logicalHeight * 0.73).rounded()) }
    var centerX: CGFloat { canvasWidth / 2 }
    var cardCenterX: CGFloat { cardWidth / 2 }
    func trailing(_ x: CGFloat) -> CGFloat { x + extraWidth }
    var logicalHeight: CGFloat { size.height / scale }
    var topAdjustment: CGFloat { topInset - 44 }
    var bottomAdjustment: CGFloat { bottomInset - 34 }
    func sheetHeight(_ reference: CGFloat) -> CGFloat { max(0, reference + bottomAdjustment) }
    static let reference = DashboardViewport(size: CGSize(width: 428, height: 926),
        safeAreaInsets: EdgeInsets(top: 47, leading: 0, bottom: 34, trailing: 0))
}
private struct DashboardViewportKey: EnvironmentKey {
    static let defaultValue = DashboardViewport.reference
}
extension EnvironmentValues {
    var dashboardViewport: DashboardViewport {
        get { self[DashboardViewportKey.self] }
        set { self[DashboardViewportKey.self] = newValue }
    }
}
