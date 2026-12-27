import SwiftUI

enum StudioQualityCategory: String, CaseIterable, Identifiable {
    case crafted, engaging, specialist
    var id: String { rawValue }
    var title: String {
        switch self {
        case .crafted: return "Contenu bien conçu"
        case .engaging: return "Contenu attrayant"
        case .specialist: return "Contenu spécialisé"
        }
    }
    var detailTitle: String {
        switch self {
        case .crafted: return "Montage professionnel"
        case .engaging: return "Narration suscitant l'engagement"
        case .specialist: return "Expertise spécialisée"
        }
    }
    var symbol: String {
        switch self {
        case .crafted: return "sparkles.rectangle.stack.fill"
        case .engaging: return "heart.fill"
        case .specialist: return "play.rectangle.on.rectangle.fill"
        }
    }
    var summary: String {
        switch self {
        case .crafted:
            return "Vidéos de plus de 1 minute de haute qualité qui montrent une attention particulière aux détails dans le processus de création."
        case .engaging:
            return "Des vidéos de plus de 1 minute captivantes qui trouvent écho chez les spectateur(trice)s et les inspirent."
        case .specialist:
            return "Des vidéos de plus de 1 minute approfondies qui se concentrent sur un thème ou une expertise en particulier."
        }
    }
    var introduction: String {
        switch self {
        case .crafted:
            return "Utilise des plans stables sous différents angles et assure-toi d'enregistrer avec un son clair et synchronisé."
        case .engaging:
            return "Assure-toi que la narration est intéressante, utile ou informative."
        case .specialist:
            return "Partage tes connaissances avec d'autres personnes."
        }
    }
    var tips: [String] {
        switch self {
        case .crafted:
            return ["Rédige à l'avance les points essentiels pour toi.",
                    "Utilise un éventail varié d'angles de caméra et d'illustrations.",
                    "Procure-toi un équipement professionnel pour optimiser l'éclairage, le son et la qualité de l'image."]
        case .engaging:
            return ["Capte l'attention des spectateurs dès les 3 premières secondes avec une question ou un fait surprenant.",
                    "Crée une histoire avec un début, un milieu et une fin.",
                    "Utilise une voix authentique et des anecdotes personnelles pour instaurer un climat de confiance avec ton public."]
        case .specialist:
            return ["Concentre-toi sur un ou deux sujets que tu connais vraiment bien.",
                    "Publie régulièrement, pour que tes followers sachent quand s'attendre à du nouveau contenu.",
                    "Cite des sources crédibles et appuie tes affirmations avec des données ou une expérience pratique."]
        }
    }
    var examples: [StudioQualityExample] {
        switch self {
        case .crafted:
            return [.init(id: "seth", creator: "Seth", title: "TikTok is now encouraging creators to make high quality content"),
                    .init(id: "mathias", creator: "Mathias Morte", title: "Next Challenge: making High-Quality content"),
                    .init(id: "dan", creator: "Dan Bui", title: "Ramen if it was Bengali 🇧🇩 Doi Maa")]
        case .engaging:
            return [.init(id: "timothy", creator: "Timothy Paul", title: "This is how I create High-Quality Content"),
                    .init(id: "matt", creator: "Matt Green", title: "Don't ever let me wire a plug for you"),
                    .init(id: "chloe", creator: "chloe jade travels", title: "Flying in the Singapore Airlines First Class")]
        case .specialist:
            return [.init(id: "ashley", creator: "ashley", title: "It could be great for making veins more visible"),
                    .init(id: "kit", creator: "Kit Lazer", title: "The highest grossing movies are surprising"),
                    .init(id: "lucie", creator: "Lucie Colebeck", title: "Male Gymnast Tries Women's Gymnastics")]
        }
    }
}

struct StudioQualityExample: Identifiable {
    let id: String
    let creator: String
    let title: String
    var asset: String { "StudioQuality-" + id }
}

