import SwiftUI
import UIKit

struct StudioSettingsSheet: View {
    @Environment(\.dashboardViewport) private var viewport
    @ObservedObject var studio: StudioStore
    var close: () -> Void
    var open: (String) -> Void
    var chooseCurrency: (() -> Void)? = nil
    @State private var currencyPage = false
    @State private var leaving = false

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Text(currencyPage ? "Sélectionne une devise" : "Paramètres")
                    .font(DashboardStyle.font(16.9, weight: .bold)).offset(x: -0.5, y: -3.666667)
                HStack {
                    if currencyPage {
                        Button { currencyPage = false } label: {
                            DashboardChevron().stroke(.black, lineWidth: 1.8).frame(width: 6, height: 12)
                        }.frame(width: 44, height: 44)
                    }
                    Spacer()
                    Button(action: close) {
                        Image(systemName: "xmark").font(.system(size: 16, weight: .medium))
                    }.frame(width: 56, height: 44).offset(y: -4).accessibilityIdentifier("closeSettings")
                }
            }.frame(height: 60)
            if currencyPage {
                VStack(spacing: 0) {
                    ForEach(StudioCurrency.allCases, id: \.self) { currency in
                        Button {
                            studio.currency = currency
                            currencyPage = false
                        } label: {
                            HStack {
                                Text(currency.rawValue.uppercased()).font(DashboardStyle.font(16, weight: .semibold))
                                Spacer()
                                if studio.currency == currency { Image(systemName: "checkmark").foregroundStyle(DashboardStyle.pink) }
                            }.padding(.horizontal, 20).frame(height: 58).contentShape(Rectangle())
                        }.accessibilityIdentifier("currency-\(currency.rawValue)")
                    }
                }.background(.white, in: RoundedRectangle(cornerRadius: 8)).padding(.horizontal, 8)
                Spacer()
            } else {
                VStack(spacing: 0) {
                    Button { if let chooseCurrency { chooseCurrency() } else { currencyPage = true } } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 7) {
                                Image("Studio-SettingsCurrencyIcon").resizable().frame(width: 15, height: 16)
                                Text("Sélectionne une devise").font(DashboardStyle.font(15.083333, weight: .semibold))
                                Spacer()
                                Text(studio.currency.rawValue.uppercased()).font(DashboardStyle.font(14)).foregroundStyle(DashboardStyle.secondary)
                                rowChevron
                            }
                            VStack(alignment: .leading, spacing: 0) {
                                ForEach(settingsCurrencyLines, id: \.self) { line in
                                    Text(line).font(.custom("TikTokSans12pt-Regular", fixedSize: 12.84))
                                        .foregroundStyle(DashboardStyle.secondary).fixedSize().frame(height: 17, alignment: .leading)
                                }
                            }.padding(.leading, 24)
                        }.padding(.horizontal, 18).padding(.top, 13).padding(.bottom, 14)
                    }.accessibilityIdentifier("settingsCurrency")
                    settingsRow("Conditions générales", icon: "doc.text.fill", id: "terms")
                    settingsRow("Base de connaissances", icon: "books.vertical.fill", id: "articles")
                    settingsRow("Signaler un problème", icon: "flag.fill", id: "support")
                }.background(.white, in: RoundedRectangle(cornerRadius: 8)).padding(.horizontal, 8)
                Button { leaving = true } label: {
                    (Text("Ne plus participer ").foregroundColor(Color(hex: 0x555555)) + Text("du Programme de Récompenses pour les créateurs").foregroundColor(DashboardStyle.secondary))
                        .font(DashboardStyle.font(13)).multilineTextAlignment(.center)
                        .padding(.horizontal, 32).padding(.top, 24)
                }
                Spacer(minLength: 8)
            }
        }
        .foregroundStyle(.black)
        .background(Color(hex: 0xF5F5F5), in: UnevenRoundedRectangle(topLeadingRadius: 15, topTrailingRadius: 15))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("studioSettings")
        .confirmationDialog("Quitter le Programme de Récompenses pour les créateurs ?", isPresented: $leaving, titleVisibility: .visible) {
            Button("Ne plus participer", role: .destructive) { leaving = false; close() }
            Button("Annuler", role: .cancel) { }
        }
    }

    private var settingsCurrencyLines: [String] {
        studio.currency == .usd
        ? ["Tes récompenses estimées sont calculées en USD. Le", "montant du paiement final sera soumis aux taux de", "change en vigueur."]
        : ["Tes récompenses estimées sont calculées à l'aide du taux", "de change actuel entre l'USD et la devise EUR. Le", "montant du paiement final sera soumis aux taux de", "change en vigueur."]
    }

    private var rowChevron: some View {
        DashboardChevron(right: true).stroke(Color(hex: 0x858585), lineWidth: 1.7).frame(width: 5, height: 10)
    }
    private func settingsRow(_ title: String, icon: String, id: String) -> some View {
        Button { open(id) } label: {
            HStack(spacing: 7) {
                Image("Studio-Settings\(id == "terms" ? "Terms" : id == "articles" ? "Knowledge" : "Support")Icon").resizable().frame(width: 15, height: 16)
                Text(title).font(DashboardStyle.font(15.083333, weight: .semibold))
                Spacer()
                rowChevron
            }.padding(.horizontal, 18).frame(height: 47).contentShape(Rectangle())
        }.accessibilityIdentifier("settings-\(id)")
    }
}

