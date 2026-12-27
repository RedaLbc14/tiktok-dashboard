import SwiftUI

struct DashboardView: View {
    @ObservedObject var store: RewardsStore
    @ObservedObject var studio: StudioStore
    var toggleNovemberDemo: () -> Void = {}
    var body: some View {
        GeometryReader { safeGeometry in
            GeometryReader { fullGeometry in
                DashboardCanvas(store: store, studio: studio, toggleNovemberDemo: toggleNovemberDemo)
                    .environment(\.dashboardViewport, DashboardViewport(size: fullGeometry.size, safeAreaInsets: safeGeometry.safeAreaInsets))
            }.ignoresSafeArea()
        }
    }
}

private struct DashboardCanvas: View {
    @Environment(\.dashboardViewport) private var viewport
    @Environment(\.displayScale) private var displayScale
    @ObservedObject var store: RewardsStore
    @ObservedObject var studio: StudioStore
    let toggleNovemberDemo: () -> Void
    @State private var activeSheet: DashboardSheet?
    @State private var lastSheet: DashboardSheet = .month
    @State private var debugPresented = false
    @State private var menuPresented = false
    @State private var currencyPresented = false
    @State private var details: DashboardDetails?
    @State private var information: String?
    @State private var tutorialPresented = false
    @State private var selectedVideo: StudioVideo?
    @State private var tipsExpanded: Bool
    @State private var comparisonOpacity = 0.5
    @State private var comparisonReference = "Auto"
    @StateObject private var periodMotion = StudioPeriodMotion()
    @State private var destinationLoads = false
    @State private var performanceOpening = StudioPerformanceOpening()
    @State private var performanceOpeningToken: StudioPerformanceOpening.Token?
    @State private var routeMoving = false
    @State private var routeTask: Task<Void, Never>?
    @State private var mainLoadTask: Task<Void, Never>?
    @State private var mainLoadPhase = 3
    @State private var mainWelcomeVisible = true
    @State private var homeToDashboard = false
    @State private var entryProgress: CGFloat = 0
    @State private var replayTask: Task<Void, Never>?
    @State private var recordedClockTime: String?

    init(store: RewardsStore, studio: StudioStore, toggleNovemberDemo: @escaping () -> Void) {
        self.store = store
        self.studio = studio
        self.toggleNovemberDemo = toggleNovemberDemo
        _tipsExpanded = State(initialValue: !store.isNovemberDemo)
    }

