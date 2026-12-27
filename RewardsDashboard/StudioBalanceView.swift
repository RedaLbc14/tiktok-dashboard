import SwiftUI

struct StudioBalanceView: View {
    @Environment(\.dashboardViewport) private var viewport
    @ObservedObject var studio: StudioStore
    var close: () -> Void
    var initialLoading = false
    var demoRewards: RewardsStore?
    @State private var menuPresented = false
    @State private var menuProgress: CGFloat = 0
    @State private var menuDimmer: Double = 0
    @State private var loadingPhase = 0
    @State private var skeletonPulse: Double = 0
    @State private var loadingTask: Task<Void, Never>?
    @State private var menuTask: Task<Void, Never>?
    @State private var concealBalance = false
    @State private var destination: BalanceDestination?

    private enum BalanceDestination: String, Identifiable {
        case live = "Récompenses de LIVE"
        case scheduled = "Paiements programmés"
        case creator = "Programme de récompenses pour les créateurs"
        case artists = "Travailler avec les artistes"
        case previous = "Paiements précédents"
        case faq = "Foire aux questions"
        case methods = "Modes de paiement"
        case monetization = "Centre de monétisation"
        var id: String { rawValue }
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if initialLoading && loadingPhase < 2 {
                if loadingPhase == 0 {
                    StudioLoadingScreen(time: "13:57", battery: 81)
                } else {
                    balanceSkeleton
                }
            } else {
            StudioPage(title: "Solde", time: "13:57", lightStatusBar: !menuPresented, background: Color(hex: 0xF8F8F8), navigationHeight: 55, back: close) {
                ScrollView(.vertical) {
                    ZStack(alignment: .topLeading) {
                        HStack(spacing: 10) {
                            Text("Solde total").font(StudioFont.semibold(16.5))
                            Button { concealBalance.toggle() } label: {
                                Image(systemName: concealBalance ? "eye.slash" : "eye")
                                    .font(.system(size: 12, weight: .semibold))
                            }.accessibilityLabel(concealBalance ? "Afficher le solde" : "Masquer le solde")
                        }
                        .foregroundStyle(Color(hex: 0x858585))
                        .dashboardPosition(x: 51.333333, y: 21.667, width: 328 + viewport.extraWidth, height: 22, alignment: .center)
                        HStack(alignment: .firstTextBaseline, spacing: 0) {
                            Text(currencyCode).font(StudioFont.bold(16))
                            Text(concealBalance ? "••••" : frenchAmount(studio.balance))
                                .font(.custom("TikTokSans36pt-Bold", fixedSize: 40))
                        }
                        .dashboardPosition(x: 24, y: 52.666667, width: 380 + viewport.extraWidth, height: 47, alignment: .center)
                        withdrawalCard.dashboardPosition(x: 16, y: 116, width: 396 + viewport.extraWidth, height: 120)
                        scheduledCard.dashboardPosition(x: 16, y: 252, width: 396 + viewport.extraWidth, height: 204)
                        Button { destination = .previous } label: {
                            HStack(spacing: 5) {
                                Text("Paiements précédents").font(StudioFont.semibold(13.5))
                                DashboardChevron(right: true).stroke(Color(hex: 0x858585), lineWidth: 1.5).frame(width: 5, height: 10)
                            }.foregroundStyle(Color(hex: 0x858585))
                                .frame(width: 300, height: 44)
                        }.dashboardPosition(x: 61.666667, y: 460, width: 300, height: 44, alignment: .center)
                        promotion.dashboardPosition(x: 16, y: 517, width: 396 + viewport.extraWidth, height: 141)
                    }.frame(width: viewport.canvasWidth, height: 780, alignment: .topLeading)
                }.scrollIndicators(.hidden)
            }
            Button(action: openMenu) {
                HStack(spacing: 3.5) {
                    ForEach(0..<3, id: \.self) { _ in Circle().fill(.black).frame(width: 4, height: 4) }
                }.frame(width: 44, height: 44)
            }.position(x: viewport.trailing(400), y: 71 + viewport.topAdjustment)
                .accessibilityLabel("Options du solde")
                .accessibilityIdentifier("balanceOptions")
            }
            if menuPresented { balanceMenu }
            if let destination {
                balanceDestination(destination)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("studioBalance")
            .onAppear {
                if ProcessInfo.processInfo.arguments.contains("-studio-balance-menu") {
                    menuPresented = true
                    menuProgress = 1
                    menuDimmer = 1
                }
                guard initialLoading, loadingTask == nil else { return }
                loadingTask = Task { @MainActor in
                    do {
                        // 17 Pro Max source: push ~78.6333, skeleton79.3667,
                        // loaded79.8833. The older reference remains unchanged.
                        try await StudioMotion.pause(viewport.canvasWidth >= 440 ? 0.733333 : 0.933333)
                        loadingPhase = 1
                        await Task.yield()
                        withAnimation(.linear(duration: 0.75).repeatForever(autoreverses: true)) { skeletonPulse = 1 }
                        try await StudioMotion.pause(viewport.canvasWidth >= 440 ? 0.516667 : 0.833333)
                        loadingPhase = 2
                    } catch { }
                }
            }
            .onDisappear { loadingTask?.cancel(); menuTask?.cancel() }
    }