struct StudioCurrencySheet: View {
    @Environment(\.dashboardViewport) private var viewport
    @ObservedObject var studio: StudioStore
    var close: () -> Void
    @State private var selection: StudioCurrency = .usd

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.white
            Text("Sélectionne une devise").font(StudioFont.bold(16))
                .dashboardPosition(x: 50, y: 10, width: 328, height: 24, alignment: .center)
            Button(action: close) {
                DashboardChevron().stroke(.black, lineWidth: 2).frame(width: 7, height: 14)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }.position(x: 22, y: 22).accessibilityLabel("Retour")
            Button {
                studio.currency = selection
                close()
            } label: {
                Text("Terminé").font(StudioFont.regular(16)).foregroundStyle(StudioPalette.pink)
                    .frame(width: 84, height: 44).contentShape(Rectangle())
            }.position(x: 382, y: 22).accessibilityIdentifier("currencyDone")
            currencyRow(.usd, y: 59, lines: [
                "Tes récompenses estimées sont calculées en USD. Le montant",
                "du paiement final sera soumis aux taux de change en vigueur."])
            currencyRow(.eur, y: 149, lines: [
                "Tes récompenses estimées sont calculées à l'aide du taux de",
                "change actuel entre l'USD et la devise EUR. Le montant du",
                "paiement final sera soumis aux taux de change en vigueur."])
        }
        .foregroundStyle(.black)
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 8, topTrailingRadius: 8))
        .buttonStyle(.plain)
        .onAppear { selection = studio.currency }
        .accessibilityElement(children: .contain).accessibilityIdentifier("studioCurrencySheet")
    }
    private func currencyRow(_ currency: StudioCurrency, y: CGFloat, lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Button { selection = currency } label: {
                HStack {
                    Text(currency.rawValue).font(StudioFont.semibold(15.1))
                    Spacer()
                    ZStack {
                        Circle().stroke(selection == currency ? StudioPalette.pink : Color(hex: 0xCECECE), lineWidth: selection == currency ? 7 : 0.8)
                            .frame(width: selection == currency ? 14 : 20, height: selection == currency ? 14 : 20)
                    }.frame(width: 24, height: 24)
                }.frame(height: 24).contentShape(Rectangle())
            }.accessibilityIdentifier("currency-\(currency.rawValue)")
            VStack(alignment: .leading, spacing: 0) {
                ForEach(lines, id: \.self) { line in
                    Text(line).font(StudioFont.regular(12.84)).foregroundStyle(StudioPalette.secondary)
                        .fixedSize().frame(height: 17, alignment: .topLeading)
                }
            }
        }.dashboardPosition(x: 16, y: y, width: 396, height: currency == .usd ? 72 : 89, alignment: .topLeading)
    }
}

