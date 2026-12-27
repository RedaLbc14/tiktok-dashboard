import SwiftUI

/// The initial content phase observed at20.94s(video1) and2.30s(video3).
/// Navigation, outer margins, banners and timing belong to DashboardView.
struct StudioDashboardSkeleton: View {
    @Environment(\.dashboardViewport) private var viewport
    let profile: StudioProfile
    var latestDate: String? = nil
    private let placeholder = Color(hex: 0xF8F8F8)

    var body: some View {
        VStack(spacing: 8) {
            rewards
            payments
            videos
        }
        .frame(width: viewport.cardWidth, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Chargement du dashboard")
        .accessibilityIdentifier("studioDashboardSkeleton")
    }

    private var rewards: some View {
        let dateID = latestDateID
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 8).fill(.white)
            HStack(spacing: 8) {
                pill("Par mois", width: 82.666667, selected: true)
                pill("Par an", width: 66.666667)
                pill("Personnalisé", width: 126.666667, chevron: true)
            }
            .opacity(0.7)
            .dashboardPosition(x: 16, y: 16, width: 300, height: 32)
            HStack(spacing: 5) {
                Text("Récompenses estimées").font(DashboardStyle.font(16, weight: .bold)).fixedSize()
                InformationIcon()
            }.dashboardPosition(x: 16, y: 63.666667, width: 220, height: 22)
            HStack(spacing: 8) {
                DashboardChevron().stroke(Color(hex: 0x858585), lineWidth: 1.2).frame(width: 4, height: 8)
                Text(monthTitle(for: dateID))
                    .font(DashboardStyle.font(14, weight: .semibold)).fixedSize()
                DashboardChevron(right: true).stroke(Color(hex: 0xCCCCCC), lineWidth: 1.2).frame(width: 4, height: 8)
            }.foregroundStyle(DashboardStyle.secondary)
                .dashboardPosition(x: viewport.trailing(277), y: 63.666667, width: 114, height: 22, alignment: .trailing)
            Rectangle().fill(placeholder)
                .dashboardPosition(x: 16, y: 89.333333, width: 108, height: 38)
            Text(dateRangeTitle(through: dateID))
                .font(.custom("TikTokSans12pt-Regular", fixedSize: 12.86))
                .foregroundStyle(DashboardStyle.secondary)
                .dashboardPosition(x: 16, y: 130.666667, width: viewport.chartWidth, height: 19)
            legend.dashboardPosition(x: 16, y: 160.666667, width: viewport.chartWidth, height: 57.333333)
            chart.dashboardPosition(x: 16, y: 230, width: viewport.chartWidth, height: 186)
            Text("Voir les performances").font(DashboardStyle.font(16, weight: .semibold))
                .foregroundStyle(.black).offset(x: -0.333333)
                .frame(width: viewport.chartWidth, height: 40)
                .background(Color(hex: 0xF3F3F3), in: RoundedRectangle(cornerRadius: 10))
                .dashboardPosition(x: 16, y: 431.666667, width: viewport.chartWidth, height: 40)
        }.frame(width: viewport.cardWidth, height: 487.666667)
    }

    private var latestDateID: String {
        if let latestDate, RewardsStore.date(latestDate) != nil { return latestDate }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .autoupdatingCurrent
        let today = calendar.startOfDay(for: Date())
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today
        let parts = calendar.dateComponents([.year, .month, .day], from: yesterday)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }

    private func monthTitle(for dateID: String) -> String {
        let parts = dateID.split(separator: "-").compactMap { Int($0) }
        return "\(RewardsStore.shortMonthNames[parts[1] - 1]) \(parts[0])"
    }

    private func dateRangeTitle(through dateID: String) -> String {
        let first = String(dateID.prefix(8)) + "01"
        return "\(RewardsStore.displayDate(first)) - \(RewardsStore.displayDate(dateID))"
    }

    private func pill(_ title: String, width: CGFloat, selected: Bool = false, chevron: Bool = false) -> some View {
        HStack(spacing: 9) {
            Text(title).font(.custom("TikTokSans12pt-SemiBold", fixedSize: 13.75)).fixedSize()
            if chevron {
                DashboardChevron(right: true).stroke(Color(hex: 0x545454), lineWidth: 1.3)
                    .frame(width: 4, height: 7).rotationEffect(.degrees(90))
            }
        }
        .foregroundStyle(selected ? .white : Color(hex: 0x545454))
        .frame(width: width, height: 32)
        .background(selected ? .black : DashboardStyle.inactive, in: Capsule())
    }

    private var legend: some View {
        VStack(spacing: 0) {
            legendRow("Récompense standard", color: DashboardStyle.blue)
            legendRow("Récompense supplémentaire", color: DashboardStyle.cyan)
        }
        .padding(.horizontal, 12).padding(.vertical, 6.666667)
        .background(.white, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(DashboardStyle.border, lineWidth: 0.666667))
    }

    private func legendRow(_ title: String, color: Color) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 8, height: 8)
            Text(title).font(DashboardStyle.font(13.333333)).foregroundStyle(Color(hex: 0x595959)).lineLimit(1)
            Spacer(minLength: 0)
            Rectangle().fill(placeholder).frame(width: 57, height: 18)
        }.frame(height: 22)
    }

    private var chart: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(x: 0, y: 4, width: size.width, height: 182)), with: .color(placeholder))
            for index in 0...3 {
                let y = 10.166667 + CGFloat(index) * (149.0 / 3)
                let value = Text(String(3 - index)).font(DashboardStyle.font(11)).foregroundColor(Color(hex: 0xBBBBBB))
                context.draw(value, at: CGPoint(x: 7, y: y), anchor: .trailing)
                var line = Path()
                line.move(to: CGPoint(x: 13, y: y))
                line.addLine(to: CGPoint(x: size.width, y: y))
                context.stroke(line, with: .color(Color(hex: 0xDDDDDD)), style: StrokeStyle(lineWidth: 0.5, dash: index == 3 ? [] : [1.5, 1.5]))
            }
        }.frame(width: viewport.chartWidth, height: 186)
    }

    private var payments: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 8).fill(.white)
            HStack(spacing: 5) {
                Text("Paiements récents").font(DashboardStyle.font(16, weight: .bold))
                InformationIcon()
                Spacer(minLength: 0)
                if profile == .creator {
                    Text("Voir le Solde").font(DashboardStyle.font(14)).foregroundStyle(DashboardStyle.secondary)
                    DashboardChevron(right: true).stroke(DashboardStyle.secondary, lineWidth: 1.2).frame(width: 4, height: 8)
                }
            }.dashboardPosition(x: 16, y: 16, width: viewport.chartWidth, height: 22)
            VStack(spacing: 0) {
                ForEach(0..<3, id: \.self) { index in
                    ZStack(alignment: .topLeading) {
                        Rectangle().fill(placeholder).dashboardPosition(x: 16, y: 12, width: 112, height: 16)
                        Rectangle().fill(placeholder).dashboardPosition(x: 16, y: 30, width: 145, height: 16)
                        Rectangle().fill(placeholder).dashboardPosition(x: 275, y: 20, width: 80, height: 18)
                    }.frame(width: viewport.chartWidth, height: 58.666667)
                    if index < 2 { Rectangle().fill(DashboardStyle.border).frame(height: 0.333333) }
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(DashboardStyle.border, lineWidth: 0.666667))
            .dashboardPosition(x: 16, y: 52, width: viewport.chartWidth, height: 176.666667)
        }.frame(width: viewport.cardWidth, height: 244.666667)
    }

    private var videos: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                Text("Vidéos récentes").font(DashboardStyle.font(16, weight: .bold))
                InformationIcon()
                Spacer(minLength: 0)
                Text("Voir toutes les vidéos").font(DashboardStyle.font(14)).foregroundStyle(DashboardStyle.secondary)
                DashboardChevron(right: true).stroke(DashboardStyle.secondary, lineWidth: 1.2).frame(width: 4, height: 8)
            }.frame(height: 22)
            Text("Seules les vidéos éligibles publiées au cours de l'année\nécoulée sont répertoriées. Les récompenses indiquées\npeuvent changer après examen par la plateforme.")
                .font(.custom("TikTokSans12pt-Regular", fixedSize: 12.84)).lineSpacing(1)
                .foregroundStyle(DashboardStyle.secondary)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 4)
            HStack(spacing: 8) {
                videoPill("Les plus récentes")
                videoPill("Vidéos éligibles")
            }.padding(.top, 14)
        }
        .padding(16).frame(width: viewport.cardWidth, alignment: .topLeading)
        .background(.white, in: RoundedRectangle(cornerRadius: 8))
    }

    private func videoPill(_ title: String) -> some View {
        HStack(spacing: 8) {
            Text(title).font(DashboardStyle.font(13.333333)).fixedSize()
            DashboardChevron(right: true).stroke(Color(hex: 0x595959), lineWidth: 1.2)
                .frame(width: 4, height: 7).rotationEffect(.degrees(90))
        }.foregroundStyle(Color(hex: 0x595959)).padding(.horizontal, 12).frame(height: 28)
            .background(DashboardStyle.inactive, in: Capsule())
    }
}