/// Example thumbnails are the supplied videos' actual editorial artwork. The
/// page, scrolling, tabs, text, buttons and navigation remain native controls.
struct StudioQualityExamples: View {
    @Environment(\.dashboardViewport) private var viewport
    let category: StudioQualityCategory
    var leading: CGFloat = 16
    var thumbnailsVisible = true
    var visibleExampleIDs: Set<String>? = nil
    @State private var selectedExample: StudioQualityExample?

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(category.examples) { example in
                    Button { selectedExample = example } label: {
                        let imageVisible = thumbnailsVisible && (visibleExampleIDs?.contains(example.id) ?? true)
                        ZStack(alignment: .bottomLeading) {
                            if !imageVisible {
                                LinearGradient(colors: [.white, .white, Color(hex: 0x777777)], startPoint: .top, endPoint: .bottom)
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(example.title).font(StudioFont.semibold(14)).lineLimit(3)
                                    Text(example.creator).font(StudioFont.regular(13)).lineLimit(1)
                                }.foregroundStyle(.white).padding(8)
                            }
                            Image(example.asset).resizable().interpolation(.high).opacity(imageVisible ? 1 : 0)
                        }
                        .frame(width: 150, height: 200)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(example.title), \(example.creator)")
                    .accessibilityIdentifier("qualityExample-\(example.id)")
                }
            }.padding(.horizontal, leading)
        }
        .scrollIndicators(.hidden)
        .frame(height: 200)
        .id(category)
        .sheet(item: $selectedExample) { example in
            StudioQualityExamplePreview(example: example)
        }
    }
}

private struct StudioQualityExamplePreview: View {
    @Environment(\.dashboardViewport) private var viewport
    let example: StudioQualityExample
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            Image(example.asset).resizable().scaledToFit()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityLabel("Aperçu de \(example.title), \(example.creator)")
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white).frame(width: 44, height: 44)
                    .background(.black.opacity(0.55), in: Circle())
            }.padding(12).accessibilityLabel("Fermer l'aperçu")
        }
    }
}

struct StudioQualityView: View {
    @Environment(\.dashboardViewport) private var viewport
    var initialLoading = false
    var close: () -> Void
    @State private var loadingStage = 0

    var body: some View {
        Group {
            if initialLoading && loadingStage == 0 {
                StudioLoadingScreen(time: "13:52", battery: 82, phaseOffset: 0.426667, back: close)
            } else {
                content
            }
        }
        .task {
            guard initialLoading else { return }
            do {
                // PTS144.7267 push onset; body146.0267; images146.0433.
                try await StudioMotion.pause(1.3)
                loadingStage = 1
                try await StudioMotion.pause(1.0 / 60.0)
                loadingStage = 2
            } catch { }
        }
    }

    private var content: some View {
        StudioPage(title: "", time: "13:52", battery: 82, background: StudioPalette.background, back: close) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ZStack(alignment: .topLeading) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Vitrines de").fixedSize(horizontal: false, vertical: true)
                                .frame(height: 38.333333, alignment: .topLeading)
                            Text("créateur(trice)s").fixedSize(horizontal: false, vertical: true)
                                .frame(height: 41.666667, alignment: .topLeading)
                        }
                        .font(.custom("TikTokSans36pt-Bold", fixedSize: 32))
                        .dashboardPosition(x: 0, y: -1.333333, width: 380, height: 80, alignment: .topLeading)
                        Text("Pour t'aider à comprendre ce qu'est un contenu de haute qualité et à atteindre les 3 critères de récompense pour les vidéos de plus d'une minute, tu peux te référer à ces créateurs.")
                            .font(StudioFont.regular(16)).lineSpacing(3.2)
                            .fixedSize(horizontal: false, vertical: true)
                            .dashboardPosition(x: 0, y: 94.333333, width: 380, height: 100, alignment: .topLeading)
                    }
                    .frame(width: 380, height: 197)
                    .padding(.horizontal, 8)
                    .padding(.bottom, 0)
                    ForEach(StudioQualityCategory.allCases) { category in
                        qualitySection(category)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 36)
            }.scrollIndicators(.hidden)
        }
        .accessibilityElement(children: .contain).accessibilityIdentifier("studioQualityPage")
    }

    private func qualitySection(_ category: StudioQualityCategory) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topLeading) {
                HStack(spacing: 8) {
                    StudioQualitySymbol(category: category).frame(width: 20, height: 20)
                    Text(category.detailTitle).font(StudioFont.bold(16.9)).lineLimit(1)
                }
                .dashboardPosition(x: 16, y: 14, width: 364, height: 24)
                Text(category.introduction)
                    .font(StudioFont.regular(13.333333)).foregroundStyle(Color(hex: 0x707070))
                    .lineSpacing(1).fixedSize(horizontal: false, vertical: true)
                    .dashboardPosition(x: 16, y: 44.333333, width: category == .crafted ? 368 : 364, height: category == .specialist ? 18.666667 : 36, alignment: .topLeading)
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(category.tips.enumerated()), id: \.element) { index, tip in
                        HStack(alignment: .top, spacing: 6.333333) {
                            Circle().fill(Color(hex: 0x707070)).frame(width: 5.333333, height: 5.333333)
                                .offset(y: 5.333333)
                                .frame(width: 8, height: 18.333333, alignment: .topLeading)
                            Text(tip).font(StudioFont.regular(13.333333)).lineSpacing(1)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(height: tipHeight(category, index: index), alignment: .topLeading)
                    }
                }
                .foregroundStyle(Color(hex: 0x707070))
                .dashboardPosition(x: 16, y: category == .specialist ? 69.666667 : 87, width: 364, height: category == .crafted ? 104.333333 : 123, alignment: .topLeading)
            }
            .frame(width: 396, height: textHeight(category))
            StudioQualityExamples(category: category, leading: 8, thumbnailsVisible: !initialLoading || loadingStage >= 2)
                .padding(.bottom, 8)
        }
        .frame(width: 396, alignment: .leading)
        .background(.white, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityIdentifier("qualitySection-\(category.id)")
    }

    private func textHeight(_ category: StudioQualityCategory) -> CGFloat {
        switch category {
        case .crafted: return 206
        case .engaging: return 224.666667
        case .specialist: return 206.666667
        }
    }

    private func tipHeight(_ category: StudioQualityCategory, index: Int) -> CGFloat {
        switch category {
        case .crafted: return index == 0 ? 18.333333 : 36.666667
        case .engaging: return [37, 18.333333, 55.666667][index]
        case .specialist: return 37
        }
    }
}

