import SwiftUI
import UIKit

/// Populated-account calculation card. Expanding sections or opening a video
/// does not change the dashboard values.
struct StudioCreatorPerformanceSection: View {
    @Environment(\.dashboardViewport) private var viewport
    @ObservedObject var store: RewardsStore
    @ObservedObject var studio: StudioStore
    var calculationMetrics: (qualifiedViews: Int, rpm: Double)
    var onInformation: () -> Void
    var openVideo: (StudioVideo) -> Void
    var openMore: () -> Void
    @State private var qualityExpanded = true
    @State private var distributionExpanded = false

    private var videos: [StudioVideo] {
        studio.videos.filter { $0.additional > 0 && StudioCreatorPerformanceMetrics.contains($0.dateID, in: store) }
    }
    private var visibleVideos: [StudioVideo] { Array(videos.prefix(5)) }
    private var multiplier: String {
        StudioCreatorPerformanceMetrics.multiplier(standard: store.standardTotal, additional: store.additionalTotal)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                Text("Calcul des récompenses").font(StudioFont.bold(16))
                Button(action: onInformation) { InformationIcon() }
                    .accessibilityLabel("À propos du calcul des récompenses")
                Spacer(minLength: 0)
            }.frame(height: 22).padding(.top, 15.333333)
            metrics.padding(.top, 14.666667)
            divider.padding(.top, 18)
            disclosureHeader("Publie des vidéos de haute qualité pour un RPM plus élevé", expanded: qualityExpanded) {
                withAnimation(.easeInOut(duration: 0.2)) { qualityExpanded.toggle() }
            }
            .padding(.top, 15.333333)
            .accessibilityIdentifier("performanceQualityDisclosure")
            if qualityExpanded {
                qualitySummary.padding(.top, 13.333333)
                if !visibleVideos.isEmpty {
                    VStack(spacing: 20.666667) {
                        ForEach(visibleVideos) { video in
                            StudioCreatorPerformanceVideoRow(studio: studio, video: video) { openVideo(video) }
                        }
                    }.padding(.top, 12.666667)
                    Button(action: openMore) {
                        Text("Voir plus").font(StudioFont.semibold(16)).foregroundStyle(.black)
                            .frame(maxWidth: .infinity).frame(height: 40)
                            .background(StudioPalette.inactive, in: RoundedRectangle(cornerRadius: 10))
                    }.buttonStyle(.plain).padding(.top, 12)
                        .accessibilityIdentifier("performanceSeeMoreVideos")
                }
            }
            divider.padding(.top, 12)
            disclosureHeader("Répartition des vues admissibles", expanded: distributionExpanded) {
                withAnimation(.easeInOut(duration: 0.2)) { distributionExpanded.toggle() }
            }.padding(.top, 11.333333)
                .accessibilityIdentifier("performanceQualifiedDistribution")
            if distributionExpanded {
                qualifiedDistribution.padding(.top, 14)
            }
        }
        .padding(.horizontal, 16).padding(.bottom, 16)
        .frame(width: viewport.cardWidth, alignment: .topLeading)
        .background(.white, in: RoundedRectangle(cornerRadius: 8))
        .accessibilityIdentifier("rewardCalculation")
    }

    private var metrics: some View {
        let stride = (viewport.cardWidth - 8) / 3
        return ZStack(alignment: .topLeading) {
            metric("Récompenses", value: studio.money(store.total))
                .frame(width: stride - 12, alignment: .leading).offset(x: 0)
            metric("RPM", value: calculationMetrics.qualifiedViews >= 1_000 ? studio.money(calculationMetrics.rpm) : "--")
                .frame(width: stride - 12, alignment: .leading).offset(x: stride)
            metric("Vues admissibles", value: StudioCreatorPerformanceMetrics.compactViews(calculationMetrics.qualifiedViews))
                .frame(width: max(0, viewport.chartWidth - stride * 2), alignment: .leading).offset(x: stride * 2)
            Rectangle().fill(StudioPalette.border).frame(width: 0.333333, height: 36.666667).offset(x: stride - 12.333333, y: 4)
            Rectangle().fill(StudioPalette.border).frame(width: 0.333333, height: 36.666667).offset(x: stride * 2 - 12.333333, y: 4)
        }.frame(height: 43, alignment: .topLeading)
    }
    private func metric(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(StudioFont.semibold(13.333333)).lineLimit(1).minimumScaleFactor(0.8)
            Text(value).font(StudioFont.bold(16.666667)).lineLimit(1).minimumScaleFactor(0.65)
        }.foregroundStyle(.black).accessibilityElement(children: .combine)
    }
    private var divider: some View { Rectangle().fill(StudioPalette.border).frame(height: 0.333333) }
    private func disclosureHeader(_ title: String, expanded: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Text(title).font(StudioFont.semibold(15.333333)).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.down").font(.system(size: 13, weight: .semibold))
                    .rotationEffect(.degrees(expanded ? 180 : 0)).foregroundStyle(StudioPalette.secondary)
                    .frame(width: 16)
            }.foregroundStyle(.black).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityValue(expanded ? "Développé" : "Réduit")
    }
    private var qualitySummary: some View {
        let summary: Text
        if store.isNovemberDemo {
            summary = Text("Le RPM tient compte des récompenses standard et supplémentaires.").foregroundColor(.black)
        } else {
            let prefix = Text("Ton RPM a été multiplié par ").foregroundColor(.black)
            let ratio = Text(multiplier).foregroundColor(Color(hex: 0x007F92)).font(StudioFont.semibold(14))
            let suffix = Text(", car tu as récupéré collecté la récompense supplémentaire avec \(max(0, studio.creatorMetrics.videoCount)) vidéos de haute qualité.").foregroundColor(.black)
            summary = prefix + ratio + suffix
        }
        return summary
            .font(StudioFont.regular(14)).lineSpacing(1.333333)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12).padding(.vertical, 12)
            .background(Color(hex: 0xF0F8FB), in: RoundedRectangle(cornerRadius: 8))
            .accessibilityIdentifier("performanceRPMSummary")
    }
    private var qualifiedDistribution: some View {
        VStack(alignment: .leading, spacing: 12) {
            if videos.isEmpty {
                Text(store.isNovemberDemo ? "Le détail par vidéo est indisponible dans la démonstration." : "Aucune vidéo pour cette période.")
                    .font(StudioFont.regular(13.333333)).foregroundStyle(StudioPalette.secondary)
            } else {
                ForEach(videos) { video in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(video.title).font(StudioFont.regular(13.333333)).lineLimit(1)
                        Spacer(minLength: 0)
                        Text(StudioCreatorPerformanceMetrics.compactViews(max(0, video.qualifiedViews)))
                            .font(StudioFont.semibold(13.333333)).monospacedDigit()
                    }
                }
            }
        }
    }
}