struct StudioTutorialOverlay: View {
    @Environment(\.dashboardViewport) private var viewport
    @ObservedObject var studio: StudioStore
    var close: () -> Void
    @State private var page = 0
    @State private var cardProgress: CGFloat = 0
    @State private var cardAlpha = 0.0
    @State private var cardScale = 0.0
    @State private var firstArtVisible = false
    @State private var closing = false
    @State private var finishTask: Task<Void, Never>?
    private let titles = ["Comment les récompenses\nsont-elles calculées ?", "Quand vais-je recevoir des\nrécompenses ?", "Mon contenu sera-t-il\nexaminé ?"]
    private let descriptions = [
        "Les récompenses sont déterminées par le nombre de vues admissibles et le montant des récompenses que les créateurs peuvent obtenir pour 1 000 vues. Tu peux consulter quotidiennement ton tableau de bord pour obtenir une estimation actualisée des récompenses.",
        "Tes récompenses sont calculées à la fin de chaque mois, puis elles te sont envoyées le mois suivant. Pour retirer tes récompenses, tu dois faire vérifier ton identité et configurer ton mode de paiement préféré.",
        "TikTok s'efforce de mettre en avant l'authenticité et accorde une priorité absolue à la sécurité. Nous examinerons ton contenu pour vérifier qu'il respecte les **Consignes communautaires** et les **Conditions du Programme de Récompenses pour les créateurs**. Consulte la **Politique de monétisation du contenu des créateurs** pour en savoir plus sur les critères d'éligibilité du contenu."
    ]
    private let art = ["Studio-OnboardingCalculation", "Studio-OnboardingPayment", "Studio-OnboardingReview"]
    private func bodyLines(for page: Int) -> [String] {
        switch page {
        case 0:
            return ["Les récompenses sont déterminées par le nombre", "de vues admissibles et le montant des", "récompenses que les créateurs peuvent obtenir", "pour 1 000 vues. Tu peux consulter", "quotidiennement ton tableau de bord pour obtenir", "une estimation actualisée des récompenses."]
        case 1:
            return ["Tes récompenses sont calculées à la fin de chaque", "mois, puis elles te sont envoyées le mois suivant.", "Pour retirer tes récompenses, tu dois faire vérifier", "ton identité et configurer ton mode de paiement", "préféré."]
        default:
            return ["TikTok s'efforce de mettre en avant l'authenticité", "et accorde une priorité absolue à la sécurité. Nous", "examinerons ton contenu pour vérifier qu'il", "respecte les **Consignes communautaires** et les", "**Conditions du Programme de Récompenses pour**", "**les créateurs**. Consulte la **Politique de**", "**monétisation du contenu des créateurs** pour en", "savoir plus sur les critères d'éligibilité du contenu."]
        }
    }
    var body: some View {
        GeometryReader { geometry in
            let height = min(CGFloat(521), geometry.size.height - 70)
            ZStack {
                Color.black.opacity(0.5).onTapGesture(perform: finish)
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 32).fill(.white)
                    StudioTutorialPager(selection: $page) {
                        HStack(spacing: 0) {
                            ForEach(0..<3, id: \.self) { index in tutorialPage(index) }
                        }.frame(width: 1188, height: height - 112, alignment: .topLeading)
                    }
                    .frame(width: 396, height: height - 112)
                    .accessibilityIdentifier("tutorialPager")
                    Button(action: finish) {
                        Image(systemName: "xmark").font(.system(size: 16, weight: .medium)).foregroundStyle(Color(hex: 0x555555))
                            .frame(width: 28, height: 28).background(Color(hex: 0xF1F1F1), in: Circle())
                    }.dashboardPosition(x: 344, y: 24, width: 28, height: 28).accessibilityIdentifier("closeTutorial")
                    Rectangle().fill(Color(hex: 0xE4E4E4)).frame(height: 0.333).offset(y: height - 112.666667)
                    HStack(spacing: 8.5) {
                        ForEach(0..<3, id: \.self) { index in
                            Circle().fill(index == page ? .black : Color(hex: 0xCFCFCF)).frame(width: 7.5, height: 7.5)
                                .onTapGesture { withAnimation(StudioMotion.tutorialPage) { page = index } }
                        }
                    }.dashboardPosition(x: 162, y: height - 104, width: 72, height: 8, alignment: .center)
                    Button {
                        if page < 2 { withAnimation(StudioMotion.tutorialPage) { page += 1 } } else { finish() }
                    } label: {
                        Text(page == 2 ? "Terminé" : "Suivant").font(DashboardStyle.font(17, weight: .semibold)).foregroundStyle(.white)
                            .frame(width: 340, height: 48).background(DashboardStyle.pink, in: RoundedRectangle(cornerRadius: 10))
                    }.dashboardPosition(x: 28, y: height - 76, width: 340, height: 48).accessibilityIdentifier("tutorialNext")
                }
                .frame(width: 396, height: height)
                .scaleEffect(0.9 + 0.1 * cardScale)
                .animation(StudioMotion.animation(closing ? "tutorial-scale-out" : "tutorial-scale-in"), value: cardScale)
                .opacity(cardAlpha)
                .animation(StudioMotion.animation(closing ? "tutorial-alpha-out" : "tutorial-alpha-in"), value: cardAlpha)
                .position(x: viewport.centerX, y: geometry.size.height - viewport.bottomInset - height / 2)
                .offset(y: 200 * (1 - cardProgress))
                .animation(closing ? StudioMotion.tutorialFall : StudioMotion.tutorialRise, value: cardProgress)
            }
            .accessibilityElement(children: .contain).accessibilityIdentifier("studioTutorial")
            .onAppear {
                let args = ProcessInfo.processInfo.arguments
                if let i = args.firstIndex(of: "-studio-tutorial-page"), args.indices.contains(i + 1), let n = Int(args[i + 1]) { page = min(2, max(0, n - 1)) }
                cardProgress = 1
                cardAlpha = 1
                cardScale = 1
                Task { @MainActor in
                    do { try await StudioMotion.pause(0.233333); firstArtVisible = true } catch { }
                }
            }
        }
        .buttonStyle(.plain)
    }
    private func tutorialPage(_ index: Int) -> some View {
        ZStack(alignment: .topLeading) {
            Image(art[index]).resizable().scaledToFit()
                .opacity(index == 0 && !firstArtVisible ? 0 : 1)
                .dashboardPosition(x: 84, y: 56, width: 228, height: 123.333)
            VStack(spacing: 0) {
                ForEach(titles[index].components(separatedBy: "\n"), id: \.self) { line in
                    Text(line).font(.custom("TikTokSans36pt-Bold", fixedSize: 24)).tracking(0.2266).fixedSize()
                        .frame(width: 348, height: 30, alignment: .top)
                }
            }
            .offset(x: 0.5, y: -0.416667)
            .accessibilityElement(children: .ignore).accessibilityLabel(titles[index])
            .dashboardPosition(x: 24, y: 185, width: 348, height: 64, alignment: .center)
            VStack(spacing: 0) {
                ForEach(bodyLines(for: index), id: \.self) { line in
                    tutorialBodyLine(line).fixedSize()
                        .frame(width: 340, height: 18, alignment: .top)
                }
            }.dashboardPosition(x: 28, y: 262, width: 340, height: 144, alignment: .topLeading)
                .offset(x: -0.666667, y: 0.666667)
        }.frame(width: 396, height: 409, alignment: .topLeading)
    }

    // The recording uses medium links in this paragraph. Markdown's default
    // strong emphasis resolves to the heavier Bold face and widens these lines.
    private func tutorialBodyLine(_ line: String) -> Text {
        let runs = line.components(separatedBy: "**")
        return runs.enumerated().reduce(Text("")) { text, run in
            text + Text(run.element).font(DashboardStyle.font(run.offset.isMultiple(of: 2) ? 14.3 : 14.4, weight: run.offset.isMultiple(of: 2) ? .regular : .medium))
        }
    }

    private func finish() {
        guard !closing else { return }
        closing = true
        cardProgress = 0
        cardAlpha = 0
        cardScale = 0
        finishTask = Task { @MainActor in
            do {
                try await StudioMotion.pause(0.416667)
                studio.tutorialSeen = true
                studio.showTutorial = false
                close()
            } catch { }
        }
    }
}