struct StudioQualitySymbol: View {
    @Environment(\.dashboardViewport) private var viewport
    let category: StudioQualityCategory
    var body: some View {
        Group {
            switch category {
            case .crafted, .engaging:
                StudioQualityRecordedSymbol(category: category)
                    .fill(.black, style: FillStyle(eoFill: true))
            case .specialist:
                Image(systemName: "play.rectangle.on.rectangle.fill")
                    .font(.system(size: 18, weight: .semibold))
            }
        }.foregroundStyle(.black).accessibilityHidden(true)
    }
}

/// Measured contours of the two 20-point badges in the supplied quality page.
/// Closed vector paths preserve the original cutouts and remain resolution independent.
private struct StudioQualityRecordedSymbol: Shape {
    let category: StudioQualityCategory

    func path(in rect: CGRect) -> Path {
        let contours = category == .crafted ? Self.crafted : Self.engaging
        var result = Path()
        for contour in contours {
            result.addLines(contour.map { point in
                CGPoint(x: rect.minX + point.x * rect.width / 20,
                        y: rect.minY + point.y * rect.height / 20)
            })
            result.closeSubpath()
        }
        return result
    }

    private static let crafted: [[CGPoint]] = [
        [
            CGPoint(x: 8.8333, y: 1.1369), CGPoint(x: 10.8333, y: 1.1089), CGPoint(x: 12.1667, y: 1.3835),
            CGPoint(x: 14.5, y: 2.9789), CGPoint(x: 17.1667, y: 3.6745), CGPoint(x: 17.8333, y: 4.1387),
            CGPoint(x: 18.6659, y: 5.1667), CGPoint(x: 19.3128, y: 7.5), CGPoint(x: 19.4306, y: 9.8333),
            CGPoint(x: 19.2786, y: 12.5), CGPoint(x: 18.9887, y: 13.8333), CGPoint(x: 18.5138, y: 14.8333),
            CGPoint(x: 17.8333, y: 15.6582), CGPoint(x: 16.8333, y: 16.3455), CGPoint(x: 14.8333, y: 16.9015),
            CGPoint(x: 11.1667, y: 17.2344), CGPoint(x: 5.5, y: 16.9453), CGPoint(x: 3.8333, y: 16.6417),
            CGPoint(x: 2.8484, y: 16.1667), CGPoint(x: 2.0118, y: 15.5), CGPoint(x: 1.3161, y: 14.5),
            CGPoint(x: 0.731, y: 12.5), CGPoint(x: 0.5804, y: 9.8333), CGPoint(x: 0.7261, y: 7.1667),
            CGPoint(x: 1.3372, y: 5.1667), CGPoint(x: 2.1667, y: 4.1455), CGPoint(x: 2.8333, y: 3.6767),
            CGPoint(x: 5.5, y: 2.9799), CGPoint(x: 7.1667, y: 1.7388),
        ],
        [
            CGPoint(x: 9.8333, y: 5.1946), CGPoint(x: 10.1667, y: 5.1926), CGPoint(x: 10.3519, y: 5.5),
            CGPoint(x: 11.0878, y: 7.8333), CGPoint(x: 11.5, y: 8.3169), CGPoint(x: 14.4765, y: 9.5),
            CGPoint(x: 14.4741, y: 9.8333), CGPoint(x: 14.1667, y: 10.017), CGPoint(x: 11.8333, y: 10.7576),
            CGPoint(x: 11.3516, y: 11.1667), CGPoint(x: 10.1667, y: 14.1432), CGPoint(x: 9.8333, y: 14.1477),
            CGPoint(x: 9.6464, y: 13.8333), CGPoint(x: 9.1852, y: 12.1667), CGPoint(x: 8.5, y: 11.0148),
            CGPoint(x: 5.5236, y: 9.8333), CGPoint(x: 5.5213, y: 9.5), CGPoint(x: 5.8333, y: 9.3131),
            CGPoint(x: 8.1667, y: 8.5788), CGPoint(x: 8.6543, y: 8.1667),
        ],
        [
            CGPoint(x: 15.1667, y: 6.0452), CGPoint(x: 15.8333, y: 5.9741), CGPoint(x: 16.3824, y: 6.5),
            CGPoint(x: 16.3326, y: 7.1667), CGPoint(x: 15.8333, y: 7.571), CGPoint(x: 15.1667, y: 7.403),
            CGPoint(x: 14.7852, y: 6.8333),
        ],
    ]

