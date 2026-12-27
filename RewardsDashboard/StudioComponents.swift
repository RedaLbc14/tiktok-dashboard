import SwiftUI

enum StudioFont {
    static func regular(_ size: CGFloat) -> Font { DashboardStyle.font(size) }
    static func medium(_ size: CGFloat) -> Font { DashboardStyle.font(size, weight: .medium) }
    static func semibold(_ size: CGFloat) -> Font { DashboardStyle.font(size, weight: .semibold) }
    static func bold(_ size: CGFloat) -> Font { DashboardStyle.font(size, weight: .bold) }
}

enum StudioPalette {
    static let background = DashboardStyle.background
    static let secondary = DashboardStyle.secondary
    static let border = DashboardStyle.border
    static let blue = DashboardStyle.blue
    static let cyan = DashboardStyle.cyan
    static let pink = DashboardStyle.pink
    static let inactive = DashboardStyle.inactive
}

/// Chrome measured from the iPhone screen recordings. The caller supplies the
/// 428-point canvas transform; each page therefore has exactly one scale.
struct StudioPage<Content: View>: View {
    @Environment(\.dashboardViewport) private var viewport
    let title: String
    let subtitle: String?
    let time: String
    let battery: Int
    let lightStatusBar: Bool
    let background: Color
    let navigationHeight: CGFloat
    let back: () -> Void
    let trailing: AnyView?
    private let content: Content

    init(title: String, subtitle: String? = nil, time: String = "13:56", battery: Int = 81, lightStatusBar: Bool = false,
         background: Color = .white, navigationHeight: CGFloat = 47,
         back: @escaping () -> Void, trailing: AnyView? = nil,
         @ViewBuilder content: () -> Content) {
        self.title = title
        self.subtitle = subtitle
        self.time = time
        self.battery = battery
        self.lightStatusBar = lightStatusBar
        self.background = background
        self.navigationHeight = navigationHeight
        self.back = back
        self.trailing = trailing
        self.content = content()
    }

    var body: some View {
        let navigationOffset = max(0, navigationHeight - 47) / 2
        VStack(spacing: 0) {
            StudioStatusBar(time: time, battery: battery, light: lightStatusBar).frame(width: viewport.canvasWidth)
            ZStack(alignment: .topLeading) {
                Button(action: back) {
                    DashboardChevron().stroke(.black, style: StrokeStyle(lineWidth: 2, lineCap: .square))
                        .frame(width: 8, height: 15)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .position(x: 22, y: navigationHeight == 47 ? 25 : 22 + navigationOffset)
                .accessibilityLabel("Retour")
                .accessibilityIdentifier("studioBack")
                if let subtitle {
                    Text(title).font(StudioFont.bold(16))
                        .lineLimit(1)
                        .frame(width: 310, alignment: .center)
                        .position(x: viewport.centerX, y: 18 + navigationOffset)
                    Text(subtitle).font(.custom("TikTokSans12pt-SemiBold", fixedSize: 11))
                        .foregroundStyle(Color(hex: 0x999999))
                        .lineLimit(1)
                        .frame(width: 310, alignment: .center)
                        .position(x: viewport.centerX, y: 35 + navigationOffset)
                } else {
                    Text(title).font(StudioFont.bold(17))
                        .lineLimit(1)
                        .frame(width: 310, alignment: .center)
                        .position(x: viewport.centerX, y: navigationHeight == 47 ? 25 : 22 + navigationOffset)
                }
                if let trailing { trailing.frame(width: 44, height: 44).position(x: viewport.trailing(400), y: navigationHeight == 47 ? 25 : 22 + navigationOffset) }
            }
            .frame(width: viewport.canvasWidth, height: navigationHeight)
            content.frame(width: viewport.canvasWidth, alignment: .topLeading)
                .frame(maxHeight: .infinity, alignment: .top)
        }
        .frame(width: viewport.canvasWidth)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(background)
        .foregroundStyle(.black)
    }
}

struct StudioStatusBar: View {
    @Environment(\.dashboardViewport) private var viewport
    // Keep the recorded content's top inset while iOS draws its own status bar.
    // The legacy arguments remain temporarily compatible with existing callers.
    var time = "13:56"
    var battery = 81
    var recording = true
    var network = "4G"
    var light = false
    var recordingColor: Color? = nil

    var body: some View {
        Color.clear
            .frame(width: viewport.canvasWidth, height: viewport.topInset)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
