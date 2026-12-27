import SwiftUI

struct StudioHelpView: View {
    @Environment(\.dashboardViewport) private var viewport
    var section = "articles"
    var initialLoading = false
    let close: () -> Void
    @State private var loadingStage = 0
    @State private var visibleArticleImages: Set<Int> = []
    @State private var articleCountsVisible = false
    @State private var searchPresented = false
    @State private var search = ""
    @State private var selectedArticle: StudioArticle?
    @State private var draft = ""
    @State private var localMessages: [String] = []
    @State private var localNotice = false
    @State private var termOffset: CGFloat = 0
    @State private var termSection = "Conditions du Programme"

    var body: some View {
        Group {
            if initialLoading && section == "terms" && loadingStage < 3 {
                termsLoading
            } else if initialLoading && section == "articles" && loadingStage < 2 {
                StudioLoadingScreen(title: loadingStage == 0 ? nil : "Articles", time: "13:53", battery: 82, phaseOffset: 0.43, back: close)
            } else if initialLoading && section == "support" && loadingStage == 0 {
                StudioLoadingScreen(time: "13:54", battery: 82, phaseOffset: 0.031667, back: close)
            } else if section == "support" { support }
            else if section == "terms" { terms }
            else { articles }
        }
        .task { await replayInitialLoading() }
        .alert("Conversation locale", isPresented: $localNotice) {
            Button("Compris", role: .cancel) { }
        } message: { Text("Ce message reste dans cette application. Aucun message n’est envoyé à l’assistance TikTok.") }
        .accessibilityElement(children: .contain).accessibilityIdentifier("studioHelp-\(section)")
    }

    private var supportIsTranslated: Bool { !initialLoading || loadingStage >= 3 }
    private var supportConversationVisible: Bool { !initialLoading || loadingStage >= 2 }

    private var termsLoading: some View {
        StudioLoadingScreen(title: loadingStage == 0 ? nil : "", time: "13:53", battery: 82, phaseOffset: 0.411667, back: close)
            .overlay(alignment: .topLeading) {
                if loadingStage >= 2 {
                    Text("Conditions du Programme de Récompenses pour les créat...")
                        .font(StudioFont.bold(13.5)).lineLimit(1)
                        .dashboardPosition(x: 50, y: 56 + viewport.topAdjustment, width: 364, height: 22)
                }
            }
    }

    @MainActor private func replayInitialLoading() async {
        guard initialLoading else { return }
        do {
            switch section {
            case "terms":
                // Source178.3117 push; chrome178.645; title180.195; body180.395.
                try await StudioMotion.pause(0.333333)
                loadingStage = 1
                try await StudioMotion.pause(1.55)
                loadingStage = 2
                try await StudioMotion.pause(0.2)
                loadingStage = 3
                // The table of contents is inserted after the first body paint.
                try await StudioMotion.pause(0.433333)
                loadingStage = 4
            case "support":
                // Blank loader→empty English chrome→conversation→French labels.
                try await StudioMotion.pause(1.4)
                loadingStage = 1
                try await StudioMotion.pause(0.8)
                loadingStage = 2
                try await StudioMotion.pause(0.15)
                loadingStage = 3
            default:
                // Article text precedes separately fetched thumbnail resources.
                try await StudioMotion.pause(0.833333)
                loadingStage = 1
                try await StudioMotion.pause(0.316667)
                loadingStage = 2
                try await StudioMotion.pause(0.15)
                articleCountsVisible = true
                try await StudioMotion.pause(0.1)
                visibleArticleImages.insert(4)
                try await StudioMotion.pause(0.1)
                visibleArticleImages.insert(1)
                try await StudioMotion.pause(0.583333)
                visibleArticleImages.insert(3)
                try await StudioMotion.pause(0.033333)
                visibleArticleImages = Set(StudioArticle.groups.flatMap { $0.articles.map(\.id) })
            }
        } catch { }
    }