    private static let engaging: [[CGPoint]] = [
        [
            CGPoint(x: 4.5, y: 2.1129), CGPoint(x: 5.8333, y: 1.9257), CGPoint(x: 7.1667, y: 2.0175),
            CGPoint(x: 8.1667, y: 2.3857), CGPoint(x: 9.8333, y: 3.7245), CGPoint(x: 10.1667, y: 3.7298),
            CGPoint(x: 11.1667, y: 2.8125), CGPoint(x: 12.5, y: 2.1126), CGPoint(x: 13.8333, y: 1.9266),
            CGPoint(x: 15.1667, y: 2.0165), CGPoint(x: 16.1667, y: 2.3959), CGPoint(x: 17.5, y: 3.3844),
            CGPoint(x: 18.8631, y: 5.5), CGPoint(x: 19.1529, y: 7.5), CGPoint(x: 18.9465, y: 9.1667),
            CGPoint(x: 17.9343, y: 11.5), CGPoint(x: 16.1667, y: 13.74), CGPoint(x: 13.8333, y: 15.9429),
            CGPoint(x: 10.1667, y: 18.3455), CGPoint(x: 9.5, y: 18.1731), CGPoint(x: 7.5, y: 16.9459),
            CGPoint(x: 4.9349, y: 14.8333), CGPoint(x: 2.748, y: 12.5), CGPoint(x: 1.3904, y: 10.1667),
            CGPoint(x: 0.8422, y: 7.5), CGPoint(x: 1.1413, y: 5.5), CGPoint(x: 2.3837, y: 3.5),
        ],
        [
            CGPoint(x: 6.5, y: 6.0799), CGPoint(x: 7.1667, y: 5.8759), CGPoint(x: 7.5, y: 5.9793),
            CGPoint(x: 7.9106, y: 6.5), CGPoint(x: 7.9418, y: 7.5), CGPoint(x: 7.5, y: 8.2301),
            CGPoint(x: 6.8333, y: 8.3032), CGPoint(x: 6.3318, y: 7.8333), CGPoint(x: 6.3005, y: 6.5),
        ],
        [
            CGPoint(x: 12.5, y: 5.9802), CGPoint(x: 13.1667, y: 5.9181), CGPoint(x: 13.5892, y: 6.1667),
            CGPoint(x: 13.6912, y: 6.5), CGPoint(x: 13.6674, y: 7.8333), CGPoint(x: 13.1667, y: 8.3054),
            CGPoint(x: 12.5, y: 8.2335), CGPoint(x: 12.0618, y: 7.5), CGPoint(x: 12.0819, y: 6.5),
        ],
        [
            CGPoint(x: 7.1667, y: 10.1326), CGPoint(x: 12.5, y: 10.0785), CGPoint(x: 13.5, y: 10.3309),
            CGPoint(x: 13.6917, y: 11.1667), CGPoint(x: 13.1667, y: 12.1407), CGPoint(x: 12.1667, y: 12.9298),
            CGPoint(x: 10.8333, y: 13.3048), CGPoint(x: 9.1667, y: 13.2906), CGPoint(x: 7.8333, y: 12.9276),
            CGPoint(x: 7.1667, y: 12.5089), CGPoint(x: 6.5, y: 11.7254), CGPoint(x: 6.3388, y: 10.5),
        ],
    ]
}