struct StudioInformationSheet: View {
    @Environment(\.dashboardViewport) private var viewport
    var title: String
    var message: String
    var close: () -> Void
    var body: some View {
        VStack(spacing: 18) {
            HStack {
                Spacer()
                Text(title).font(DashboardStyle.font(17, weight: .bold))
                Spacer()
                Button(action: close) { Image(systemName: "xmark").font(.system(size: 19, weight: .medium)) }
            }
            Text(message).font(DashboardStyle.font(14)).lineSpacing(3).frame(maxWidth: .infinity, alignment: .leading)
            Button("Compris", action: close).font(DashboardStyle.font(16, weight: .semibold)).foregroundStyle(.white)
                .frame(maxWidth: .infinity).frame(height: 44).background(DashboardStyle.pink, in: RoundedRectangle(cornerRadius: 8))
            Spacer(minLength: 12)
        }.padding(20).foregroundStyle(.black)
            .background(.white, in: UnevenRoundedRectangle(topLeadingRadius: 16, topTrailingRadius: 16))
    }
}

/// Fixed-size hosting avoids the page controller's late safe-area relayout.
/// UIScrollView supplies continuous finger tracking, paging and end bounce.
private struct StudioTutorialPager<Content: View>: UIViewRepresentable {
    @Environment(\.dashboardViewport) private var viewport
    @Binding var selection: Int
    @ViewBuilder var content: () -> Content
    func makeCoordinator() -> Coordinator { Coordinator(selection: $selection) }
    func makeUIView(context: Context) -> UIScrollView {
        let scroll = UIScrollView(frame: CGRect(x: 0, y: 0, width: 396, height: 409))
        scroll.isPagingEnabled = true
        scroll.alwaysBounceHorizontal = true
        scroll.showsHorizontalScrollIndicator = false
        scroll.showsVerticalScrollIndicator = false
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.automaticallyAdjustsScrollIndicatorInsets = false
        scroll.decelerationRate = .fast
        scroll.delegate = context.coordinator
        let host = UIHostingController(rootView: AnyView(content().ignoresSafeArea()))
        host.safeAreaRegions = []
        host.view.backgroundColor = .clear
        host.view.frame = CGRect(x: 0, y: 0, width: 1188, height: 409)
        scroll.addSubview(host.view)
        scroll.contentSize = CGSize(width: 1188, height: 409)
        scroll.contentOffset = CGPoint(x: 396 * selection, y: 0)
        context.coordinator.host = host
        context.coordinator.lastPage = selection
        return scroll
    }
    func updateUIView(_ scroll: UIScrollView, context: Context) {
        context.coordinator.selection = $selection
        context.coordinator.host?.rootView = AnyView(content().ignoresSafeArea())
        context.coordinator.host?.view.frame = CGRect(x: 0, y: 0, width: 1188, height: 409)
        guard !scroll.isDragging, !scroll.isDecelerating else {
            context.coordinator.lastPage = selection
            return
        }
        if context.coordinator.lastPage != selection {
            context.coordinator.lastPage = selection
            scroll.setContentOffset(CGPoint(x: 396 * selection, y: 0), animated: true)
        }
    }
    final class Coordinator: NSObject, UIScrollViewDelegate {
        var selection: Binding<Int>
        var host: UIHostingController<AnyView>?
        var lastPage = 0
        init(selection: Binding<Int>) { self.selection = selection }
        func scrollViewDidScroll(_ scroll: UIScrollView) {
            guard scroll.isDragging || scroll.isDecelerating else { return }
            let page = min(2, max(0, Int((scroll.contentOffset.x / 396).rounded())))
            guard selection.wrappedValue != page else { return }
            lastPage = page
            selection.wrappedValue = page
        }
    }
}