private struct StudioCreatorPerformanceVideoRow: View {
    @Environment(\.dashboardViewport) private var viewport
    @ObservedObject var studio: StudioStore
    let video: StudioVideo
    var open: () -> Void
    var body: some View {
        Button(action: open) {
            ZStack(alignment: .topLeading) {
                thumbnail.frame(width: 72, height: 95.333333)
                    .clipShape(RoundedRectangle(cornerRadius: 10.5))
                    .overlay(alignment: .bottom) {
                        Text(video.duration).font(StudioFont.semibold(13)).foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.45), radius: 2).padding(.bottom, 6)
                    }.accessibilityHidden(true)
                Text(video.title).font(StudioFont.semibold(15.15)).foregroundStyle(.black)
                    .lineLimit(1).truncationMode(.tail)
                    .dashboardPosition(x: 84, y: -2.333333, width: viewport.chartWidth - 84, height: 24)
                Text("Récompense supplémentaire").font(.custom("TikTokSans12pt-SemiBold", fixedSize: 12))
                    .foregroundStyle(Color(hex: 0x017F92)).padding(.horizontal, 5).padding(.vertical, 0.5)
                    .background(Color(hex: 0xE1F3FA), in: RoundedRectangle(cornerRadius: 4))
                    .fixedSize().offset(x: 84, y: 24.666667)
                videoMetric(studio.money(video.total), title: "Total des récompenses")
                    .dashboardPosition(x: 84, y: 60, width: 148, height: 38)
                videoMetric(studio.money(video.rpm), title: "RPM")
                    .dashboardPosition(x: 232, y: 60, width: max(0, viewport.chartWidth - 232), height: 38)
            }.frame(width: viewport.chartWidth, height: 95.333333).contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(video.title), \(studio.money(video.total)), RPM \(studio.money(video.rpm))")
            .accessibilityIdentifier("performanceVideo-\(video.id)")
    }
    private func videoMetric(_ amount: String, title: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(amount).font(StudioFont.semibold(15)).foregroundStyle(.black).lineLimit(1)
            Text(title).font(StudioFont.regular(12.5)).foregroundStyle(StudioPalette.secondary).lineLimit(1)
        }
    }
    @ViewBuilder private var thumbnail: some View {
        if let image = localThumbnail { Image(uiImage: image).resizable().aspectRatio(contentMode: .fill) }
        else if !video.thumbnailName.isEmpty && !video.thumbnailName.hasPrefix("local:") {
            Image(video.thumbnailName).resizable().aspectRatio(contentMode: .fill)
        } else {
            ZStack { Color(hex: 0xF1F1F1); Image(systemName: "play.fill").foregroundStyle(Color(hex: 0xC1C1C1)) }
        }
    }
    private var localThumbnail: UIImage? {
        guard video.thumbnailName.hasPrefix("local:") else { return nil }
        let filename = String(video.thumbnailName.dropFirst(6))
        guard filename == (filename as NSString).lastPathComponent,
              let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return nil }
        return UIImage(contentsOfFile: documents.appendingPathComponent("StudioImports").appendingPathComponent(filename).path)
    }
}