    private var withdrawalCard: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 12).fill(.white)
            Text("Retrait à tout moment").font(StudioFont.bold(16.5))
                .dashboardPosition(x: 16, y: 16.666667, width: 290, height: 23)
            Text(balanceAmount(studio.balance)).font(StudioFont.regular(17))
                .foregroundStyle(Color(hex: 0x858585))
                .dashboardPosition(x: viewport.trailing(289), y: 18.333333, width: 91, height: 23, alignment: .trailing)
            balanceRow(title: "Récompenses de LIVE", amount: studio.liveRewards, target: .live)
                .dashboardPosition(x: 16, y: 62, width: 364 + viewport.extraWidth, height: 40)
        }
    }

    private var scheduledCard: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 12).fill(.white)
            Text("Paiements programmés").font(StudioFont.bold(16.5))
                .dashboardPosition(x: 16, y: 15.333333, width: 290, height: 23)
            Text(balanceAmount(studio.scheduledPayment)).font(StudioFont.regular(17))
                .foregroundStyle(Color(hex: 0x858585))
                .dashboardPosition(x: viewport.trailing(289), y: 18.333333, width: 91, height: 23, alignment: .trailing)
            Button { destination = .scheduled } label: {
                HStack(spacing: 5) {
                    Image("Studio-BalanceCalendarIcon").resizable().frame(width: 16, height: 16)
                    Text("Paiements programmés").font(StudioFont.semibold(13.5))
                    DashboardChevron(right: true).stroke(Color(hex: 0x858585), lineWidth: 1.5).frame(width: 4, height: 8)
                }.foregroundStyle(Color(hex: 0x858585))
                    .frame(width: 250, height: 25, alignment: .leading)
            }.dashboardPosition(x: 16, y: 42, width: 300, height: 25)
            balanceRow(title: "Programme de récompenses pour les cr...", amount: studio.creatorScheduledPayment, target: .creator)
                .dashboardPosition(x: 16, y: 86, width: 364 + viewport.extraWidth, height: 40)
            balanceRow(title: "Travailler avec les artistes", amount: studio.artistRewards, target: .artists)
                .dashboardPosition(x: 16, y: 147, width: 364 + viewport.extraWidth, height: 40)
        }
    }

    private func balanceRow(title: String, amount: Double, target: BalanceDestination) -> some View {
        Button { destination = target } label: {
            ZStack(alignment: .topLeading) {
                Image(target == .live ? "Studio-BalanceLiveIcon" : target == .creator ? "Studio-BalanceCreatorIcon" : "Studio-BalanceArtistsIcon")
                    .resizable().frame(width: 32, height: 32).position(x: 16, y: 20)
                Text(title).font(StudioFont.regular(15.25)).foregroundStyle(.black)
                    .lineLimit(1).truncationMode(.tail)
                    .dashboardPosition(x: 44, y: target == .live ? -0.666667 : target == .creator ? -3.666667 : -4.333333, width: 290, height: 20)
                Text(balanceAmount(amount)).font(StudioFont.regular(13.333333)).foregroundStyle(Color(hex: 0x858585))
                    .dashboardPosition(x: 44.333333, y: target == .live ? 23 : target == .creator ? 20 : 19.333333, width: 270, height: 18)
                DashboardChevron(right: true).stroke(Color(hex: 0x858585), lineWidth: 1.4)
                    .frame(width: 4, height: 8).position(x: viewport.trailing(359), y: 20)
            }.frame(width: 364 + viewport.extraWidth, height: 40)
        }.buttonStyle(.plain)
    }

    private var promotion: some View {
        Button { destination = .monetization } label: {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 12).fill(.white)
                Image("Studio-BalanceRewardsArt").resizable().frame(width: 66, height: 140.667)
                    .position(x: viewport.trailing(363), y: 70.333)
                Text("Gagne plus de récompenses").font(StudioFont.bold(15.2))
                    .foregroundStyle(.black).dashboardPosition(x: 16, y: 13, width: 320, height: 24)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(["Consulte le Centre de monétisation pour", "connaître les possibilités et les programmes les", "plus intéressants."], id: \.self) { line in
                        Text(line).font(StudioFont.regular(13.7)).lineLimit(1).fixedSize()
                            .frame(height: 17, alignment: .leading)
                    }
                }
                    .foregroundStyle(Color(hex: 0x858585))
                    .dashboardPosition(x: 16, y: 40.666667, width: 318, height: 56)
                HStack(spacing: 6) {
                    Text("Découvrir").font(StudioFont.semibold(15.25))
                    DashboardChevron(right: true).stroke(StudioPalette.pink, lineWidth: 1.4).frame(width: 5, height: 9)
                }.foregroundStyle(StudioPalette.pink).dashboardPosition(x: 16, y: 103, width: 140, height: 25)
            }.frame(width: 396 + viewport.extraWidth, height: 141).clipShape(RoundedRectangle(cornerRadius: 12))
        }.buttonStyle(.plain)
    }

    private var balanceMenu: some View {
        GeometryReader { geometry in
            ZStack(alignment: .bottom) {
                Color.black.opacity((128.0 / 255.0) * menuDimmer).onTapGesture { dismissMenu() }
                VStack(spacing: 0) {
                    menuRow("Foire aux questions", icon: "Studio-BalanceFAQIcon") { dismissMenu(destination: .faq) }
                    Divider().foregroundStyle(Color(hex: 0xECECEC))
                    menuRow("Modes de paiement", icon: "Studio-BalanceWalletIcon") { dismissMenu(destination: .methods) }
                    Divider().foregroundStyle(Color(hex: 0xECECEC))
                    HStack(spacing: 7) {
                        Image(systemName: "dollarsign.circle").font(.system(size: 18)).frame(width: 20)
                        Text("Montant minimal du paiement").font(StudioFont.regular(16.25))
                        Spacer(minLength: 0)
                        Text(concealBalance ? "••••" : currencyCode + String(format: "%.2f", studio.minimumWithdrawal))
                            .font(StudioFont.regular(16)).foregroundStyle(Color(hex: 0x858585))
                    }.padding(.horizontal, 16).frame(height: 52).offset(y: -2.667)
                    Color.white.frame(height: 36.667)
                }.background(.white).clipShape(UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24))
                    .opacity(menuProgress)
                    .offset(y: 201.333333 * (1 - menuProgress))
            }.frame(width: viewport.canvasWidth, height: geometry.size.height)
        }.accessibilityIdentifier("balanceOptionsSheet")
    }

    private func openMenu() {
        menuTask?.cancel()
        menuProgress = 0
        menuDimmer = 0
        menuPresented = true
        menuTask = Task { @MainActor in
            await Task.yield()
            guard !Task.isCancelled else { return }
            withAnimation(StudioMotion.animation("balance-menu-open")) { menuProgress = 1; menuDimmer = 1 }
        }
    }

    private func dismissMenu(destination target: BalanceDestination? = nil) {
        menuTask?.cancel()
        withAnimation(StudioMotion.animation("balance-menu-close")) { menuProgress = 0; menuDimmer = 0 }
        menuTask = Task { @MainActor in
            do {
                try await StudioMotion.pause(StudioMotion.curve("balance-menu-close").duration)
                menuPresented = false
                if let target { destination = target }
            } catch { }
        }
    }

    private var balanceSkeleton: some View {
        StudioPage(title: "Solde", time: "13:57", lightStatusBar: true, background: Color(hex: 0xF8F8F8), navigationHeight: 55, back: close) {
            GeometryReader { geometry in
                ZStack(alignment: .topLeading) {
                    skeletonBlock(160, 22, 108, 18, dark: true)
                    skeletonBlock(112, 54, 204, 46, dark: true)
                    skeletonBlock(32, 136, 88, 20, dark: true)
                    skeletonBlock(126, 139, 14, 14, dark: true)
                    skeletonBlock(300, 136, 96, 20, dark: true)
                    skeletonCard(y: 172)
                    skeletonCard(y: 432)
                    skeletonBlock(32, 692, 110, 20, dark: true)
                    skeletonBlock(148, 697, 14, 14, dark: true)
                    skeletonBlock(300, 692, 96, 20, dark: true)
                    skeletonCard(y: 728, heading: false)
                }.frame(width: viewport.canvasWidth, height: geometry.size.height, alignment: .topLeading).clipped()
            }
        }.accessibilityIdentifier("balanceLoadingSkeleton")
    }

    private func skeletonBlock(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, dark: Bool = false) -> some View {
        RoundedRectangle(cornerRadius: 2).fill(Color(white: ((dark ? 242 : 250) - 8 * skeletonPulse) / 255))
            .dashboardPosition(x: x, y: y, width: width, height: height)
    }

    private func skeletonCard(y: CGFloat, heading: Bool = true) -> some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 12).fill(.white).frame(width: 396 + viewport.extraWidth, height: 244)
            if heading {
                skeletonBlock(16, 16, 169, 18)
                skeletonBlock(16, 44, 127, 12)
                skeletonBlock(296, 16, 84, 22)
            }
            ForEach(0..<3, id: \.self) { index in
                let rowY: CGFloat = (heading ? 76 : 16) + CGFloat(index) * 56
                skeletonBlock(16, rowY, 40, 40)
                skeletonBlock(68, rowY + 3, 133, 14)
                skeletonBlock(68, rowY + 25, 93, 12)
                skeletonBlock(306, rowY + 11, 74, 18)
            }
        }.dashboardPosition(x: 16, y: y, width: 396 + viewport.extraWidth, height: 244)
    }

    private func menuRow(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(icon).resizable().aspectRatio(contentMode: .fit).frame(width: 20, height: 22)
                Text(title).font(StudioFont.regular(16.25))
                Spacer()
            }.foregroundStyle(.black).padding(.horizontal, 16).frame(height: 56)
        }.buttonStyle(.plain)
    }

    private func balanceDestination(_ target: BalanceDestination) -> some View {
        StudioPage(title: target.rawValue, time: "13:57", background: Color(hex: 0xF8F8F8), navigationHeight: 55, back: { destination = nil }) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if target == .faq {
                        Text("Tes récompenses").font(StudioFont.bold(20))
                        Text("Les récompenses sont calculées à la fin de chaque mois, puis envoyées le mois suivant. Le montant minimal du paiement est de \(balanceAmount(studio.minimumWithdrawal)).")
                            .font(StudioFont.regular(15))
                    } else if target == .methods {
                        Text("Modes de paiement").font(StudioFont.bold(20))
                        Text("Aucun mode de paiement ajouté")
                            .font(StudioFont.regular(15)).foregroundStyle(StudioPalette.secondary)
                    } else if target == .previous, let demoRewards {
                        ForEach(DashboardCalendar.recentPayments(todayID: demoRewards.currentDateID, count: 3)) { payment in
                            let amount = studio.paymentAmount(year: payment.year, month: payment.month, rewards: demoRewards)
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(RewardsStore.monthNames[payment.month - 1]) \(String(payment.year))")
                                        .font(StudioFont.regular(15))
                                    Text("Créditée le \(RewardsStore.displayDate(payment.dueDateID))")
                                        .font(StudioFont.regular(12)).foregroundStyle(StudioPalette.secondary)
                                }
                                Spacer()
                                Text(studio.money(amount)).font(StudioFont.semibold(15))
                            }
                        }
                    } else {
                        Text(target == .previous ? "Aucun paiement précédent" : "\(currencyCode)\(frenchAmount(destinationAmount(target)))")
                            .font(StudioFont.bold(24))
                    }
                }.padding(24).frame(maxWidth: .infinity, alignment: .leading)
                    .background(.white, in: RoundedRectangle(cornerRadius: 12)).padding(16)
            }
        }
    }

    private var currencyCode: String { studio.currency == .usd ? "USD" : "EUR" }
    private func destinationAmount(_ target: BalanceDestination) -> Double {
        switch target {
        case .live: return studio.liveRewards
        case .scheduled: return studio.scheduledPayment
        case .creator: return studio.creatorScheduledPayment
        case .artists: return studio.artistRewards
        default: return studio.balance
        }
    }
    private func frenchAmount(_ value: Double) -> String { String(format: "%.2f", value).replacingOccurrences(of: ".", with: ",") }
    private func balanceAmount(_ value: Double) -> String { concealBalance ? "••••" : currencyCode + frenchAmount(value) }
}