    var body: some View {
        GeometryReader { geometry in
            let scale = viewport.scale
            let height = viewport.logicalHeight
            ZStack(alignment: .topLeading) {
                DashboardStyle.background
                Group {
                    if viewport.canvasWidth >= 440 {
                        StudioPerformanceMainSurface(navigation: performanceOpening.navigation) {
                            mainDashboard(height: height)
                        }
                    } else {
                        mainDashboard(height: height)
                    }
                }
                .overlay(Color.black.opacity(details != nil && !nativePerformanceNavigation ? 0.1 : 0).allowsHitTesting(false))
                .clipShape(RoundedRectangle(cornerRadius: routeMoving && !nativePerformanceNavigation ? viewport.pageCornerRadius : 0, style: .continuous))
                .offset(x: homeToDashboard ? viewport.canvasWidth * (1 - entryProgress) : (details != nil && !nativePerformanceNavigation ? (-0.3 * viewport.canvasWidth) : 0))
                .zIndex(homeToDashboard ? 11 : 0)
                .allowsHitTesting(details == nil && mainLoadPhase >= 2)
                .accessibilityHidden(details != nil)
                if activeSheet != nil {
                    Color.black.opacity(128.0 / 255.0)
                        .onTapGesture { dismissSheet() }
                        .accessibilityLabel("Fermer le sélecteur")
                        .transition(StudioMotion.dimmer)
                }
                StudioBottomPresenter(presented: activeSheet != nil, height: (activeSheet ?? lastSheet) == .month ? 342 : min(viewport.calendarSheetHeight, height - 100)) {
                    if (activeSheet ?? lastSheet) == .month {
                        MonthSelectionSheet(store: store, close: dismissSheet)
                    } else {
                        DateRangeSheet(store: store, close: dismissSheet)
                    }
                }
                if let destination = details {
                    destinationView(destination)
                        .environment(\.studioMovingChrome, routeMoving)
                        .frame(width: viewport.canvasWidth, height: height)
                        .background(nativePerformanceNavigation ? Color.clear : DashboardStyle.background)
                        .transition(nativePerformanceNavigation ? .identity : StudioMotion.cover)
                        .offset(x: homeToDashboard ? (-0.3 * viewport.canvasWidth) * entryProgress : 0)
                        .zIndex(30)
                }
                if menuPresented {
                    Color.black.opacity(128.0 / 255.0).onTapGesture(perform: dismissSettings)
                        .transition(StudioMotion.dimmer).zIndex(11)
                }
                StudioBottomPresenter(presented: menuPresented, height: studio.currency == .usd ? 378 : 395) {
                    StudioSettingsSheet(studio: studio, close: dismissSettings, open: { id in
                        if let destination = DashboardDetails(rawValue: id) { openDestination(destination) }
                    }, chooseCurrency: {
                        withAnimation(StudioMotion.animation("currency-open")) { currencyPresented = true }
                    })
                    .allowsHitTesting(!currencyPresented && details == nil)
                    .accessibilityHidden(currencyPresented || details != nil)
                }.offset(x: details != nil ? (-0.3 * viewport.canvasWidth) : 0).zIndex(12)
                if currencyPresented {
                    Color.black.opacity(128.0 / 255.0)
                        .onTapGesture { withAnimation(StudioMotion.sheetFall) { currencyPresented = false } }
                        .transition(StudioMotion.dimmer).zIndex(12.5)
                }
                StudioBottomPresenter(presented: currencyPresented, height: 273) {
                    StudioCurrencySheet(studio: studio) {
                        withAnimation(StudioMotion.sheetFall) { currencyPresented = false }
                    }
                }.zIndex(13)
                if let information {
                    Color.black.opacity(0.5).onTapGesture { self.information = nil }
                        .transition(StudioMotion.dimmer)
                    StudioInformationSheet(title: "Informations", message: information, close: { self.information = nil })
                        .frame(width: viewport.canvasWidth, height: viewport.sheetHeight(280)).position(x: viewport.centerX, y: height - viewport.sheetHeight(280) / 2)
                        .zIndex(13)
                }
                if tutorialPresented || studio.showTutorial {
                    StudioTutorialOverlay(studio: studio, close: { tutorialPresented = false })
                        .frame(width: viewport.canvasWidth, height: height).zIndex(14)
                }
                if studio.profile != .original && (menuPresented || tutorialPresented || studio.showTutorial || information != nil) {
                    StudioStatusBar(time: referenceClockTime, battery: studio.profile == .empty ? 82 : 81,
                                    recording: store.referenceStatusBar, light: menuPresented,
                                    recordingColor: Color(hex: menuPresented ? 0xEF3D42 : 0xEC3338))
                        .frame(width: viewport.canvasWidth, height: 44).allowsHitTesting(false).zIndex(15)
                }
                if routeMoving {
                    StudioStatusBar(time: movingClockTime, battery: studio.profile == .empty ? 82 : 81)
                        .frame(width: viewport.canvasWidth, height: 44).allowsHitTesting(false).zIndex(50)
                }
                if store.showComparison {
                    Image("Reference-\(referenceImageKey)")
                        .resizable().frame(width: viewport.canvasWidth, height: 926)
                        .mask {
                            VStack(spacing: 0) {
                                Color.clear.frame(height: 44)
                                Rectangle().frame(height: 848)
                                Color.clear.frame(height: 34)
                            }
                        }
                        .opacity(comparisonOpacity)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    VStack(spacing: 5) {
                        HStack {
                            Text("Référence \(Int(comparisonOpacity * 100)) %").font(.system(size: 12, weight: .semibold))
                            Spacer()
                            Button { store.showComparison = false } label: { Image(systemName: "xmark.circle.fill") }
                        }
                        HStack {
                            Picker("Capture", selection: $comparisonReference) {
                                ForEach(["Auto", "march", "october", "year", "day1", "day10", "day18", "day29", "april", "july", "calendar", "calendar7", "calendar30", "picker", "studio-dashboard", "studio-year", "studio-settings", "studio-tutorial1", "studio-tutorial2", "studio-tutorial3", "studio-balance", "studio-videos", "studio-performance", "studio-setup", "studio-document", "studio-prepare", "studio-exit", "studio-articles"], id: \.self) { Text($0).tag($0) }
                            }.labelsHidden().frame(width: 100)
                            Slider(value: $comparisonOpacity, in: 0...1).tint(.white)
                        }
                    }.foregroundStyle(.white).padding(10).frame(width: 300)
                        .background(.black.opacity(0.82), in: RoundedRectangle(cornerRadius: 12))
                        .position(x: viewport.centerX, y: height - 65)
                }
            }
            .frame(width: viewport.canvasWidth, height: height)
            .scaleEffect(scale, anchor: .topLeading)
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
            .environment(\.dashboardViewport, viewport)
        }
        .ignoresSafeArea()
        .sheet(isPresented: $debugPresented) {
            DebugEditor(store: store, studio: studio, close: { debugPresented = false },
                        toggleNovemberDemo: toggleNovemberDemo)
        }
        .onAppear {
            if !store.isNovemberDemo { applyLaunchArguments() }
            periodMotion.remember(store)
            let args = ProcessInfo.processInfo.arguments
            if args.contains("-studio-motion-main") || (!args.contains(where: { $0.hasPrefix("-studio-") || $0.hasPrefix("-reference-") })) {
                startDashboardLoading()
            }
        }
        .onChange(of: store.period) { _, _ in periodMotion.sync(store) }
        .onChange(of: store.selectedMonth) { _, _ in periodMotion.sync(store) }
        .onChange(of: store.selectedYear) { _, _ in periodMotion.sync(store) }
        .onChange(of: store.customStart) { _, _ in periodMotion.sync(store) }
        .onChange(of: store.customEnd) { _, _ in periodMotion.sync(store) }
        .onChange(of: store.entries) { _, _ in periodMotion.sync(store) }
        .onChange(of: store.effectiveReferenceDate) { _, _ in periodMotion.sync(store) }
        .onDisappear { routeTask?.cancel(); mainLoadTask?.cancel(); replayTask?.cancel(); periodMotion.cancel() }
    }

    private var navigation: some View {
        ZStack(alignment: .topLeading) {
            Button { debugPresented = true } label: {
                DashboardChevron().stroke(.black, style: StrokeStyle(lineWidth: 2, lineCap: .square))
                    .frame(width: 8, height: 15)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).position(x: 22, y: 25)
                .accessibilityLabel("Retour · Mode debug")
                .accessibilityIdentifier("dashboardBackDebug")
            VStack(spacing: -1) {
                Text("Programme de Récompenses p...")
                    .font(DashboardStyle.font(15.083333, weight: .bold))
                    .lineLimit(1)
                    .fixedSize()
                    .offset(y: viewport.canvasWidth >= 440 ? -0.1 : -0.433333)
                Text("Dernière mise à jour : \(store.shortReferenceDate)")
                    .font(.custom("TikTokSans12pt-SemiBold", fixedSize: 11))
                    .foregroundStyle(Color(hex: 0xA1A1A1))
                    .offset(y: 0.1)
            }
            .frame(width: 300, height: 37)
            .position(x: viewport.centerX, y: 25.333)
            Button { presentSettings() } label: {
                VStack(spacing: 4) {
                    ForEach(0..<3, id: \.self) { _ in Rectangle().fill(.black).frame(width: 19, height: 1.8) }
                }.frame(width: 44, height: 44).contentShape(Rectangle())
            }.position(x: viewport.trailing(400), y: 25)
                .accessibilityLabel("Menu")
                .accessibilityIdentifier("dashboardMenu")
        }
    }