    private var articles: some View {
        StudioPage(title: selectedArticle == nil ? "Articles" : "Article", time: "13:53", battery: 82,
                   background: StudioPalette.background,
                   back: { if selectedArticle != nil { selectedArticle = nil } else { close() } },
                   trailing: AnyView(Button { searchPresented.toggle() } label: {
                       Image(systemName: "magnifyingglass").font(.system(size: 22, weight: .regular)).foregroundStyle(.black)
                   }.accessibilityIdentifier("articleSearch"))) {
            ScrollView {
                if let selectedArticle {
                    VStack(alignment: .leading, spacing: 20) {
                        Text(selectedArticle.title).font(StudioFont.bold(30))
                        Image(selectedArticle.image).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 8))
                        Text(selectedArticle.summary).font(StudioFont.regular(16)).foregroundStyle(Color(hex: 0x656565))
                        Text(selectedArticle.views + " vues").font(StudioFont.regular(14)).foregroundStyle(StudioPalette.secondary)
                    }.padding(24)
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        if searchPresented {
                            TextField("Rechercher un article", text: $search)
                                .font(StudioFont.regular(16)).padding(12)
                                .background(.white, in: RoundedRectangle(cornerRadius: 8))
                                .padding(.horizontal, 16).padding(.top, 12)
                                .accessibilityIdentifier("articleSearchField")
                        }
                        ZStack(alignment: .topLeading) {
                            Text("Programme de").offset(y: 0)
                            Text("Récompenses pour les").offset(y: 38.666667)
                            Text("créateurs").offset(y: 77)
                        }
                            .font(.custom("Arial-BoldMT", fixedSize: 32))
                            .offset(y: 2.666667)
                            .frame(width: 380, height: 119.666667, alignment: .topLeading)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("Programme de Récompenses pour les créateurs")
                            .padding(.horizontal, 24).padding(.top, 22.666667)
                        Text("Crée du contenu de plus d'une minute de qualité et\nreçois des récompenses")
                            .font(StudioFont.regular(16)).foregroundStyle(Color(hex: 0x666666))
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 24).padding(.top, 3.333333).padding(.bottom, 24)
                        ForEach(StudioArticle.groups, id: \.title) { group in
                            let filtered = group.articles.filter { search.isEmpty || ($0.title + $0.summary).localizedCaseInsensitiveContains(search) }
                            if !filtered.isEmpty {
                                Text(group.title).font(StudioFont.bold(16.9)).lineSpacing(-1.333333)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .padding(.horizontal, 24).padding(.bottom, 9.333333)
                                VStack(spacing: 0) {
                                    ForEach(Array(filtered.enumerated()), id: \.element.id) { index, article in
                                        articleRow(article)
                                        if index < filtered.count - 1 {
                                            Rectangle().fill(Color(hex: 0xE2E2E2)).frame(height: 0.333).padding(.horizontal, 16)
                                        }
                                    }
                                }.background(.white, in: RoundedRectangle(cornerRadius: 8))
                                    .padding(.horizontal, 8).padding(.bottom, 18)
                            }
                        }
                    }.padding(.bottom, 30)
                }
            }.scrollIndicators(.hidden).accessibilityIdentifier("articlesScroll")
        }
    }

    private func articleRow(_ article: StudioArticle) -> some View {
        Button { selectedArticle = article } label: {
            ZStack(alignment: .topLeading) {
                Text(article.title).font(StudioFont.semibold(16)).lineLimit(2).lineSpacing(-1)
                    .fixedSize(horizontal: false, vertical: true)
                    .dashboardPosition(x: 16, y: 17, width: 270, height: 46, alignment: .topLeading)
                Text(article.summary).font(StudioFont.regular(14.5)).lineLimit(1).foregroundStyle(Color(hex: 0x686868))
                    .dashboardPosition(x: 16, y: 61.333333, width: 270, height: 21)
                ZStack(alignment: .leading) {
                    Text(article.views + " vues").font(StudioFont.regular(13.5)).foregroundStyle(Color(hex: 0x686868))
                        .opacity(!initialLoading || articleCountsVisible ? 1 : 0)
                    if initialLoading && !articleCountsVisible {
                        Rectangle().fill(Color(hex: 0xF8F8F8)).frame(width: 70, height: 17)
                    }
                }.dashboardPosition(x: 16, y: 93, width: 270, height: 20)
                Image(article.image).resizable().frame(width: 88, height: 59.3).clipShape(RoundedRectangle(cornerRadius: 4))
                    .opacity(!initialLoading || visibleArticleImages.contains(article.id) ? 1 : 0)
                    .dashboardPosition(x: 302, y: 33.666667, width: 88, height: 59.3)
            }.frame(width: 412, height: 126, alignment: .topLeading)
                .foregroundStyle(.black).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("article-\(article.id)")
    }

    private var terms: some View {
        StudioPage(title: "", time: "13:53", battery: 82, back: close) {
            ScrollViewReader { proxy in
                VStack(spacing: 0) {
                    Divider()
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            VStack(alignment: .leading, spacing: 15) {
                                Text("Conditions du\nProgramme de\nRécompenses pour les\ncréateurs")
                                    .font(.custom("TikTokSans36pt-Bold", fixedSize: 36)).foregroundStyle(Color(hex: 0x181823)).lineSpacing(-1)
                                Text("Dernière mise à jour : Avril 2025")
                                    .font(.system(size: 16)).italic().foregroundStyle(Color(hex: 0x181823))
                            }.frame(width: 380, alignment: .leading)
                                .padding(.horizontal, 24).padding(.top, 70).padding(.bottom, 109)
                                .id("terms-top")
                            if !initialLoading || loadingStage >= 4 {
                            VStack(alignment: .leading, spacing: 22) {
                                ForEach(Array(Self.termHeadings.enumerated()), id: \.offset) { index, heading in
                                    Button { withAnimation { proxy.scrollTo("term-\(index)", anchor: .top) } } label: {
                                        Text("•  " + heading).font(StudioFont.regular(16)).foregroundStyle(Color(hex: 0x47474F))
                                            .multilineTextAlignment(.leading).lineSpacing(2)
                                    }.buttonStyle(.plain)
                                }
                            }.padding(.horizontal, 28).padding(.vertical, 48).frame(width: viewport.canvasWidth, alignment: .leading)
                                .background(Color(hex: 0xF8F8F8))
                            }
                            ForEach(Array(Self.termHeadings.enumerated()), id: \.offset) { index, heading in
                                VStack(alignment: .leading, spacing: 65) {
                                    Text(heading).font(StudioFont.bold(30)).lineSpacing(-1)
                                    Text(Self.termBodies[index]).font(StudioFont.regular(17)).lineSpacing(5)
                                }.foregroundStyle(Color(hex: 0x181823)).frame(width: 380, alignment: .leading)
                                    .padding(.horizontal, 24)
                                    .padding(.top, initialLoading && loadingStage == 3 && index == 0 ? 0 : 65)
                                    .padding(.bottom, 65).id("term-\(index)")
                            }
                        }
                        .background {
                            GeometryReader { geometry in
                                Color.clear.preference(key: StudioTermsOffsetKey.self, value: geometry.frame(in: .named("termsScrollArea")).minY)
                            }
                        }
                    }
                    .coordinateSpace(name: "termsScrollArea")
                    .onPreferenceChange(StudioTermsOffsetKey.self) { termOffset = $0 }
                    .overlay(alignment: .top) {
                        if termOffset < -400 {
                            Menu {
                                ForEach(Array(Self.termHeadings.enumerated()), id: \.offset) { index, heading in
                                    Button(heading) {
                                        termSection = heading
                                        withAnimation { proxy.scrollTo("term-\(index)", anchor: .top) }
                                    }
                                }
                            } label: {
                                HStack {
                                    Text(termSection).font(StudioFont.regular(13)).lineLimit(1)
                                    Spacer()
                                    Image(systemName: "chevron.down").font(.system(size: 11))
                                }.foregroundStyle(.black).padding(.horizontal, 24).frame(height: 32).background(.white)
                            }.accessibilityIdentifier("termsSectionPicker")
                        }
                    }
                    .accessibilityIdentifier("termsScroll")
                }
            }
        }
        .overlay(alignment: .topLeading) {
            Text("Conditions du Programme de Récompenses pour les créat...")
                .font(StudioFont.bold(13.5)).lineLimit(1)
                .dashboardPosition(x: 50, y: 56 + viewport.topAdjustment, width: 364, height: 22)
                .allowsHitTesting(false)
        }
    }

    private var support: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                StudioPalette.background
                LinearGradient(colors: [Color(hex: 0xE8F6F8).opacity(0.55), Color(hex: 0xFFEAF4).opacity(0.4), .clear], startPoint: .topLeading, endPoint: .bottomTrailing)
                    .frame(width: viewport.canvasWidth, height: 180)
                VStack(spacing: 0) {
                    StudioStatusBar(time: "13:54", battery: 82)
                    HStack(spacing: 0) {
                        Button(action: close) {
                            DashboardChevron().stroke(.black, lineWidth: 2).frame(width: 8, height: 15).frame(width: 44, height: 47)
                        }.buttonStyle(.plain).accessibilityLabel("Retour").accessibilityIdentifier("studioBack")
                        Text(supportIsTranslated ? "Assistance TikTok" : "TikTok Support").font(StudioFont.bold(18)).padding(.leading, 6)
                        Spacer()
                        Button { localNotice = true } label: {
                            Image(systemName: "doc.text").font(.system(size: 21, weight: .semibold)).foregroundStyle(.black).frame(width: 44, height: 47)
                        }.buttonStyle(.plain).padding(.trailing, 6).opacity(supportIsTranslated ? 1 : 0)
                    }.frame(width: viewport.canvasWidth, height: 47)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(supportIsTranslated ? "Aujourd'hui 01:54 PM" : "Today 01:54 PM").font(StudioFont.regular(14)).foregroundStyle(Color(hex: 0x7D7D7D))
                                .frame(width: viewport.canvasWidth, height: 31, alignment: .center).padding(.top, 10)
                            (Text(supportIsTranslated ? "Les réponses sont susceptibles d'être générées par IA. Des erreurs sont donc possibles. " : "Responses may be generated by AI, so mistakes are possible. ").foregroundColor(Color(hex: 0x7D7D7D))
                             + Text(supportIsTranslated ? "En savoir plus" : "Learn More").foregroundColor(Color(hex: 0x2B5CAF)))
                                .font(StudioFont.regular(14)).multilineTextAlignment(.center)
                                .frame(width: 396, height: 42).padding(.horizontal, 16).padding(.top, 12)
                            HStack(spacing: 7) {
                                Image(systemName: "headphones").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                                    .frame(width: 18, height: 18).background(Color(hex: 0x0075DB), in: Circle())
                                Text(supportIsTranslated ? "Assistance TikTok" : "TikTok Support").font(StudioFont.regular(14)).foregroundStyle(Color(hex: 0x555555))
                            }.padding(.horizontal, 16).padding(.top, 7).padding(.bottom, 4)
                            Text(supportIsTranslated ? "Voici quelques questions fréquemment posées :" : "faqBot_chat_introDialogue2")
                                .font(StudioFont.regular(17)).frame(width: 384, alignment: .leading)
                                .padding(.horizontal, 8).frame(height: 46).background(.white, in: RoundedRectangle(cornerRadius: 10))
                                .padding(.horizontal, 16)
                            VStack(spacing: 8) {
                                ForEach(Array(Self.supportQuestions.enumerated()), id: \.offset) { index, question in
                                    Button { submitLocal(question) } label: {
                                        HStack(spacing: 12) {
                                            Text(question).font(StudioFont.semibold(16)).multilineTextAlignment(.leading)
                                            Spacer(minLength: 3)
                                            Image(systemName: "arrow.right").font(.system(size: 20, weight: .regular)).foregroundStyle(StudioPalette.pink)
                                        }.padding(.horizontal, 16).foregroundStyle(.black)
                                            .frame(width: 396, height: index < 2 ? 63 : 48)
                                            .background(.white, in: RoundedRectangle(cornerRadius: 10))
                                    }.buttonStyle(.plain).accessibilityIdentifier("supportQuestion-\(index)")
                                }
                            }.padding(.horizontal, 16).padding(.top, 8)
                            ForEach(Array(localMessages.enumerated()), id: \.offset) { _, message in
                                VStack(alignment: .trailing, spacing: 4) {
                                    Text(message).font(StudioFont.regular(15)).padding(12)
                                        .background(.white, in: RoundedRectangle(cornerRadius: 10))
                                    Text("Enregistré localement").font(StudioFont.regular(11)).foregroundStyle(StudioPalette.secondary)
                                }.frame(width: 396, alignment: .trailing).padding(.horizontal, 16).padding(.top, 14)
                            }
                        }.padding(.bottom, 100)
                    }.scrollIndicators(.hidden).opacity(supportConversationVisible ? 1 : 0)
                }
                HStack(spacing: 10) {
                    TextField(supportIsTranslated ? "Envoyer un message..." : "Send a message...", text: $draft).font(StudioFont.regular(18))
                        .onSubmit { submitDraft() }.accessibilityIdentifier("supportMessage")
                    Button(action: submitDraft) {
                        Image(systemName: draft.isEmpty ? "plus.circle" : "arrow.up.circle")
                            .font(.system(size: 23, weight: .medium)).foregroundStyle(.black)
                    }.accessibilityIdentifier("supportSend")
                }.padding(.horizontal, 12).frame(width: 396, height: 42)
                    .background(.white, in: Capsule())
                    .position(x: viewport.centerX, y: geometry.size.height - 63)
            }.frame(width: viewport.canvasWidth, height: geometry.size.height)
        }
    }

    private func submitDraft() {
        let value = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { localNotice = true; return }
        submitLocal(value)
        draft = ""
    }
    private func submitLocal(_ value: String) { localMessages.append(value); localNotice = true }

    private static let supportQuestions = [
        "Comment obtenir des récompenses en regardant des vidéos ?",
        "Qui est éligible au Programme de Récompenses pour les créateurs ?",
        "Je veux développer mon compte", "Je veux changer de région",
    ]
    private static let termHeadings = [
        "Qu'est-ce que le Programme de Récompenses pour les créateurs ?",
        "Quelles sont les conditions pour intégrer le Programme de Récompenses pour les créateurs ?",
        "Quels sont les avantages d’intégrer le Programme de Récompenses pour les créateurs ?",
        "Quelles vidéos permettent de collecter des récompenses ?",
        "Comment savoir si j'ai obtenu une Récompense ?",
        "Mon accès au Programme de Récompenses pour les créateurs peut-il être interrompu ?",
        "Confidentialité", "Des questions ?",
    ]
    private static let termBodies = [
        "Le Programme de Récompenses pour les créateurs est une nouvelle fonctionnalité de récompenses conçue pour permettre aux créateurs de monétiser leur contenu sur TikTok. Retrouve plus d'informations ici ↗.\n\nAprès avoir rejoint le Programme de Récompenses pour les créateurs et ajouté un mode de paiement, tu pourras obtenir des Récompenses de la part de TikTok.",
        "Pour rejoindre le Programme de Récompenses pour les créateurs, ton compte doit remplir les critères d’éligibilité du Programme et respecter les Conditions d’utilisation et les Consignes communautaires de TikTok.",
        "Le Programme de Récompenses pour les créateurs permet aux créateurs de monétiser leur contenu sur TikTok.",
        "• Le contenu n'est pas une vidéo Duo ou Collage ;\n\n• Le contenu n'est pas d'une vidéo en mode photo ;\n\n• Le contenu n'est pas une annonce publicitaire, une promotion rémunérée ou un contenu sponsorisé ;\n\n• Le contenu est original et entièrement produit par le créateur et/ou qui ajoute de nouveaux éléments à un contenu préexistant ;\n\n• Le contenu est de haute qualité, tel que déterminé par TikTok à sa seule discrétion ; et\n\n• Le contenu n'enfreint pas les présentes Conditions du Programme de Récompenses pour les créateurs, les Conditions d'utilisation, les Consignes communautaires, la Politique en matière de droits d'auteur, ni aucunes autres conditions ou politiques de la Plateforme pouvant s'appliquer.",
        "Consulte ton tableau de bord du Programme de Récompenses pour les créateurs pour voir tes récompenses estimées et les informations relatives à tes vidéos.",
        "Tu peux quitter le Programme de Récompenses pour les créateurs en nous contactant à l'aide de la fonctionnalité Commentaires ↗.",
        "Toutes les informations nous concernant ou qui concernent nos affiliées ou nos produits (y compris la Plateforme et le Programme) qui te sont communiquées dans le cadre de ce Programme et qui ne sont pas publiques sont des informations confidentielles de TikTok (les « Informations confidentielles »).\n\nLes détails relatifs aux récompenses, aux indicateurs utilisés dans les rapports ou toutes autres informations non-publiques contenues dans ce Programme ou obtenues en lien avec ta participation sont confidentiels.",
        "Tu peux nous contacter à l'aide de la fonctionnalité Commentaires ↗.",
    ]
}

