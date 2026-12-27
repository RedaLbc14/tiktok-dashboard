import SwiftUI

struct StudioPerformanceView: View {
    @Environment(\.dashboardViewport) private var viewport
    @Environment(\.studioMovingChrome) private var inheritedMovingChrome
    @ObservedObject var store: RewardsStore
    @ObservedObject var studio: StudioStore
    var initialLoading = false
    var opening: StudioPerformanceOpening?
    var openingToken: StudioPerformanceOpening.Token?
    @ObservedObject var periodMotion = StudioPeriodMotion()
    var close: () -> Void
    @State private var loadingStage = 0
    @State private var skeletonStarted: Date?
    @State private var openingFrames = StudioPerformanceFrameCoordinator()
    @State private var performanceVideosPresented = false
    @State private var performanceVideo: StudioVideo?
    @State private var sheet: PerformanceSheet?
    @State private var qualityCategory: StudioQualityCategory = .crafted
    @State private var qualityPresented = false
    @State private var qualityMoving = false
    @State private var qualityMotionTask: Task<Void, Never>?
    @State private var loadedQualityExamples = Set(StudioQualityCategory.crafted.examples.map(\.id))
    @State private var categoryLoadingTask: Task<Void, Never>?

    private enum PerformanceSheet: Equatable { case month, dates, rewards, calculation }
    private var updateDate: String { store.shortReferenceDate }
    private var currentMonth: Int { store.referenceMonth }
    private var calculationMetrics: (qualifiedViews: Int, rpm: Double) {
        guard store.isNovemberDemo else {
            return (max(0, studio.creatorMetrics.qualifiedViews), studio.creatorMetrics.rpm)
        }
        let total = store.total
        guard total > 0 else { return (0, 0) }
        // Model eligible views with the €1.26 RPM in discord-1543989964604186716-1.
        // Count each day once so views also add up across months and custom ranges.
        let referenceRPM = 1.26
        let views = store.entries.reduce(into: 0) { count, entry in
            guard entry.total > 0, entry.id <= store.effectiveReferenceDate,
                  StudioCreatorPerformanceMetrics.contains(entry.id, in: store) else { return }
            count += max(1_000, Int((entry.total * 1_000 / referenceRPM).rounded()))
        }
        guard views > 0 else { return (0, 0) }
        return (views, total * 1_000 / Double(views))
    }

