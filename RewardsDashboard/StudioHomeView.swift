import SwiftUI

struct StudioHomeView: View {
    @Environment(\.dashboardViewport) private var viewport
    var initialLoading = false
    let close: () -> Void
    @State private var loadingStage = 0
    @State private var tab = "Publications"
    @State private var inspiration = "Publications"
    @State private var information = false

    var body: some View {
        StudioPage(title: "TikTok Studio", time: "13:50", battery: 82, background: StudioPalette.background, back: close,
                   trailing: AnyView(Button { information = true } label: {
                       Image(systemName: "gearshape").font(.system(size: 23, weight: .semibold)).foregroundStyle(.black)
                   })) {
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    ForEach(["Publications", "LIVE"], id: \.self) { value in
                        Button { tab = value } label: {
                            VStack(spacing: 8) {
                                Text(value).font(StudioFont.semibold(18)).foregroundStyle(tab == value ? .black : StudioPalette.secondary)
                                Rectangle().fill(tab == value ? Color(hex: 0x181823) : .clear).frame(height: 1.5)
                            }.frame(width: 214)
                        }.buttonStyle(.plain)
                    }
                }.frame(height: 40)
                ScrollView {
                    VStack(spacing: 8) {
                        if initialLoading && loadingStage == 0 {
                            loadingCard(height: 170)
                            loadingCard(height: 125)
                            loadingCard(height: 433)
                        } else {
                            analytics
                            if initialLoading && loadingStage == 1 { loadingCard(height: 125, phaseOffset: 0.266667) }
                            else { promotion }
                            monetization
                        }
                        if !initialLoading || loadingStage > 0 {
                        VStack(alignment: .leading, spacing: 16) {
                            sectionTitle("Inspiration")
                            HStack(spacing: 10) {
                                ForEach(["Publications", "Créateurs", "Recherches"], id: \.self) { value in
                                    Button { inspiration = value } label: {
                                        Text(value).font(StudioFont.semibold(14)).foregroundStyle(inspiration == value ? .white : Color(hex: 0x555555))
                                            .padding(.horizontal, 17).frame(height: 32)
                                            .background(inspiration == value ? .black : Color(hex: 0xF2F2F2), in: Capsule())
                                    }.buttonStyle(.plain)
                                }
                            }
                        }.padding(16).frame(width: viewport.cardWidth, alignment: .leading).background(.white, in: RoundedRectangle(cornerRadius: 14))
                        }
                    }.padding(.top, 12).padding(.bottom, 32)
                }.scrollIndicators(.hidden)
            }
        }
        .task {
            guard initialLoading else { return }
            do {
                // Three independent native cards load at9.8333 and10.5833s.
                try await StudioMotion.pause(0.266667)
                loadingStage = 1
                try await StudioMotion.pause(0.75)
                loadingStage = 2
                try await StudioMotion.pause(0.2)
                loadingStage = 3
            } catch { }
        }
        .alert("TikTok Studio", isPresented: $information) {
            Button("Ouvrir le Programme de récompenses", action: close)
            Button("Fermer", role: .cancel) { }
        } message: { Text("Retrouve le Programme de récompenses pour les créateurs dans Monétisation.") }
        .accessibilityElement(children: .contain).accessibilityIdentifier("studioHome")
    }

    private func loadingCard(height: CGFloat, phaseOffset: Double = 0) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14).fill(.white)
            StudioLoader(phaseOffset: phaseOffset, style: .recordedHome)
        }.frame(width: viewport.cardWidth, height: height).accessibilityIdentifier("studioHomeCardLoading")
    }

    private var analytics: some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionTitle("Données analytiques")
            HStack(alignment: .top, spacing: 0) {
                analyticsColumn("Vues de\npublication", value: "723", change: "54 %")
                analyticsColumn("Followers nets", value: "-25", change: "0 %")
                analyticsColumn("J'aime", value: "24", change: "71 %")
            }
        }.padding(16).frame(width: viewport.cardWidth, height: 162, alignment: .topLeading)
            .background(.white, in: RoundedRectangle(cornerRadius: 14))
    }

    private func analyticsColumn(_ title: String, value: String, change: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(StudioFont.semibold(14)).frame(height: 32, alignment: .topLeading)
            Text(value).font(StudioFont.bold(24))
            Text("▾  \(change)  7 j").font(StudioFont.regular(13)).foregroundStyle(StudioPalette.secondary)
        }.frame(width: 130, alignment: .leading)
    }

    private var promotion: some View {
        HStack(spacing: 12) {
            Image("Studio-HomePromo").resizable().frame(width: 68, height: 68).clipShape(RoundedRectangle(cornerRadius: 10))
                .opacity(!initialLoading || loadingStage >= 3 ? 1 : 0)
            VStack(alignment: .leading, spacing: 9) {
                Text("Tente ta chance d'assister à la finale de\nLa France a un incroyable talent")
                    .font(StudioFont.regular(15))
                Button("Participer") { information = true }.font(StudioFont.semibold(15)).foregroundStyle(StudioPalette.pink)
            }
        }.padding(8).frame(width: viewport.cardWidth, height: 84, alignment: .leading)
            .background(.white, in: RoundedRectangle(cornerRadius: 14))
    }

    private var monetization: some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionTitle("Monétisation")
            HStack(spacing: 8) {
                monetizationCard("Abonnement", description: "Noue des liens plus\nétroits avec tes\nspectateurs grâce à du...", icon: "star.fill", color: Color(hex: 0xFCEA3B))
                monetizationCard("TikTok Shop pour\nles créateurs", description: "Gagne de l'argent en\npartageant des produit...", icon: "bag.fill", color: Color(hex: 0xFF5D8E))
            }
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 10) {
                    shortcut("Service+", icon: "message.badge.waveform", action: { information = true })
                    shortcut("Récompenses\nLIVE", icon: "gift", action: { information = true })
                    shortcut("Programme\nde\nrécompense...", icon: "sparkle", action: close)
                    shortcut("TikTok Shop\npour les\nvendeurs", icon: "storefront", action: { information = true })
                }
            }.scrollIndicators(.hidden).frame(height: 103)
            Button { information = true } label: {
                Text("Plus de façons d'être payé(e)").font(StudioFont.semibold(17)).foregroundStyle(.black)
                    .frame(width: viewport.chartWidth, height: 40).background(Color(hex: 0xF2F2F2), in: RoundedRectangle(cornerRadius: 10))
            }.buttonStyle(.plain)
        }.padding(16).frame(width: viewport.cardWidth, alignment: .leading).background(.white, in: RoundedRectangle(cornerRadius: 14))
    }

    private func monetizationCard(_ title: String, description: String, icon: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Image(systemName: icon).font(.system(size: 19, weight: .bold)).frame(height: 23)
            Text(title).font(StudioFont.bold(17)).lineLimit(2)
            Text(description).font(StudioFont.regular(14)).lineLimit(3)
            Spacer(minLength: 5)
            Button { information = true } label: {
                Text("Participer").font(StudioFont.semibold(16)).foregroundStyle(.black)
                    .frame(width: 154, height: 32).background(.white, in: Capsule())
            }.buttonStyle(.plain)
        }.padding(14).frame(width: 182, height: 178, alignment: .topLeading)
            .background(color, in: RoundedRectangle(cornerRadius: 14))
    }

    private func shortcut(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 24, weight: .medium))
                    .frame(width: 86, height: 48).background(Color(hex: 0xF8F8F8), in: RoundedRectangle(cornerRadius: 13))
                    .overlay(RoundedRectangle(cornerRadius: 13).stroke(Color(hex: 0xE9E9E9), lineWidth: 1))
                Text(title).font(StudioFont.regular(13.5)).multilineTextAlignment(.center)
            }.foregroundStyle(.black).frame(width: 86, alignment: .top)
        }.buttonStyle(.plain).accessibilityIdentifier(icon == "sparkle" ? "studioOpenRewards" : "studioShortcut-\(icon)")
    }

    private func sectionTitle(_ title: String) -> some View {
        HStack {
            Text(title).font(StudioFont.bold(18))
            Spacer()
            DashboardChevron(right: true).stroke(.black, lineWidth: 1.5).frame(width: 5, height: 10)
        }
    }
}