private struct StudioTermsOffsetKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

private struct StudioArticle: Identifiable {
    let id: Int
    let title: String
    let summary: String
    let views: String
    let image: String
    static let groups: [(title: String, articles: [StudioArticle])] = [
        ("Qu'est-ce que le Programme de Récompenses\npour les créateurs ?", [
            StudioArticle(id: 1, title: "Programme de récompenses pour les créateurs", summary: "Si tu es passionné(e) par la création de...", views: "16.6M", image: "Studio-Article01"),
            StudioArticle(id: 2, title: "Obtenir de nouveaux paiements grâce à la Récompense suppléme...", summary: "Voici une nouvelle façon de compléter t...", views: "923.8K", image: "Studio-Article02"),
            StudioArticle(id: 3, title: "Comprendre la valeur commerciale du public dans le cadre du Progra...", summary: "Dans le Programme de récompenses po...", views: "130.3K", image: "Studio-Article03"),
        ]),
        ("Comment s'inscrire ?", [
            StudioArticle(id: 4, title: "Qui peut participer au Programme de récompenses pour les créateur...", summary: "Le Programme de récompenses pour le...", views: "1.3M", image: "Studio-Article04"),
            StudioArticle(id: 5, title: "Adhérer au Programme de récompenses pour les créateurs", summary: "Prêt(e) à recevoir des récompenses pou...", views: "1.3M", image: "Studio-Article05"),
        ]),
        ("Comment les récompenses sont-elles\ncalculées ?", [
            StudioArticle(id: 6, title: "Tirer ton épingle du jeu grâce au Programme de récompenses pour...", summary: "Le Programme de récompenses pour le...", views: "2.4M", image: "Studio-Article06"),
            StudioArticle(id: 7, title: "Découvrir le tableau de bord du Programme de récompenses pour...", summary: "Lorsque tu rejoins le Programme de réc...", views: "1.6M", image: "Studio-Article07"),
            StudioArticle(id: 8, title: "Stratégie de contenu vidéo plus long", summary: "Tout le monde peut créer des vidéos pl...", views: "1.1M", image: "Studio-Article08"),
            StudioArticle(id: 9, title: "Analyse des recherches pour les créateurs", summary: "Découvre Analyse des recherches pour l...", views: "2.1M", image: "Studio-Article09"),
            StudioArticle(id: 10, title: "Comprendre ton public et la faire participer", summary: "Un aspect important pour les créateurs...", views: "289.9K", image: "Studio-Article10"),
            StudioArticle(id: 15, title: "Comprendre la valeur commerciale du public dans le cadre du Progra...", summary: "Dans le Programme de récompenses po...", views: "130.3K", image: "Studio-Article03"),
        ]),
        ("FAQ", [
            StudioArticle(id: 11, title: "Quelles sont les vidéos éligibles au Programme de récompenses pour...", summary: "Maintenant que tu as rejoint le Program...", views: "1.1M", image: "Studio-Article11"),
            StudioArticle(id: 12, title: "Qu'est-ce qui est considéré comme une vue admissible ?", summary: "Afin que tout soit parfaitement clair, voi...", views: "711.3K", image: "Studio-Article12"),
            StudioArticle(id: 13, title: "Les vues de mes vidéos, le nombre de followers ou l'engagement ser...", summary: "Non. Les performances et les followers...", views: "532.9K", image: "Studio-Article13"),
            StudioArticle(id: 14, title: "Réponses aux questions fréquentes sur le Programme de récompense...", summary: "Prêt(e) à rejoindre le Programme de réc...", views: "406.9K", image: "Studio-Article14"),
        ]),
    ]
}