    private var rewardsCard: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 8).fill(.white)
            HStack(spacing: 8) {
                periodPill(
                    "Par mois", width: 248.0 / 3, selected: store.period == .month,
                    textOffset: CGSize(width: 0, height: 1.0 / 3),
                    selectedTrailingInset: viewport.canvasWidth >= 440 ? 1 / displayScale : 0
                ) { periodMotion.select(store) { store.period = .month } }
                periodPill("Par an", width: 200.0 / 3, selected: store.period == .year, textOffset: CGSize(width: -1.0 / 3, height: 0)) { periodMotion.select(store) { store.period = .year } }
                periodPill("Personnalisé", width: 380.0 / 3, selected: store.period == .custom, chevron: true, textOffset: CGSize(width: -5.0 / 3, height: 0)) { presentSheet(.dates) }
            }.dashboardPosition(x: 16, y: 16, width: 300, height: 32)
                .opacity(periodMotion.loading ? 0.7 : 1)

            HStack(spacing: 5) {
                Text(store.period == .month ? "Récompenses estimées" : "Total des récompenses")
                    .font(DashboardStyle.font(16, weight: .bold))
                    .fixedSize()
                Button {
                    information = store.isNovemberDemo
                        ? "Le total estimé additionne les récompenses standard et supplémentaires de la période. Le montant bleu correspond au dernier jour disponible."
                        : "Les récompenses affichées sont des estimations. Elles correspondent à la somme de la récompense standard et de la récompense supplémentaire pour la période sélectionnée."
                } label: { InformationIcon() }
                    .accessibilityLabel("À propos des récompenses")
            }.dashboardPosition(x: 16, y: 63.667, width: 220, height: 22)

            periodNavigation.dashboardPosition(x: viewport.trailing(277), y: 191.0 / 3 + (viewport.canvasWidth >= 440 ? 1.0 / 6 : 0), width: 114, height: 22, alignment: .trailing)
                .opacity(periodMotion.loading ? 0.5 : 1)

            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(studio.currency.symbol).font(DashboardStyle.font(17, weight: .bold))
                Text(String(studio.money(store.total).dropFirst()))
                    .font(.custom("TikTokSans36pt-Bold", fixedSize: 32))
                    .lineLimit(1).minimumScaleFactor(0.35)
                    .fixedSize(horizontal: false, vertical: true)
                if store.showingLatestMonth {
                    let amount = studio.money(store.latestIncrease)
                    let date = "(\(store.latestIncreaseDateLabel))"
                    HStack(spacing: 4) {
                        Text("▴").font(.system(size: 13, weight: .bold))
                        Text(amount).font(DashboardStyle.font(14, weight: .semibold))
                        Text(date).font(DashboardStyle.font(14)).foregroundStyle(DashboardStyle.secondary)
                    }.fixedSize(horizontal: store.isNovemberDemo, vertical: false)
                        .foregroundStyle(DashboardStyle.blue).padding(.leading, 12)
                        .offset(y: studio.profile == .original ? 0 : -6.666667)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(amount) \(date)")
                        .accessibilityIdentifier("rewardDelta")
                }
            }
            .studioFetchOpacity(periodMotion, during: 0, enabled: true, anchorsClock: details == nil)
            .dashboardPosition(x: 16, y: 268.0 / 3 + (viewport.canvasWidth >= 440 ? 1.0 / 6 : 0), width: viewport.chartWidth, height: 38)
            .overlay(alignment: .leading) {
                Rectangle().fill(Color(hex: 0xF8F8F8)).frame(width: 100, height: 36)
                    .studioFetchOpacity(periodMotion, during: 1, after: 0, enabled: true)
                    .position(x: 66, y: 108.333333)
                    .accessibilityHidden(true)
            }
            .accessibilityElement(children: store.isNovemberDemo ? .contain : .ignore)
            .accessibilityLabel("Récompenses : \(studio.money(store.total))")
            .accessibilityIdentifier("rewardTotal")

            Text(store.dateRangeTitle)
                .font(.custom("TikTokSans12pt-Regular", fixedSize: 12.86))
                .foregroundStyle(DashboardStyle.secondary)
                .dashboardPosition(x: 16, y: 130.667, width: viewport.chartWidth, height: 19)

            legend.dashboardPosition(x: 16, y: 160.667, width: viewport.chartWidth, height: 57.333)

            RewardChart(store: store, currencySymbol: studio.currency.symbol, motion: periodMotion, animateEntry: mainLoadPhase == 2,
                        inspectionEnabled: activeSheet == nil && !menuPresented && !currencyPresented && !tutorialPresented && !studio.showTutorial && information == nil && details == nil && !debugPresented, chartWidth: viewport.chartWidth)
                .frame(width: viewport.chartWidth, height: 186)
                .position(x: viewport.cardCenterX, y: 323)

            Button { openDestination(.performance) } label: {
                Text("Voir les performances")
                    .font(DashboardStyle.font(16, weight: .semibold))
                    .foregroundStyle(.black)
                    .offset(x: -0.333333)
                    .frame(width: viewport.chartWidth, height: 40)
                    .background(Color(hex: 0xF3F3F3), in: RoundedRectangle(cornerRadius: 10))
                    .contentShape(Rectangle())
            }.dashboardPosition(x: 16, y: 431.667, width: viewport.chartWidth, height: 40)
                .accessibilityIdentifier("showPerformance")
        }.frame(width: viewport.cardWidth, height: 487.667)
    }

    private var periodNavigation: some View {
        HStack(spacing: 0) {
            Button { periodMotion.select(store) { store.movePeriod(-1) } } label: {
                DashboardChevron().stroke(.black, lineWidth: 1.2).frame(width: 4, height: 8).frame(width: 12, height: 26)
            }.accessibilityLabel("Période précédente")
            Spacer().frame(width: 6.666667)
            Button {
                if store.period == .custom { presentSheet(.dates) }
                else { presentSheet(.month) }
            } label: {
                Text(store.periodTitle).font(DashboardStyle.font(14, weight: .semibold)).tracking(0.125).fixedSize()
            }.accessibilityLabel("Sélectionner la période")
                .accessibilityIdentifier("selectPeriod")
            Spacer().frame(width: 7.333333)
            Button { periodMotion.select(store) { store.movePeriod(1) } } label: {
                DashboardChevron(right: true).stroke(canMoveNext ? .black : Color(hex: 0xA8A8A8), lineWidth: 1.2)
                    .frame(width: 4, height: 8).frame(width: 12, height: 26)
            }.disabled(!canMoveNext).accessibilityLabel("Période suivante")
        }.foregroundStyle(.black)
    }

    private var canMoveNext: Bool {
        store.canMoveForward
    }

    private func periodPill(_ title: String, width: CGFloat, selected: Bool, chevron: Bool = false,
                            textOffset: CGSize = .zero, selectedTrailingInset: CGFloat = 0,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Text(title).font(.custom("TikTokSans12pt-SemiBold", fixedSize: 13.75)).fixedSize().offset(textOffset)
                if chevron {
                    DashboardChevron(right: true).stroke(selected ? .white : Color(hex: 0x545454), lineWidth: 1.3)
                        .frame(width: 4, height: 7).rotationEffect(.degrees(90))
                }
            }
            .foregroundStyle(selected ? .white : Color(hex: 0x545454))
            .frame(width: width, height: 32)
            .background(alignment: .leading) {
                Capsule().fill(selected ? Color.black : DashboardStyle.inactive)
                    .frame(width: width - (selected ? selectedTrailingInset : 0), height: 32)
            }
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private var legend: some View {
        VStack(spacing: 5) {
            legendRow("Récompense standard", amount: store.standardTotal, color: DashboardStyle.blue)
            legendRow("Récompense supplémentaire", amount: store.additionalTotal, color: DashboardStyle.cyan)
        }
        .padding(.horizontal, 12)
        .frame(width: viewport.chartWidth, height: 57.333)
        .overlay(alignment: .top) { RoundedRectangle(cornerRadius: 8).stroke(DashboardStyle.border, lineWidth: 0.667).frame(height: viewport.canvasWidth >= 440 ? 56.666667 : 57.333333) }
    }

    private func legendRow(_ title: String, amount: Double, color: Color) -> some View {
        HStack(spacing: 6.667) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 8, height: 8)
            Text(title).font(DashboardStyle.font(13.333)).foregroundStyle(Color(hex: 0x595959)).fixedSize()
            Spacer(minLength: 2)
            Text(studio.money(amount)).font(.custom("TikTokSans12pt-Regular", fixedSize: 13.833333)).foregroundStyle(DashboardStyle.secondary)
                .offset(x: viewport.canvasWidth >= 440 ? -1.0 / 3 : 0, y: viewport.canvasWidth >= 440 ? 1.0 / 3 : 0)
                .studioFetchOpacity(periodMotion, during: 0, enabled: true)
                .overlay(alignment: .trailing) {
                    Rectangle().fill(Color(hex: 0xF8F8F8)).frame(width: 64, height: 18)
                        .studioFetchOpacity(periodMotion, during: 1, after: 0, enabled: true)
                        .accessibilityHidden(true)
                }
        }.frame(height: 17).offset(y: -0.333333)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(title), \(studio.money(amount))")
    }

    private var paymentsCard: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 8).fill(.white)
            HStack(spacing: 5) {
                Text("Paiements récents").font(DashboardStyle.font(16, weight: .bold))
                Button { information = "Les récompenses du mois précédent sont créditées le 15 du mois suivant. Les montants de cette app sont enregistrés localement et peuvent être modifiés dans le mode debug." } label: { InformationIcon() }
                    .accessibilityLabel("À propos des paiements")
            }.dashboardPosition(x: 16, y: 15.667, width: 200, height: 22)
            Button { openDestination(.balance) } label: {
                HStack(spacing: 7.333333) {
                    Text("Voir le Solde").font(DashboardStyle.font(14))
                    DashboardChevron(right: true).stroke(DashboardStyle.secondary, lineWidth: 1.2).frame(width: 4, height: 8)
                }.foregroundStyle(DashboardStyle.secondary)
            }.dashboardPosition(x: 284, y: 15.333333, width: 100, height: 22, alignment: .trailing)
                .accessibilityIdentifier("showBalance")
            VStack(spacing: 0) {
                ForEach(Array(recentPaymentPeriods(count: 3).enumerated()), id: \.element.id) { index, item in
                    let amount = studio.paymentAmount(year: item.year, month: item.month, rewards: store)
                    if index > 0 { Rectangle().fill(DashboardStyle.border).frame(height: 0.333) }
                    paymentRow(title: paymentTitle(item), subtitle: paymentSubtitle(item, amount: amount), value: amount,
                               height: index == 0 && paymentSubtitle(item, amount: amount) == nil ? 42 : 57)
                }
            }
            .frame(width: viewport.chartWidth, height: 157 + firstPaymentExtraHeight)
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(DashboardStyle.border, lineWidth: 0.667))
            .dashboardPosition(x: 16, y: 53, width: viewport.chartWidth, height: 157 + firstPaymentExtraHeight)
        }.frame(width: viewport.cardWidth, height: 226.333 + firstPaymentExtraHeight)
    }

    private var firstPaymentExtraHeight: CGFloat {
        guard let item = recentPaymentPeriods(count: 1).first else { return 0 }
        let amount = studio.paymentAmount(year: item.year, month: item.month, rewards: store)
        return paymentSubtitle(item, amount: amount) == nil ? 0 : 15
    }

    private func recentPaymentPeriods(count: Int) -> [DashboardCalendar.PaymentPeriod] {
        DashboardCalendar.recentPayments(todayID: store.currentDateID, count: count)
    }

    private func paymentTitle(_ item: DashboardCalendar.PaymentPeriod) -> String {
        "\(RewardsStore.monthNames[item.month - 1]) \(item.year)"
    }

    private func paymentSubtitle(_ item: DashboardCalendar.PaymentPeriod, amount: Double) -> String? {
        guard amount > 0 else { return nil }
        let prefix = item.dueDateID > store.currentDateID ? "Sera crédité le " : "Créditée le "
        return prefix + RewardsStore.displayDate(item.dueDateID)
    }

    private func paymentRow(title: String, subtitle: String?, value: Double, height: CGFloat) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: -1) {
                Text(title).font(DashboardStyle.font(14.166667))
                if let subtitle { Text(subtitle).font(.custom("TikTokSans12pt-Regular", fixedSize: 12)).foregroundStyle(DashboardStyle.secondary) }
            }
            Spacer()
            Text(studio.money(value)).font(.custom("TikTokSans12pt-Regular", fixedSize: 13.833333))
        }.padding(.leading, 12.667).padding(.trailing, 12.667).frame(width: viewport.chartWidth, height: height).offset(y: 0.666667)
    }

    private var videosCard: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 8).fill(.white)
            HStack(spacing: 5) {
                Text("Vidéos récentes").font(DashboardStyle.font(16, weight: .bold))
                Button { information = "Seules les vidéos éligibles publiées au cours de l’année écoulée sont répertoriées. Les récompenses peuvent changer après examen par la plateforme." } label: { InformationIcon() }
                    .accessibilityLabel("À propos des vidéos")
            }.dashboardPosition(x: 16, y: 15.667, width: 180, height: 22)
            Button { openDestination(.videos) } label: {
                HStack(spacing: 6) {
                    Text("Voir toutes les vidéos").font(DashboardStyle.font(13.333)).fixedSize()
                    DashboardChevron(right: true).stroke(DashboardStyle.secondary, lineWidth: 1.2).frame(width: 4, height: 8)
                }.foregroundStyle(DashboardStyle.secondary)
            }.dashboardPosition(x: 220, y: 15, width: 168, height: 22, alignment: .trailing)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(["Seules les vidéos éligibles publiées au cours de l'année", "écoulée sont répertoriées. Les récompenses indiquées", "peuvent changer après examen par la plateforme."], id: \.self) { line in
                    Text(line).font(.custom("TikTokSans12pt-Regular", fixedSize: 12.84))
                        .foregroundStyle(DashboardStyle.secondary)
                        .fixedSize().frame(height: 17, alignment: .leading)
                }
            }.dashboardPosition(x: 16, y: 39.333333, width: 374, height: 51, alignment: .topLeading)
        }.frame(width: viewport.cardWidth, height: 112)
    }

    private var nativePerformanceNavigation: Bool {
        viewport.canvasWidth >= 440 && details == .performance && performanceOpeningToken != nil
    }

    private func mainDashboard(height: CGFloat) -> some View {
        VStack(spacing: 0) {
            Group {
                if studio.profile == .original { ReferenceStatusBar(time: referenceClockTime, fixed: store.referenceStatusBar) }
                else { StudioStatusBar(time: referenceClockTime, battery: studio.profile == .empty ? 82 : 81, recording: store.referenceStatusBar) }
            }.frame(height: viewport.topInset).opacity(routeMoving ? 0 : 1)
            navigation.frame(height: 55)
            ScrollView(.vertical) {
                VStack(spacing: 8) {
                    if mainLoadPhase == 1 {
                        StudioDashboardSkeleton(profile: studio.profile, latestDate: store.effectiveReferenceDate)
                    } else {
                    if studio.profile == .empty && !studio.onboardingCompleted { paymentSetupCard }
                    if studio.profile == .creator && !studio.welcomeDismissed && mainWelcomeVisible { welcomeCard }
                    rewardsCard
                    if studio.profile == .creator || viewport.canvasWidth >= 440 { tipsCard }
                    if studio.profile == .original && viewport.canvasWidth < 440 { paymentsCard }
                    else { studioPaymentsCard }
                    if studio.profile == .original && viewport.canvasWidth < 440 { videosCard }
                    else { StudioRecentVideosSection(studio: studio, openAll: { selectedVideo = nil; openDestination(.videos) }, openVideo: { selectedVideo = $0; openDestination(.videos) }) }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, viewport.bottomInset)
            }
            .scrollIndicators(.hidden)
            .accessibilityIdentifier("dashboardScroll")
        }
        .frame(width: viewport.canvasWidth, height: height)
        .overlay {
            if mainLoadPhase == 0 {
                StudioLoadingScreen(time: referenceClockTime, battery: studio.profile == .empty ? 82 : 81,
                                    background: DashboardStyle.background, centerY: height / 2)
                    .id(homeToDashboard)
            }
        }
        // This semantic root is inside the permanent native hosting controller.
        // The parent representable's hidden flag does not hide its SwiftUI AX tree.
        .accessibilityHidden(details != nil)
        .allowsHitTesting(details == nil && mainLoadPhase >= 2)
    }

    @ViewBuilder
    private func destinationView(_ destination: DashboardDetails) -> some View {
        switch destination {
        case .performance:
            if viewport.canvasWidth >= 440 {
                StudioPerformanceDestination(source: store, studio: studio, initialLoading: destinationLoads,
                    opening: performanceOpening, openingToken: performanceOpeningToken, close: closeDestination)
                    .id(performanceOpeningToken?.id)
            } else {
                StudioPerformanceView(store: store, studio: studio, initialLoading: destinationLoads, periodMotion: periodMotion, close: closeDestination)
            }
        case .balance:
            StudioBalanceView(studio: studio, close: closeDestination, initialLoading: destinationLoads,
                              demoRewards: store.isNovemberDemo ? store : nil)
        case .videos:
            StudioVideosView(studio: studio, close: closeDestination, initialVideo: selectedVideo, initialLoading: destinationLoads)
        case .setup:
            StudioSetupView(studio: studio, close: closeDestination, initialLoading: destinationLoads)
        case .quality:
            StudioQualityView(initialLoading: destinationLoads, close: closeDestination)
        case .terms, .articles, .support:
            StudioHelpView(section: destination.rawValue, initialLoading: destinationLoads, close: closeDestination)
        case .home:
            StudioHomeView(initialLoading: destinationLoads, close: closeDestination)
        }
    }

    private func openDestination(_ destination: DashboardDetails) {
        if destination == .performance { StudioMotionProbe.mark("perf.route.open") }
        if destination == .performance && viewport.canvasWidth >= 440 {
            performanceOpeningToken = performanceOpening.start()
        } else {
            performanceOpening.cancel()
            performanceOpeningToken = nil
        }
        recordedClockTime = clock(for: destination)
        routeTask?.cancel()
        destinationLoads = true
        routeMoving = true
        if destination == .performance && viewport.canvasWidth >= 440,
           let token = performanceOpeningToken {
            performanceOpening.navigation.requestPush(opening: performanceOpening,
                token: token, width: viewport.canvasWidth,
                curve: StudioMotion.curve("performance-push17pm"),
                onSettled: { routeMoving = false })
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction) { details = destination }
            return
        }
        let name = "\(destination.rawValue)-push"
        withAnimation(StudioMotion.animation(name)) { details = destination }
        routeTask = Task { @MainActor in
            do { try await StudioMotion.pause(StudioMotion.curve(name).duration); routeMoving = false } catch { }
        }
    }

    private func closeDestination() {
        performanceOpening.cancel()
        if let details { recordedClockTime = clock(for: details) }
        if nativePerformanceNavigation {
            routeTask?.cancel()
            routeMoving = true
            performanceOpening.navigation.pop(curve: StudioMotion.curve("page-pop")) {
                var transaction = Transaction(animation: nil)
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    details = nil
                    routeMoving = false
                    destinationLoads = false
                }
            }
            return
        }
        if details == .home {
            routeTask?.cancel()
            homeToDashboard = true
            routeMoving = true
            startDashboardLoading()
            withAnimation(StudioMotion.pagePush) { entryProgress = 1 }
            routeTask = Task { @MainActor in
                do {
                    try await StudioMotion.pause(StudioMotion.curve("page-push").duration)
                    var transaction = Transaction(animation: nil)
                    transaction.disablesAnimations = true
                    withTransaction(transaction) { details = nil; homeToDashboard = false; entryProgress = 0; routeMoving = false; destinationLoads = false }
                } catch { }
            }
            return
        }
        routeTask?.cancel()
        routeMoving = true
        withAnimation(StudioMotion.pagePop) { details = nil }
        routeTask = Task { @MainActor in
            do { try await StudioMotion.pause(StudioMotion.curve("page-pop").duration); routeMoving = false; destinationLoads = false } catch { }
        }
    }

    private func startDashboardLoading() {
        mainLoadTask?.cancel()
        mainLoadPhase = 0
        mainWelcomeVisible = false
        mainLoadTask = Task { @MainActor in
            do {
                try await StudioMotion.pause(studio.profile == .creator ? 0.8 : 1.216667)
                mainLoadPhase = 1
                try await StudioMotion.pause(studio.profile == .creator ? 0.183333 : 0.2)
                mainLoadPhase = 2
                try await StudioMotion.pause(0.366667)
                mainWelcomeVisible = true
                mainLoadPhase = 3
            } catch { }
        }
    }

    private var welcomeCard: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 8).fill(.white)
            Image(systemName: "bell.fill").font(.system(size: 16)).dashboardPosition(x: 14, y: 15, width: 20, height: 22)
            Text("Lance-toi").font(DashboardStyle.font(16, weight: .bold)).dashboardPosition(x: 38, y: 14, width: 260, height: 22)
            Button { studio.welcomeDismissed = true } label: { Image(systemName: "xmark").font(.system(size: 16, weight: .medium)).foregroundStyle(DashboardStyle.secondary) }
                .dashboardPosition(x: 376, y: 12, width: 20, height: 22).accessibilityIdentifier("dismissWelcome")
            Text("Bienvenue dans le Programme de Récompenses pour les créateurs ! Pour t'aider à te lancer, nous avons préparé une foire aux questions.")
                .font(DashboardStyle.font(14)).lineSpacing(1).multilineTextAlignment(.leading)
                .dashboardPosition(x: 38, y: 38, width: 340, height: 58, alignment: .topLeading)
                .foregroundStyle(Color(hex: 0x777777))
            Button { tutorialPresented = true } label: {
                Text("Consulter").font(DashboardStyle.font(14, weight: .semibold)).foregroundStyle(DashboardStyle.pink)
            }.dashboardPosition(x: 38, y: 98, width: 100, height: 24).accessibilityIdentifier("openTutorial")
        }.frame(width: viewport.cardWidth, height: 128.667)
    }

    private var paymentSetupCard: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 8).fill(.white)
            HStack(spacing: 5) {
                Image(systemName: "sparkle").font(.system(size: 10)).foregroundStyle(.white)
                    .frame(width: 13, height: 13).background(.black, in: Circle())
                Text("Commencer").font(DashboardStyle.font(14, weight: .semibold))
            }.frame(width: 112, height: 22).background(Color(hex: 0xF2F2F2), in: RoundedRectangle(cornerRadius: 6))
                .dashboardPosition(x: 16, y: 16, width: 112, height: 22)
            Text("Configure le compte pour recevoir des\npaiements")
                .font(DashboardStyle.font(16, weight: .bold)).fixedSize(horizontal: false, vertical: true)
                .dashboardPosition(x: 16, y: 48, width: viewport.chartWidth, height: 48, alignment: .topLeading)
            Text("Choisis un type de compte, vérifie ton identité et ajoute\ntes informations de paiement et fiscales pour recevoir\ntes paiements.")
                .font(DashboardStyle.font(14)).foregroundStyle(DashboardStyle.secondary).lineSpacing(1)
                .dashboardPosition(x: 16, y: 96, width: viewport.chartWidth, height: 57, alignment: .topLeading)
            Button { openDestination(.setup) } label: {
                Text("Commencer").font(DashboardStyle.font(16, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: viewport.chartWidth, height: 40).background(DashboardStyle.pink, in: Capsule())
            }.dashboardPosition(x: 16, y: 164, width: viewport.chartWidth, height: 40).accessibilityIdentifier("startPaymentSetup")
        }.frame(width: viewport.cardWidth, height: 220).multilineTextAlignment(.leading)
    }

    private var tipsCard: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 8).fill(.white)
            Button { tipsExpanded.toggle() } label: {
                HStack {
                    Text("Conseils pour toi").font(DashboardStyle.font(16, weight: .bold)).foregroundStyle(.black).offset(y: viewport.canvasWidth >= 440 ? -1.0 / 3 : 0)
                    Spacer()
                    Image(systemName: tipsExpanded ? "chevron.up" : "chevron.down").foregroundStyle(DashboardStyle.secondary)
                }.frame(width: viewport.chartWidth, height: 22).contentShape(Rectangle())
            }.dashboardPosition(x: 16, y: 16, width: viewport.chartWidth, height: 22)
            if tipsExpanded {
                Image("Studio-TipsIcon").resizable().dashboardPosition(x: 16, y: 53, width: 32, height: 32)
                Text("Consulte les scores de tes vidéos").font(DashboardStyle.font(15.166667, weight: .semibold))
                    .fixedSize().dashboardPosition(x: 60, y: 51, width: 248, height: 24)
                Text("Nouveau").font(DashboardStyle.font(11.7, weight: .semibold)).foregroundStyle(DashboardStyle.pink)
                    .frame(width: 59, height: 18).background(Color(hex: 0xFFF3F6), in: RoundedRectangle(cornerRadius: 5))
                    .dashboardPosition(x: 307, y: 53, width: 59, height: 18)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(["Tu peux maintenant voir les scores de qualité du", "contenu, d'engagement de la vidéo et de valeur", viewport.canvasWidth >= 440 ? "commerciale de chaque vidéo pour mieux comprendre" : "commerciale de chaque vidéo pour mieux"], id: \.self) { line in
                        Text(line).font(.custom("TikTokSans12pt-Regular", fixedSize: 12.84))
                            .foregroundStyle(DashboardStyle.secondary).fixedSize().frame(height: 17, alignment: .leading)
                    }
                    if viewport.canvasWidth >= 440 {
                        (Text("les performances et le RPM. ").foregroundColor(DashboardStyle.secondary).font(.custom("TikTokSans12pt-Regular", fixedSize: 12.84)) + Text("En savoir plus").foregroundColor(Color(hex: 0x2F579B)).font(.custom("TikTokSans12pt-SemiBold", fixedSize: 12.84)))
                            .fixedSize().frame(height: 17, alignment: .leading)
                    } else {
                    (Text("comprendre les performances et le RPM. ").foregroundColor(DashboardStyle.secondary).font(.custom("TikTokSans12pt-Regular", fixedSize: 12.84)) + Text("En savoir").foregroundColor(Color(hex: 0x2F579B)).font(.custom("TikTokSans12pt-SemiBold", fixedSize: 12.84)))
                        .fixedSize().frame(height: 17, alignment: .leading)
                    Text("plus").font(.custom("TikTokSans12pt-SemiBold", fixedSize: 12.84)).foregroundStyle(Color(hex: 0x2F579B))
                        .fixedSize().frame(height: 17, alignment: .leading)
                    }
                }.dashboardPosition(x: 60 + (viewport.canvasWidth >= 440 ? 1.0 / 3 : 0), y: 76, width: viewport.canvasWidth >= 440 ? 340 : 312, height: viewport.canvasWidth >= 440 ? 68 : 85, alignment: .topLeading)
                    .onTapGesture { openDestination(.quality) }
            }
        }.frame(width: viewport.cardWidth, height: tipsExpanded ? (viewport.canvasWidth >= 440 ? 159.666667 : 176.666667) : 54).buttonStyle(.plain)
    }

    private var studioPaymentsCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 5) {
                Text("Paiements récents").font(DashboardStyle.font(16, weight: .bold))
                Button {
                    information = "Les récompenses sont calculées à la fin de chaque mois, puis envoyées le mois suivant. Tu peux consulter les détails et configurer ton mode de paiement dans le Solde."
                } label: {
                    InformationIcon(usesPaymentRing: viewport.canvasWidth >= 440)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("À propos des paiements")
                Spacer()
                if studio.profile == .creator || viewport.canvasWidth >= 440 {
                    Button { openDestination(.balance) } label: {
                        HStack(spacing: 6) {
                            Text("Voir le Solde").font(DashboardStyle.font(14))
                            DashboardChevron(right: true).stroke(DashboardStyle.secondary, lineWidth: 1.2).frame(width: 4, height: 8)
                        }.foregroundStyle(DashboardStyle.secondary)
                    }.accessibilityIdentifier("showBalance")
                }
            }.frame(height: 22)
            if studio.profile == .empty {
                Text("Plus d'informations nécessaires pour le paiement des récompenses")
                    .font(DashboardStyle.font(14)).foregroundStyle(DashboardStyle.secondary)
                    .frame(height: 42, alignment: .topLeading)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(recentPaymentPeriods(count: store.isNovemberDemo ? 3 : 2).enumerated()), id: \.element.id) { index, item in
                        if index > 0 { Rectangle().fill(DashboardStyle.border).frame(height: 0.333) }
                        let amount = studio.paymentAmount(year: item.year, month: item.month, rewards: store)
                        paymentRow(title: paymentTitle(item), subtitle: paymentSubtitle(item, amount: amount), value: amount, height: 57)
                    }
                }.overlay(RoundedRectangle(cornerRadius: 8).stroke(DashboardStyle.border, lineWidth: 0.667))
            }
        }.padding(16).frame(width: viewport.cardWidth, alignment: .topLeading).background(.white, in: RoundedRectangle(cornerRadius: 8))
    }

    private func presentSheet(_ sheet: DashboardSheet) { lastSheet = sheet; withAnimation(StudioMotion.sheetRise) { activeSheet = sheet } }
    private func dismissSheet() { withAnimation(StudioMotion.sheetFall) { activeSheet = nil } }
    private func presentSettings() { withAnimation(StudioMotion.sheetRise) { menuPresented = true } }
    private func dismissSettings() { withAnimation(StudioMotion.sheetFall) { currencyPresented = false; menuPresented = false } }

    private var referenceClockTime: String {
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "-reference-time"), arguments.indices.contains(index + 1) {
            return arguments[index + 1]
        }
        if studio.profile != .original { return recordedClockTime ?? (studio.profile == .empty ? "13:50" : "13:56") }
        return activeSheet == nil ? "20:02" : "20:03"
    }

    private var movingClockTime: String { recordedClockTime ?? referenceClockTime }
    private func clock(for destination: DashboardDetails) -> String {
        switch destination {
        case .performance, .quality: "13:52"
        case .terms, .articles: "13:53"
        case .support, .setup: "13:54"
        case .balance: "13:57"
        case .videos: "13:58"
        case .home: studio.profile == .empty ? "13:50" : "13:56"
        }
    }

    private var referenceImageKey: String {
        if comparisonReference != "Auto" { return comparisonReference }
        if studio.profile != .original {
            if tutorialPresented || studio.showTutorial { return "studio-tutorial1" }
            if menuPresented { return "studio-settings" }
            if let details {
                let key = "studio-" + details.rawValue
                if ["balance", "videos", "performance", "setup", "articles"].contains(details.rawValue) { return key }
            }
            return store.period == .year ? "studio-year" : "studio-dashboard"
        }
        if activeSheet == .dates { return "calendar" }
        if activeSheet == .month { return "picker" }
        if store.period == .year { return "year" }
        return store.selectedMonth == 10 ? "october" : "march"
    }

    private func applyLaunchArguments() {
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-reference-calendar") { lastSheet = .dates; activeSheet = .dates }
        if arguments.contains("-reference-picker") { lastSheet = .month; activeSheet = .month }
        if arguments.contains("-debug-editor") { debugPresented = true }
        if arguments.contains("-studio-welcome-hidden") { studio.welcomeDismissed = true }
        if arguments.contains("-studio-show-setup") { studio.onboardingCompleted = false }
        if arguments.contains("-studio-tutorial") { tutorialPresented = true }
        if arguments.contains("-studio-settings") { menuPresented = true }
        if let index = arguments.firstIndex(of: "-studio-screen"), arguments.indices.contains(index + 1) {
            details = DashboardDetails(rawValue: arguments[index + 1])
        }
        if let index = arguments.firstIndex(of: "-studio-motion-scene"), arguments.indices.contains(index + 1) {
            let scene = arguments[index + 1]
            var replayDelay = 1.0
            if let delayIndex = arguments.firstIndex(of: "-studio-motion-delay"),
               arguments.indices.contains(delayIndex + 1),
               let requested = Double(arguments[delayIndex + 1]), requested.isFinite {
                replayDelay = min(30, max(0, requested))
            }
            if scene == "currency" { menuPresented = true }
            replayTask = Task { @MainActor in
                do {
                    try await StudioMotion.pause(replayDelay)
                    switch scene {
                    case "period-year": periodMotion.select(store) { store.period = .year }
                    case "month": presentSheet(.month)
                    case "calendar": presentSheet(.dates)
                    case "settings": presentSettings()
                    case "currency": withAnimation(StudioMotion.animation("currency-open")) { currencyPresented = true }
                    case "tutorial": tutorialPresented = true
                    default:
                        if let destination = DashboardDetails(rawValue: scene) { openDestination(destination) }
                    }
                } catch { }
            }
        }
    }
}

enum DashboardSheet { case month, dates }
enum DashboardDetails: String, Identifiable {
    case performance, balance, videos, home, setup, terms, articles, support, quality
    var id: String { rawValue }
}

private struct ReferenceStatusBar: View {
    @Environment(\.dashboardViewport) private var viewport
    var time: String
    var fixed: Bool
    var body: some View {
        Color.clear.frame(width: viewport.canvasWidth, height: 44).allowsHitTesting(false).accessibilityHidden(true)
    }
}