enum StudioCreatorPerformanceMetrics {
    static func compactViews(_ value: Int) -> String {
        let nonnegative = max(0, value)
        let amount = Double(nonnegative)
        let divisor: Double
        let suffix: String
        if nonnegative >= 1_000_000_000 { divisor = 1_000_000_000; suffix = "B" }
        else if nonnegative >= 1_000_000 { divisor = 1_000_000; suffix = "M" }
        else if nonnegative >= 1_000 { divisor = 1_000; suffix = "K" }
        else { return String(nonnegative) }
        var rounded = (amount / divisor * 10).rounded() / 10
        var displaySuffix = suffix
        if rounded >= 1_000, suffix == "K" { rounded /= 1_000; displaySuffix = "M" }
        else if rounded >= 1_000, suffix == "M" { rounded /= 1_000; displaySuffix = "B" }
        return String(format: rounded.truncatingRemainder(dividingBy: 1) == 0 ? "%.0f%@" : "%.1f%@", rounded, displaySuffix)
    }
    static func multiplier(standard: Double, additional: Double) -> String {
        guard standard.isFinite, additional.isFinite, standard > 0, additional >= 0 else { return "--" }
        let ratio = additional / standard
        guard ratio.isFinite else { return "--" }
        return String(format: "%.2f", ratio)
    }
    @MainActor static func contains(_ dateID: String, in store: RewardsStore) -> Bool {
        guard RewardsStore.date(dateID) != nil else { return false }
        if store.isLiveCalendar && dateID > store.effectiveReferenceDate { return false }
        switch store.period {
        case .month: return dateID.hasPrefix(String(format: "%04d-%02d-", store.selectedYear, store.selectedMonth))
        case .year:
            guard dateID.hasPrefix(String(format: "%04d-", store.selectedYear)) else { return false }
            if let lastMonth = store.effectiveAnnualEndMonth,
               let month = Int(dateID.dropFirst(5).prefix(2)) { return month <= lastMonth }
            return true
        case .custom: return dateID >= store.customStart && dateID <= store.customEnd
        }
    }
}