    private var showingSkeleton: Bool { initialLoading && loadingStage == 1 }
    private var usesNativeOpening: Bool {
        viewport.canvasWidth >= 440 && initialLoading && opening != nil && openingToken != nil
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Group {
                if usesNativeOpening, let opening, let openingToken {
                    StudioPerformanceOpeningRenderer(opening: opening, token: openingToken,
                        frameCoordinator: openingFrames,
                        expectsTooltip: store.visibleEntries.contains { $0.id <= store.effectiveReferenceDate },
                        onFinished: { StudioMotionProbe.flushAfterReplay() },
                        real: { content(skeleton: false) },
                        gray: { content(skeleton: true) },
                        // One phase fitted across all39 visible source frames,
                        // expressed against the common navigation epoch.
                        white: { StudioLoadingScreen(time: "13:52", battery: 82, phaseOffset: 0.85833333333334,
                            openingClock: opening, openingToken: openingToken, back: closePerformance) })
                } else if initialLoading && loadingStage == 0 {
                    StudioLoadingScreen(time: "13:52", battery: 82, phaseOffset: viewport.canvasWidth >= 440 ? 0.833333 : 0.4, back: closePerformance)
                } else {
                    content(skeleton: showingSkeleton)
                }
            }
            .environment(\.studioMovingChrome, inheritedMovingChrome || qualityMoving)
            if qualityMoving && !inheritedMovingChrome {
                StudioStatusBar(time: "13:52", battery: 82)
                    .environment(\.studioMovingChrome, false)
                    .frame(width: viewport.canvasWidth).allowsHitTesting(false).zIndex(100)
            }
        }
        .onDisappear {
            qualityMotionTask?.cancel()
            categoryLoadingTask?.cancel()
            openingFrames.cancel()
            qualityMoving = false
        }
        .onAppear { StudioMotionProbe.mark("perf.view.appear") }
        .task {
            guard initialLoading else { return }
            guard !usesNativeOpening else { return }
            StudioMotionProbe.mark("perf.task.begin")
            do {
                // 17 Pro Max recording: push begins ~100.6333; placeholders
                // appear at101.4167 and values at102.1333 (60 Hz uncertainty).
                // Keep the earlier phone's independently measured timings.
                try await StudioMotion.pause(viewport.canvasWidth >= 440 ? 0.783333 : 0.283333)
                skeletonStarted = Date()
                StudioMotionProbe.mark("perf.gray.enqueue")
                loadingStage = 1
                try await StudioMotion.pause(viewport.canvasWidth >= 440 ? 0.716667 : 0.316667)
                StudioMotionProbe.mark("perf.values.enqueue")
                loadingStage = 2
                StudioMotionProbe.flushAfterReplay()
            } catch { }
        }
    }

    private func content(skeleton: Bool) -> some View {
        ZStack(alignment: .bottom) {
            StudioPage(title: "", subtitle: "Dernière mise à jour : \(updateDate)", time: "13:52", battery: 82, background: StudioPalette.background, back: closePerformance) {
                ScrollView {
                    VStack(spacing: 8) {
                        if skeleton { rewardSkeleton } else { rewardCard }
                        if skeleton { calculationSkeleton }
                        else if viewport.canvasWidth >= 440 {
                            StudioCreatorPerformanceSection(store: store, studio: studio,
                                calculationMetrics: calculationMetrics, onInformation: { presentSheet(.calculation) },
                                openVideo: { performanceVideo = $0; withAnimation(StudioMotion.pagePush) { performanceVideosPresented = true } },
                                openMore: { performanceVideo = nil; withAnimation(StudioMotion.pagePush) { performanceVideosPresented = true } })
                        } else { calculationCard }
                        qualityCard
                    }
                    .padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 36)
                }
                .scrollIndicators(.hidden)
                .accessibilityIdentifier("performanceScroll")
            }
            .overlay(alignment: .topLeading) {
                Text("Performances").font(StudioFont.bold(15.083333))
                    .dashboardPosition(x: 59 + viewport.extraWidth / 2, y: 51 + viewport.topAdjustment + (viewport.canvasWidth >= 440 ? 1.0 / 6 : 0), width: 310, height: 22, alignment: .center)
                    .offset(x: viewport.canvasWidth >= 440 ? -1.0 / 3 : 0, y: viewport.canvasWidth >= 440 ? 1.0 / 3 : 0)
            }
            .offset(x: qualityPresented ? (-0.3 * viewport.canvasWidth) : 0)
            if !skeleton, let sheet {
                Color.black.opacity(128.0 / 255.0).ignoresSafeArea()
                    .onTapGesture(perform: dismissSheet)
                    .transition(.asymmetric(insertion: .opacity.animation(StudioMotion.animation("sheet-dim-in")), removal: .opacity.animation(StudioMotion.animation("sheet-dim-out"))))
                switch sheet {
                case .month:
                    MonthSelectionSheet(store: store, close: dismissSheet)
                        .frame(width: viewport.canvasWidth, height: viewport.sheetHeight(342)).transition(StudioMotion.bottom)
                case .dates:
                    DateRangeSheet(store: store, close: dismissSheet)
                        .frame(width: viewport.canvasWidth, height: viewport.calendarSheetHeight).transition(StudioMotion.bottom)
                case .rewards, .calculation:
                    informationSheet(calculation: sheet == .calculation).transition(StudioMotion.bottom)
                }
            }
            if performanceVideosPresented && !skeleton {
                StudioVideosView(studio: studio, close: { withAnimation(StudioMotion.pagePop) { performanceVideosPresented = false } }, initialVideo: performanceVideo)
                    .transition(StudioMotion.cover).zIndex(3)
            }
            if qualityPresented && !skeleton {
                StudioQualityView(initialLoading: true, close: dismissQuality)
                    .transition(StudioMotion.cover).zIndex(2)
            }
        }
        .accessibilityElement(children: .contain).accessibilityIdentifier("studioPerformancePage")
    }

    private func presentQuality() {
        moveQuality(presented: true, curve: "quality-push")
    }

    private func closePerformance() {
        openingFrames.cancel()
        close()
    }

    private func dismissQuality() {
        moveQuality(presented: false, curve: "page-pop")
    }

    private func moveQuality(presented: Bool, curve: String) {
        qualityMotionTask?.cancel()
        qualityMoving = true
        withAnimation(StudioMotion.animation(curve)) { qualityPresented = presented }
        qualityMotionTask = Task { @MainActor in
            do {
                try await StudioMotion.pause(StudioMotion.curve(curve).duration)
                qualityMoving = false
            } catch { }
        }
    }

    private func presentSheet(_ destination: PerformanceSheet) {
        withAnimation(StudioMotion.sheetRise) { sheet = destination }
    }

    private func dismissSheet() {
        withAnimation(StudioMotion.sheetFall) { sheet = nil }
    }

    private var rewardSkeleton: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: viewport.canvasWidth < 440)) { context in
            let elapsed = usesNativeOpening ? (opening?.grayElapsed ?? 0)
                : max(0, context.date.timeIntervalSince(skeletonStarted ?? context.date))
            let style = viewport.canvasWidth >= 440
                ? StudioPerformanceSkeletonStyle(elapsed: elapsed)
                : .legacy
            rewardSkeletonCard(style: style)
        }
        .accessibilityHidden(true)
    }

    private func rewardSkeletonCard(style: StudioPerformanceSkeletonStyle) -> some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 8).fill(.white)
            HStack(spacing: 8) {
                periodPill("Par mois", width: 82.666667, selected: store.period == .month) { }
                periodPill("Par an", width: 66.666667, selected: store.period == .year) { }
                periodPill("Personnalisé", width: 126.666667, selected: store.period == .custom, chevron: true) { }
            }.dashboardPosition(x: 16, y: 16, width: 300, height: 32)
                .opacity(periodMotion.loading ? 0.7 : 1)
            HStack(spacing: 5) {
                Text("Récompenses de créateurs").font(StudioFont.bold(16))
                InformationIcon()
            }.dashboardPosition(x: 16, y: 63.666667, width: 248, height: 22)
            periodNavigation.foregroundStyle(StudioPalette.secondary)
                .dashboardPosition(x: viewport.trailing(277), y: 63.666667, width: 114, height: 22, alignment: .trailing)
            Rectangle().fill(style.placeholder)
                .dashboardPosition(x: 16, y: 89.333333, width: 108, height: 38)
            Text(store.dateRangeTitle).font(.custom("TikTokSans12pt-Regular", fixedSize: 12.86))
                .foregroundStyle(StudioPalette.secondary)
                .dashboardPosition(x: 16, y: 130.666667, width: viewport.chartWidth, height: 19)
            if viewport.canvasWidth >= 440 {
                skeletonLegend.dashboardPosition(x: 16, y: 160.666667, width: viewport.chartWidth, height: 57.333333)
                ForEach(0..<2, id: \.self) { index in
                    RoundedRectangle(cornerRadius: 2).fill(style.placeholder)
                        .dashboardPosition(x: viewport.trailing(318.333333), y: 168.666667 + CGFloat(index) * 22,
                                           width: 57, height: 18)
                }
            } else {
                legend.dashboardPosition(x: 16, y: 160.666667, width: viewport.chartWidth, height: 57.333333)
                ForEach(0..<2, id: \.self) { index in
                    Rectangle().fill(.white).frame(width: 70, height: 20)
                        .overlay(alignment: .trailing) { Rectangle().fill(style.placeholder).frame(width: 57, height: 18) }
                        .dashboardPosition(x: viewport.trailing(289), y: 168.666667 + CGFloat(index) * 22, width: 86, height: 20)
                }
            }
            if viewport.canvasWidth >= 440 {
                StudioPerformanceChartSkeleton(style: style, chartWidth: viewport.chartWidth)
                    .position(x: viewport.cardCenterX, y: 323)
            } else {
                RewardChart(store: store, currencySymbol: studio.currency.symbol, motion: periodMotion, inspectionEnabled: sheet == nil && !qualityPresented, replaySurface: "performance", chartWidth: viewport.chartWidth)
                    .background(style.placeholder)
                    .frame(width: viewport.chartWidth, height: 186)
                    .mask(alignment: .top) { Rectangle().frame(height: 166) }
                    .position(x: viewport.cardCenterX, y: 323)
            }
        }.frame(width: viewport.cardWidth, height: viewport.canvasWidth >= 440 ? 431 + 1.0 / 3 : 432).allowsHitTesting(false)
            .accessibilityIdentifier("performanceRewardSkeleton")
    }

    private var calculationSkeleton: some View {
        VStack(alignment: .leading, spacing: 17) {
            HStack(spacing: 5) {
                Text("Calcul des récompenses").font(StudioFont.bold(16))
                InformationIcon()
            }
            HStack(alignment: .top, spacing: 12) {
                ForEach(["Récompenses", "RPM", "Vues admissibl..."], id: \.self) { title in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(title).font(StudioFont.semibold(13.333333)).lineLimit(1)
                        Rectangle().fill(Color(hex: 0xF7F7F7)).frame(width: 70, height: 22)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }.padding(16).frame(width: viewport.cardWidth, height: 112, alignment: .topLeading)
            .background(.white, in: RoundedRectangle(cornerRadius: 8))
            .accessibilityIdentifier("performanceCalculationSkeleton")
    }

    private var rewardCard: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 8).fill(.white)
            HStack(spacing: 8) {
                periodPill("Par mois", width: 82.666667, selected: store.period == .month) { periodMotion.select(store) { store.period = .month } }
                periodPill("Par an", width: 66.666667, selected: store.period == .year) { periodMotion.select(store) { store.period = .year } }
                periodPill("Personnalisé", width: 126.666667, selected: store.period == .custom, chevron: true) { presentSheet(.dates) }
            }.dashboardPosition(x: 16, y: 16, width: 300, height: 32)

            HStack(spacing: 5) {
                Text("Récompenses de créateurs").font(StudioFont.bold(16)).fixedSize()
                Button { presentSheet(.rewards) } label: { InformationIcon() }
                    .accessibilityLabel("À propos des récompenses de créateurs")
            }.dashboardPosition(x: 16, y: 63.666667, width: 248, height: 22)
            periodNavigation.dashboardPosition(x: viewport.trailing(277), y: 63.666667, width: 114, height: 22, alignment: .trailing)
                .opacity(periodMotion.loading ? 0.5 : 1)

            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(studio.currency.symbol).font(StudioFont.bold(17))
                Text(viewport.canvasWidth >= 440 ? String(studio.money(store.total).dropFirst()) : String(format: "%.2f", store.total))
                    .font(.custom("TikTokSans36pt-Bold", fixedSize: 32))
                    .lineLimit(1).minimumScaleFactor(0.35)
                    .fixedSize(horizontal: false, vertical: true)
                if store.showingLatestMonth {
                    HStack(spacing: 4) {
                        Path { path in
                            path.move(to: CGPoint(x: 0, y: 4.333333))
                            path.addLine(to: CGPoint(x: 3.333333, y: 0))
                            path.addLine(to: CGPoint(x: 6.666667, y: 4.333333))
                            path.closeSubpath()
                        }.fill(StudioPalette.blue).frame(width: 6.666667, height: 4.333333)
                        Text(studio.money(store.latestIncrease))
                            .font(StudioFont.semibold(14))
                        Text("(\(store.latestIncreaseDateLabel))").font(StudioFont.regular(14)).foregroundStyle(StudioPalette.secondary)
                            .offset(y: 0.333333)
                    }.fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(StudioPalette.blue).padding(.leading, 12)
                        .offset(x: 0.333333, y: -6.333333)
                }
            }
            .studioFetchOpacity(periodMotion, during: 0, enabled: true, anchorsClock: true)
            .dashboardPosition(x: 16, y: 89.333333 + (viewport.canvasWidth >= 440 ? 1.0 / 6 : 0), width: viewport.chartWidth, height: 38)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Récompenses de créateurs : \(studio.money(store.total))")
            .accessibilityValue(store.isNovemberDemo && store.showingLatestMonth
                ? "Dernier jour disponible, \(studio.money(store.latestIncrease)) (\(store.latestIncreaseDateLabel))" : "")
            .accessibilityIdentifier("performanceRewardTotal")
            Rectangle().fill(Color(hex: 0xF7F7F7))
                .studioFetchOpacity(periodMotion, during: 1, after: 0, enabled: true)
                .dashboardPosition(x: 16, y: 89.333333, width: 108, height: 38)
                .accessibilityHidden(true)

            Text(store.dateRangeTitle).font(.custom("TikTokSans12pt-Regular", fixedSize: 12.86))
                .foregroundStyle(StudioPalette.secondary)
                .dashboardPosition(x: 16, y: 130.666667, width: viewport.chartWidth, height: 19)
            legend.dashboardPosition(x: 16, y: 160.666667, width: viewport.chartWidth, height: 57.333333)
            RewardChart(store: store, currencySymbol: studio.currency.symbol, tooltipOffset: viewport.canvasWidth >= 440 ? .zero : CGSize(width: 2, height: 4.333333), motion: periodMotion, inspectLatestOnAppear: viewport.canvasWidth >= 440,
                openingFrames: usesNativeOpening ? openingFrames : nil,
                inspectionEnabled: sheet == nil && !qualityPresented, replaySurface: "performance", chartWidth: viewport.chartWidth)
                .frame(width: viewport.chartWidth, height: 186)
                .position(x: viewport.cardCenterX, y: 323)
        }
        .frame(width: viewport.cardWidth, height: viewport.canvasWidth >= 440 ? 431 + 2.0 / 3 : 432)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("performanceRewardsCard")
    }

    private var periodNavigation: some View {
        HStack(spacing: 5) {
            Button { periodMotion.select(store) { store.movePeriod(-1) } } label: {
                DashboardChevron().stroke(.black, lineWidth: 1.3).frame(width: 4, height: 8)
                    .frame(width: 18, height: 28)
            }.accessibilityLabel("Période précédente")
            Button { presentSheet(store.period == .custom ? .dates : .month) } label: {
                Text(store.periodTitle).font(StudioFont.semibold(14)).foregroundStyle(.black).fixedSize()
            }.accessibilityLabel("Sélectionner \(store.periodTitle)")
            Button { periodMotion.select(store) { store.movePeriod(1) } } label: {
                DashboardChevron(right: true).stroke(store.canMoveForward ? .black : Color(hex: 0xAAAAAA), lineWidth: 1.3)
                    .frame(width: 4, height: 8).frame(width: 13, height: 28)
            }.disabled(!store.canMoveForward).accessibilityLabel("Période suivante")
        }
    }

    private func periodPill(_ title: String, width: CGFloat, selected: Bool, chevron: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Text(title).font(.custom("TikTokSans12pt-SemiBold", fixedSize: 13.75))
                if chevron {
                    DashboardChevron(right: true).stroke(selected ? .white : Color(hex: 0x595959), lineWidth: 1.4)
                        .frame(width: 4, height: 6).rotationEffect(.degrees(90))
                }
            }
            .offset(x: chevron ? -1.666667 : (title == "Par an" ? -0.333333 : 0), y: title == "Par mois" ? 0.333333 : 0)
            .foregroundStyle(selected ? .white : Color(hex: 0x595959))
            .frame(width: width, height: 32)
            .background(selected ? .black : StudioPalette.inactive, in: Capsule())
        }.accessibilityLabel(title).accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var legend: some View {
        VStack(spacing: 0) {
            legendRow("Récompense standard", value: store.standardTotal, color: StudioPalette.blue)
            legendRow("Récompense supplémentaire", value: store.additionalTotal, color: StudioPalette.cyan)
        }
        .padding(.horizontal, 12).padding(.vertical, 6.666667)
        .background(.white, in: RoundedRectangle(cornerRadius: 8))
        .overlay(alignment: .top) { RoundedRectangle(cornerRadius: 8).stroke(StudioPalette.border, lineWidth: 0.666667).frame(height: viewport.canvasWidth >= 440 ? 56.666667 : 57.333333) }
    }

    private var skeletonLegend: some View {
        VStack(spacing: 0) {
            skeletonLegendRow("Récompense standard", color: StudioPalette.blue)
            skeletonLegendRow("Récompense supplémentaire", color: StudioPalette.cyan)
        }
        .padding(.horizontal, 12).padding(.vertical, 6.666667)
        .background(.white, in: RoundedRectangle(cornerRadius: 8))
        .overlay(alignment: .top) {
            RoundedRectangle(cornerRadius: 8).stroke(StudioPalette.border, lineWidth: 0.666667)
                .frame(height: 56.666667)
        }
    }

    private func skeletonLegendRow(_ title: String, color: Color) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 8, height: 8)
            Text(title).font(StudioFont.regular(13.333333)).foregroundStyle(Color(hex: 0x595959)).lineLimit(1)
            Spacer(minLength: 0)
            Color.clear.frame(width: 64, height: 18)
        }.frame(height: 22).accessibilityElement(children: .ignore).accessibilityLabel(title)
    }

    private func legendRow(_ title: String, value: Double, color: Color) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 8, height: 8)
            Text(title).font(StudioFont.regular(13.333333)).foregroundStyle(Color(hex: 0x595959)).lineLimit(1)
            Spacer(minLength: 0)
            ZStack(alignment: .trailing) {
                Text(studio.money(value)).font(.custom("TikTokSans12pt-Regular", fixedSize: 13.833333))
                    .foregroundStyle(StudioPalette.secondary)
                    .studioFetchOpacity(periodMotion, during: 0, enabled: true)
                Rectangle().fill(Color(hex: 0xF7F7F7)).frame(width: 64, height: 18)
                    .studioFetchOpacity(periodMotion, during: 1, after: 0, enabled: true)
                    .accessibilityHidden(true)
            }
        }.frame(height: 22)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(title), \(studio.money(value))")
    }

    private var calculationCard: some View {
        let metrics = calculationMetrics
        let showViews = metrics.qualifiedViews >= 1_000 || store.isNovemberDemo
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 8).fill(.white)
            HStack(spacing: 5) {
                Text("Calcul des récompenses").font(StudioFont.bold(16))
                Button { presentSheet(.calculation) } label: { InformationIcon() }
                    .accessibilityLabel("À propos du calcul des récompenses")
            }.dashboardPosition(x: 16, y: 15.333333, width: 340, height: 22)
            metric("Récompenses", value: studio.money(store.total), emphasized: true)
                .dashboardPosition(x: 16, y: 52.666667, width: 120, height: 43)
            metric("RPM", value: metrics.qualifiedViews >= 1_000 ? studio.money(metrics.rpm) : "--")
                .dashboardPosition(x: 148, y: 52.666667, width: 120, height: 43)
            metric("Vues admissibl...", value: showViews
                ? metrics.qualifiedViews.formatted(.number.locale(Locale(identifier: "fr_FR"))) : "Moins de 1 000")
                .dashboardPosition(x: 280, y: 52.666667, width: 108, height: 43)
            ForEach([CGFloat(135.666667), 267.666667], id: \.self) { x in
                Rectangle().fill(StudioPalette.border).dashboardPosition(x: x, y: 56.666667, width: 0.333333, height: 36.666667)
            }
            Rectangle().fill(StudioPalette.border).dashboardPosition(x: 16, y: 111.666667, width: viewport.chartWidth, height: 0.333333)
            Text("Les vidéos doivent comptabiliser au moins 1 000 vues admissibles pour être prises en compte dans le calcul du RPM.")
                .font(StudioFont.regular(13.333333)).foregroundStyle(StudioPalette.secondary).lineSpacing(1.333333)
                .dashboardPosition(x: 16, y: 128.333333, width: viewport.chartWidth, height: 55, alignment: .topLeading)
        }.frame(width: viewport.cardWidth, height: 195)
            .accessibilityIdentifier("rewardCalculation")
    }

    private func metric(_ title: String, value: String, emphasized: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(StudioFont.semibold(13.333333)).lineLimit(1)
            Text(value).font(emphasized ? StudioFont.bold(16) : StudioFont.regular(12.666667))
                .foregroundStyle(emphasized ? .black : StudioPalette.secondary).lineLimit(1).minimumScaleFactor(0.6)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .combine)
    }

    private var qualityCard: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 8).fill(.white)
            Text("Création de vidéos de haute qualité").font(StudioFont.bold(15.666667))
                .dashboardPosition(x: 16, y: 16, width: viewport.chartWidth, height: 22)
            Text("Conseils pour obtenir la récompense supplémentaire.")
                .font(.custom("TikTokSans12pt-Regular", fixedSize: 12.86)).foregroundStyle(StudioPalette.secondary)
                .dashboardPosition(x: 16, y: 39.666667, width: viewport.chartWidth, height: 19)
            categoryTabs.dashboardPosition(x: 0, y: 72, width: viewport.cardWidth, height: 32)
            StudioQualityExamples(category: qualityCategory, leading: 16, visibleExampleIDs: loadedQualityExamples)
                .dashboardPosition(x: 0, y: 120, width: viewport.cardWidth, height: 200)
            Rectangle().fill(StudioPalette.border)
                .dashboardPosition(x: 16, y: 337.333333, width: viewport.chartWidth, height: 0.333333)
            Text("Critères de récompense").font(StudioFont.bold(16))
                .dashboardPosition(x: 16, y: 357.333333, width: viewport.chartWidth, height: 22)
            ForEach(Array(StudioQualityCategory.allCases.enumerated()), id: \.element.id) { index, category in
                criterion(category).dashboardPosition(x: 16, y: 398 + CGFloat(index) * 88, width: viewport.chartWidth, height: 84, alignment: .topLeading)
            }
            Button(action: presentQuality) {
                Text("Voir plus").font(StudioFont.semibold(16)).foregroundStyle(.black)
                    .frame(width: viewport.chartWidth, height: 40)
                    .background(StudioPalette.inactive, in: RoundedRectangle(cornerRadius: 8))
            }.dashboardPosition(x: 16, y: 668, width: viewport.chartWidth, height: 40)
                .accessibilityIdentifier("qualityLearnMore")
        }.frame(width: viewport.cardWidth, height: 724)
            .accessibilityIdentifier("qualityRewardsCard")
    }

    private func selectQualityCategory(_ category: StudioQualityCategory) {
        qualityCategory = category
        guard !category.examples.allSatisfy({ loadedQualityExamples.contains($0.id) }) else { return }
        categoryLoadingTask?.cancel()
        categoryLoadingTask = Task { @MainActor in
            do {
                // Engaging127.875→128.125/128.175; specialist129.075→129.225/129.275.
                try await StudioMotion.pause(category == .specialist ? 0.15 : 0.25)
                loadedQualityExamples.insert(category.examples[category == .specialist ? 0 : 1].id)
                try await StudioMotion.pause(0.05)
                loadedQualityExamples.formUnion(category.examples.map(\.id))
            } catch { }
        }
    }

    private var categoryTabs: some View {
        ScrollViewReader { _ in
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(StudioQualityCategory.allCases) { category in
                        Button {
                            selectQualityCategory(category)
                        } label: {
                            Text(category.title).font(.custom("TikTokSans12pt-SemiBold", fixedSize: 14))
                                .foregroundStyle(qualityCategory == category ? .black : Color(hex: 0x595959))
                                .padding(.horizontal, 12).frame(height: 32)
                                .background(qualityCategory == category ? StudioPalette.inactive : .clear, in: Capsule())
                        }.id(category.id)
                            .accessibilityIdentifier("qualityCategory-\(category.id)")
                            .accessibilityAddTraits(qualityCategory == category ? .isSelected : [])
                    }
                }.padding(.horizontal, 16)
            }.scrollIndicators(.hidden)
        }
    }

    private func criterion(_ category: StudioQualityCategory) -> some View {
        HStack(alignment: .top, spacing: 16) {
            StudioQualitySymbol(category: category).frame(width: 50, height: 50)
                .background(Color(hex: 0xF8F8F8), in: Circle())
            VStack(alignment: .leading, spacing: 4) {
                Text(category.title).font(StudioFont.semibold(16))
                Text(category.summary).font(StudioFont.regular(13.333333))
                    .foregroundStyle(StudioPalette.secondary).lineSpacing(1)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func informationSheet(calculation: Bool) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Spacer()
                Text(calculation ? "Calcul des récompenses" : "Récompenses de créateurs")
                    .font(StudioFont.bold(17))
                Spacer()
                Button(action: dismissSheet) { Image(systemName: "xmark").font(.system(size: 18, weight: .semibold)) }
                    .accessibilityLabel("Fermer")
            }
            if calculation {
                Text("RPM").font(StudioFont.semibold(16))
                Text("Le RPM correspond aux récompenses moyennes pour 1 000 vues admissibles.")
                Text("Vues admissibles").font(StudioFont.semibold(16))
                Text("Les vidéos doivent comptabiliser au moins 1 000 vues admissibles pour être prises en compte dans le calcul du RPM.")
            } else {
                Text("Récompense standard").font(StudioFont.semibold(16))
                Text("Les récompenses estimées comprennent la récompense standard et la récompense supplémentaire de la période sélectionnée.")
                Text("Récompense supplémentaire").font(StudioFont.semibold(16))
                Text("Crée des vidéos de haute qualité qui répondent aux critères de récompense.")
            }
        }
        .font(StudioFont.regular(14)).foregroundStyle(.black)
        .padding(20).padding(.bottom, 32).frame(width: viewport.canvasWidth)
        .background(.white, in: UnevenRoundedRectangle(topLeadingRadius: 14, topTrailingRadius: 14))
    }
}
