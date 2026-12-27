import SwiftUI

/// Recreates the recorded setup screens locally. The recorded journey stops
/// before document capture, so this view never requests camera or identity data.
struct StudioSetupView: View {
    @Environment(\.dashboardViewport) private var viewport
    @ObservedObject var studio: StudioStore
    @Environment(\.studioMovingChrome) private var inheritedMovingChrome
    let close: () -> Void
    let initialLoading: Bool
    @State private var configurationLoading: Bool
    @State private var configurationLoadingBackground = false
    @State private var documentPhase = DocumentPhase.ready
    @State private var documentProgress: CGFloat = 0
    @State private var documentMoving = false
    @State private var documentSubmission = false
    @State private var preparationLoading = false
    @State private var preparationProgress: CGFloat = 0
    @State private var preparationMoving = false
    @State private var countryProgress: CGFloat = 1
    @State private var exitProgress: CGFloat = 1
    @State private var exitSubmitting = false
    @State private var appliedLaunchArguments = false
    @State private var journeyTask: Task<Void, Never>?
    @State private var sheetTask: Task<Void, Never>?

    init(studio: StudioStore, close: @escaping () -> Void, initialLoading: Bool = false) {
        self.studio = studio
        self.close = close
        self.initialLoading = initialLoading
        _configurationLoading = State(initialValue: initialLoading)
    }
    @State private var stage: Stage = .configuration
    @State private var document = Document.identity
    @State private var country = "France"
    @State private var countryPresented = false
    @State private var exitPresented = false
    @State private var exitReason: Int?
    @State private var consent = false
    @State private var toast = false
    @State private var localInformation: String?

    private enum Stage { case configuration, document, prepare }
    private enum DocumentPhase { case blank, back, skeleton, ready }
    private enum Document: String, CaseIterable {
        case identity = "Carte d’identité", driving = "Permis de conduire", passport = "Passeport"
        var icon: String {
            switch self { case .identity: "person.text.rectangle.fill"; case .driving: "creditcard.fill"; case .passport: "book.closed.fill" }
        }
    }

    var body: some View {
        GeometryReader { geometry in
            let height = geometry.size.height
            ZStack(alignment: .topLeading) {
                if stage == .configuration || documentMoving {
                    configurationPage(height: height)
                        .environment(\.studioMovingChrome, inheritedMovingChrome || documentMoving || preparationMoving)
                        .overlay(Color.black.opacity(0.1 * documentProgress).allowsHitTesting(false))
                        .clipShape(RoundedRectangle(cornerRadius: documentMoving ? 53.333333 : 0, style: .continuous))
                        .offset(x: -0.3 * viewport.canvasWidth * documentProgress)
                        .allowsHitTesting(stage == .configuration && !configurationLoading)
                        .accessibilityHidden(stage != .configuration || configurationLoading)
                }
                if stage == .document || documentMoving || preparationMoving {
                    documentPage(height: height)
                        .environment(\.studioMovingChrome, inheritedMovingChrome || documentMoving || preparationMoving)
                        .overlay(Color.black.opacity(0.1 * preparationProgress).allowsHitTesting(false))
                        .clipShape(RoundedRectangle(cornerRadius: documentMoving || preparationMoving ? 53.333333 : 0, style: .continuous))
                        .offset(x: viewport.canvasWidth * (1 - documentProgress) - 0.3 * viewport.canvasWidth * preparationProgress)
                        .allowsHitTesting(stage == .document)
                        .accessibilityHidden(stage != .document)
                }
                if stage == .prepare || preparationMoving {
                    Group {
                        if preparationLoading {
                            ZStack(alignment: .topLeading) {
                                StudioLoadingScreen(time: "13:55", battery: 82, centerY: height / 2 + 45.166667,
                                                    loaderStyle: .verification)
                                verificationClose
                            }
                        } else {
                            preparation(height: height)
                        }
                    }
                    .frame(width: viewport.canvasWidth, height: height)
                    .environment(\.studioMovingChrome, inheritedMovingChrome || documentMoving || preparationMoving)
                    .clipShape(RoundedRectangle(cornerRadius: preparationMoving ? 53.333333 : 0, style: .continuous))
                    .offset(x: viewport.canvasWidth * (1 - preparationProgress))
                    .allowsHitTesting(stage == .prepare)
                    .accessibilityHidden(stage != .prepare)
                }
                if (documentMoving || preparationMoving) && !inheritedMovingChrome {
                    StudioStatusBar(time: preparationMoving || toast ? "13:55" : "13:54", battery: 82)
                        .frame(width: viewport.canvasWidth).allowsHitTesting(false).zIndex(10)
                }
            }
            .frame(width: viewport.canvasWidth, height: height, alignment: .topLeading)
            .clipped()
        }
        .alert("Aperçu local", isPresented: Binding(get: { localInformation != nil }, set: { if !$0 { localInformation = nil } })) {
            Button("Compris", role: .cancel) { localInformation = nil }
        } message: { Text(localInformation ?? "") }
        .onAppear {
            guard !appliedLaunchArguments else { return }
            appliedLaunchArguments = true
            applyLaunchArguments()
            if configurationLoading { beginConfigurationLoading() }
        }
        .onDisappear { journeyTask?.cancel(); sheetTask?.cancel() }
        .accessibilityElement(children: .contain).accessibilityIdentifier("studioSetup")
    }

    private func configurationPage(height: CGFloat) -> some View {
        Group {
            if configurationLoading {
                StudioLoadingScreen(time: "13:54", battery: 82,
                                    background: configurationLoadingBackground ? StudioPalette.background : .white,
                                    centerY: height / 2,
                                    phaseOffset: configurationLoadingBackground ? 0 : 0.416667)
            } else {
                StudioPage(title: "", time: "13:54", battery: 82, background: StudioPalette.background, back: cancelAndClose) {
                    configuration.frame(width: viewport.canvasWidth, height: max(835, height - 91), alignment: .topLeading)
                }
            }
        }.frame(width: viewport.canvasWidth, height: height, alignment: .topLeading)
    }

    private func documentPage(height: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            if documentPhase == .blank || documentPhase == .back {
                StudioLoadingScreen(title: documentPhase == .back ? "" : nil,
                                    time: "13:54", battery: 82, centerY: height / 2 + 23.166667,
                                    phaseOffset: documentPhase == .blank ? 0.833333 : 0,
                                    loaderStyle: documentPhase == .back ? .documentSDK : .recordedWhite,
                                    back: returnToConfiguration)
            } else {
                StudioPage(title: "Sélectionne un document d’identité", time: toast ? "13:55" : "13:54", battery: 82,
                           back: returnToConfiguration) {
                    documentSelection(height: height - 91)
                }
            }
            if countryPresented {
                Color.black.opacity(128.0 / 255.0 * countryProgress)
                    .frame(width: viewport.canvasWidth, height: height - 47).offset(y: 47)
                    .onTapGesture(perform: dismissCountry)
                StudioCountryPicker(selected: country, close: dismissCountry) { selected in
                    country = selected
                    dismissCountry()
                }
                .frame(width: viewport.canvasWidth, height: height - 91)
                .position(x: viewport.centerX, y: 91 + (height - 91) / 2)
                .offset(y: (height - 91) * (1 - countryProgress))
                .opacity(countryProgress)
                .simultaneousGesture(DragGesture(minimumDistance: 14).onEnded { value in
                    if value.startLocation.y < 65 && value.translation.height > 70 { dismissCountry() }
                })
            }
            if exitPresented {
                Color.black.opacity(128.0 / 255.0 * exitProgress)
                    .frame(width: viewport.canvasWidth, height: height - 47).offset(y: 47)
                exitSheet(height: height)
                    .offset(y: (exitReason == 0 ? 715.333 : 658.667) * (1 - exitProgress))
                    .opacity(exitProgress)
            }
            if toast {
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 15.333333, style: .circular)
                        .fill(Color(hex: 0x525252))
                    Path { path in
                        path.move(to: CGPoint(x: 19.333333, y: 24.666667))
                        path.addLine(to: CGPoint(x: 23, y: 28))
                        path.addLine(to: CGPoint(x: 29.666667, y: 19.333333))
                    }.stroke(Color(hex: 0x0BE09C), style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                    Text("Merci pour ton commentaire")
                        .font(.custom("TikTokSans12pt-SemiBold", fixedSize: 13.9425))
                        .foregroundStyle(Color(hex: 0xF6F6F6)).fixedSize()
                        .position(x: 136.846, y: 24.666667)
                }
                .frame(width: 250, height: 48)
                .shadow(color: .black.opacity(0.12), radius: 6, x: 0, y: 1)
                .position(x: viewport.centerX, y: 127)
                .transition(.opacity.combined(with: .scale(scale: 0.8)))
                .accessibilityLabel("Merci pour ton commentaire")
                .accessibilityIdentifier("setupFeedbackToast")
            }
        }.frame(width: viewport.canvasWidth, height: height, alignment: .topLeading)
    }

    private var verificationClose: some View {
        Button(action: closePreparation) {
            Image(systemName: "xmark").font(.system(size: 21, weight: .regular)).foregroundStyle(.black)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).position(x: 28, y: 69 + viewport.topAdjustment)
            .accessibilityIdentifier("setupVerificationClose")
    }

    private func beginConfigurationLoading() {
        journeyTask?.cancel()
        journeyTask = Task { @MainActor in
            do {
                try await StudioMotion.pause(0.966667)
                configurationLoadingBackground = true
                try await StudioMotion.pause(0.683333)
                configurationLoading = false
            } catch {}
        }
    }

    private func beginDocument() {
        journeyTask?.cancel()
        documentPhase = .blank
        documentProgress = 0
        documentMoving = true
        documentSubmission = false
        stage = .document
        journeyTask = Task { @MainActor in
            do {
                await Task.yield()
                withAnimation(StudioMotion.animation("document-push")) { documentProgress = 1 }
                let movement = StudioMotion.curve("document-push").duration
                try await StudioMotion.pause(movement)
                documentMoving = false
                try await StudioMotion.pause(max(0, 1.35 - movement))
                documentPhase = .back
                try await StudioMotion.pause(0.55)
                documentPhase = .skeleton
                try await StudioMotion.pause(1.0 / 30.0)
                documentPhase = .ready
            } catch {}
        }
    }

    private func beginPreparation() {
        guard !documentSubmission else { return }
        journeyTask?.cancel()
        documentSubmission = true
        consent = false
        journeyTask = Task { @MainActor in
            do {
                // The source keeps the document form in place for 1.0167 s,
                // then cuts to a white X-only canvas before Shufti renders.
                try await StudioMotion.pause(1.016667)
                preparationLoading = true
                preparationProgress = 1
                stage = .prepare
                try await StudioMotion.pause(3.185)
                preparationLoading = false
            } catch {}
        }
    }

    private func closePreparation() {
        journeyTask?.cancel()
        preparationMoving = true
        stage = .document
        journeyTask = Task { @MainActor in
            do {
                withAnimation(StudioMotion.pagePop) { preparationProgress = 0 }
                try await StudioMotion.pause(0.4)
                documentSubmission = false
                let movement = StudioMotion.curve("page-pop").duration
                try await StudioMotion.pause(max(0, movement - 0.4))
                preparationMoving = false
                preparationLoading = false
                try await StudioMotion.pause(max(0, 0.85 - max(0.4, movement)))
                presentExit()
            } catch {}
        }
    }

    private func presentCountry() {
        guard documentPhase == .ready && !documentSubmission else { return }
        sheetTask?.cancel()
        countryProgress = 0
        countryPresented = true
        sheetTask = Task { @MainActor in
            await Task.yield()
            guard !Task.isCancelled else { return }
            withAnimation(StudioMotion.animation("country-open")) { countryProgress = 1 }
        }
    }

    private func dismissCountry() {
        sheetTask?.cancel()
        sheetTask = Task { @MainActor in
            do {
                withAnimation(StudioMotion.animation("country-close")) { countryProgress = 0 }
                try await StudioMotion.pause(StudioMotion.curve("country-close").duration)
                countryPresented = false
            } catch {}
        }
    }

    private func presentExit() {
        exitReason = nil
        exitSubmitting = false
        exitProgress = 0
        exitPresented = true
        sheetTask?.cancel()
        sheetTask = Task { @MainActor in
            await Task.yield()
            guard !Task.isCancelled else { return }
            withAnimation(StudioMotion.animation("exit-open")) { exitProgress = 1 }
        }
    }

    private func dismissExit(returnToPreparation: Bool = false) {
        guard !exitSubmitting else { return }
        sheetTask?.cancel()
        sheetTask = Task { @MainActor in
            do {
                withAnimation(StudioMotion.animation("exit-close")) { exitProgress = 0 }
                try await StudioMotion.pause(StudioMotion.curve("exit-close").duration)
                exitPresented = false
                if returnToPreparation {
                    preparationLoading = false
                    preparationProgress = 1
                    stage = .prepare
                }
            } catch {}
        }
    }

    private func submitExit() {
        guard exitReason != nil && !exitSubmitting else { return }
        journeyTask?.cancel()
        exitSubmitting = true
        journeyTask = Task { @MainActor in
            do {
                try await StudioMotion.pause(0.2)
                withAnimation(StudioMotion.animation("setup-toast-in")) { toast = true }
                try await StudioMotion.pause(1.016667)
                // The sheet stays attached to the document page during this
                // horizontal return; no vertical dismissal is in the source.
                documentMoving = true
                withAnimation(StudioMotion.pagePop) { documentProgress = 0 }
                try await StudioMotion.pause(StudioMotion.curve("page-pop").duration)
                stage = .configuration
                documentMoving = false
                exitPresented = false
                toast = false
                exitSubmitting = false
                documentSubmission = false
            } catch {}
        }
    }

    private func returnToConfiguration() {
        journeyTask?.cancel()
        sheetTask?.cancel()
        countryPresented = false
        exitPresented = false
        documentMoving = true
        journeyTask = Task { @MainActor in
            do {
                withAnimation(StudioMotion.pagePop) { documentProgress = 0 }
                try await StudioMotion.pause(StudioMotion.curve("page-pop").duration)
                stage = .configuration
                documentMoving = false
                documentPhase = .ready
                documentSubmission = false
            } catch {}
        }
    }

    private func cancelAndClose() {
        journeyTask?.cancel()
        sheetTask?.cancel()
        close()
    }

    private var configuration: some View {
        ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(["Finalise la configuration", "pour recevoir des", "paiements"], id: \.self) { line in
                    Text(line).font(.custom("TikTokSans36pt-Bold", fixedSize: 32)).fixedSize()
                        .frame(width: 364, height: 115.0 / 3.0, alignment: .topLeading)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Finalise la configuration pour recevoir des paiements")
            .dashboardPosition(x: 32, y: 22.666667, width: 364, height: 112, alignment: .topLeading)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(["Vérifie ton identité pour configurer tes informations", "de paiement et fiscales."], id: \.self) { line in
                    Text(line).font(StudioFont.regular(15.14)).foregroundStyle(Color(hex: 0x535353)).fixedSize()
                        .frame(width: 364, height: 58.0 / 3.0, alignment: .topLeading)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Vérifie ton identité pour configurer tes informations de paiement et fiscales.")
            .dashboardPosition(x: 32, y: 151, width: 364, height: 41, alignment: .topLeading)
            RoundedRectangle(cornerRadius: 14).fill(.white)
                .dashboardPosition(x: 16, y: 221, width: 396, height: 328)
            Text("Vérifie ton identité").font(StudioFont.bold(16.85))
                .dashboardPosition(x: 32, y: 235.9, width: 364, height: 25)
            Text("Choisis le type de compte qui correspond le mieux à\ntes paiements de récompenses et à ta situation fiscale.")
                .font(StudioFont.regular(14.28)).lineSpacing(-0.7).foregroundStyle(StudioPalette.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .dashboardPosition(x: 32, y: 262.666667, width: 364, height: 38, alignment: .topLeading)
            Image(systemName: "person").font(.system(size: 18, weight: .medium))
                .dashboardPosition(x: 32, y: 318, width: 20, height: 22, alignment: .center)
            Text("Personnel").font(StudioFont.semibold(15.1))
                .dashboardPosition(x: 64, y: 316.333333, width: 260, height: 22)
            radio(selected: true).position(x: 384, y: 327)
            Text("Pour les créateurs qui reçoivent des\nrécompenses en leur nom propre.")
                .font(StudioFont.regular(13.333333)).lineSpacing(-1).foregroundStyle(StudioPalette.secondary)
                .dashboardPosition(x: 64, y: 341, width: 305, height: 38, alignment: .topLeading)
            Image(systemName: "briefcase").font(.system(size: 18, weight: .medium))
                .foregroundStyle(Color(hex: 0xA4A4A4))
                .dashboardPosition(x: 32, y: 389, width: 20, height: 22, alignment: .center)
            Text("Organisation").font(StudioFont.semibold(15.1)).foregroundStyle(Color(hex: 0xA4A4A4))
                .dashboardPosition(x: 64, y: 388.666667, width: 260, height: 22)
            radio(selected: false, disabled: true).position(x: 384, y: 399)
            Text("Pour les entreprises qui reçoivent des\nrécompenses au nom d'un créateur ou d'une\néquipe. Une fois la vérification effectuée, tu ne\npourras pas passer à un compte Personnel.")
                .font(StudioFont.regular(13.333333)).lineSpacing(-0.333333).foregroundStyle(Color(hex: 0xA4A4A4))
                .fixedSize(horizontal: false, vertical: true)
                .dashboardPosition(x: 64, y: 413, width: 313, height: 72, alignment: .topLeading)
            pinkButton("Vérifier", radius: 20, action: beginDocument)
                .dashboardPosition(x: 32, y: 493, width: 364, height: 40)
                .accessibilityIdentifier("setupVerify")
            RoundedRectangle(cornerRadius: 14).fill(.white)
                .dashboardPosition(x: 16, y: 561, width: 396, height: 75)
            Text("Configure les informations de paiement\net fiscales")
                .font(StudioFont.bold(17)).lineSpacing(-0.333333).foregroundStyle(Color(hex: 0x808080))
                .fixedSize(horizontal: false, vertical: true)
                .dashboardPosition(x: 32, y: 576.7, width: 350, height: 43, alignment: .topLeading)
            Image(systemName: "lock").font(.system(size: 19, weight: .medium)).foregroundStyle(Color(hex: 0x808080))
                .position(x: 386, y: 601)
        }
    }

    private func documentSelection(height: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            HStack(spacing: 7) {
                Image(systemName: "checkmark.shield.fill").font(.system(size: 14))
                Text("Tes informations seront sécurisées").font(StudioFont.medium(12.5))
                DashboardChevron(right: true).stroke(Color(hex: 0x087F6C), lineWidth: 1.2).frame(width: 4, height: 7)
            }
            .foregroundStyle(Color(hex: 0x087F6C))
            .frame(width: 257, height: 28)
            .background(Color(hex: 0xE1FAF2), in: Capsule())
            .dashboardPosition(x: 32, y: 16, width: 257, height: 28)
            HStack(spacing: 7) {
                Text("Pays/région de délivrance").font(StudioFont.semibold(15.3))
                InformationIcon().frame(width: 13, height: 13)
            }.dashboardPosition(x: 36, y: 82.666667, width: 255, height: 22)
            Button(action: presentCountry) {
                HStack {
                    if documentPhase != .skeleton { Text(country).font(StudioFont.regular(17)); Spacer() }
                    DashboardChevron(right: true).stroke(StudioPalette.secondary, lineWidth: 1.6)
                        .frame(width: 5, height: 10).rotationEffect(.degrees(90)).padding(.trailing, 4)
                    if documentPhase == .skeleton { Spacer() }
                }.foregroundStyle(.black).padding(.horizontal, 12)
                    .frame(width: 364, height: 48).background(Color(hex: 0xF0F0F0))
            }.buttonStyle(.plain)
                .dashboardPosition(x: 32, y: 112, width: 364, height: 48)
                .accessibilityIdentifier("setupCountry")
            Text("Type de document d'identité").font(StudioFont.semibold(15.3))
                .dashboardPosition(x: 36, y: 198, width: 355, height: 22)
            if documentPhase == .skeleton {
                StudioLoader().position(x: viewport.centerX, y: 251)
            } else {
                VStack(spacing: 8.5) {
                    documentRow(.identity, height: 72.3)
                    documentRow(.driving, height: 49)
                    documentRow(.passport, height: 49)
                }.dashboardPosition(x: 32, y: 227.3, width: 364, height: 187.3, alignment: .topLeading)
                    .disabled(documentSubmission)
            }
            Button { localInformation = "Ce parcours reproduit les écrans fournis. Aucune pièce d’identité n’est demandée ni transmise." } label: {
                HStack(spacing: 5) {
                    Text("Besoin d'aide ?").font(StudioFont.semibold(15))
                    DashboardChevron(right: true).stroke(.black, lineWidth: 1.4).frame(width: 5, height: 9)
                }.foregroundStyle(.black)
            }.dashboardPosition(x: 36, y: documentPhase == .skeleton ? 284 : 433, width: 200, height: 24)
            VStack(spacing: -0.666667) {
                Text("En appuyant sur « Suivant », tu reconnais avoir lu la")
                    .font(StudioFont.regular(13.75)).foregroundStyle(Color(hex: 0x535353))
                Text("Politique de confidentialité TikTok.").font(StudioFont.semibold(13.625))
            }.multilineTextAlignment(.center)
                .dashboardPosition(x: 32, y: max(560, height - 153.333333), width: 364, height: 36, alignment: .center)
            pinkButton("Suivant", radius: 10, enabled: documentPhase == .ready && !documentSubmission, loading: documentSubmission, action: beginPreparation)
                .dashboardPosition(x: 32, y: max(610, height - 98), width: 364, height: 52)
                .accessibilityIdentifier("setupDocumentNext")
        }.frame(width: viewport.canvasWidth, height: height, alignment: .topLeading)
    }

    private func documentRow(_ value: Document, height: CGFloat) -> some View {
        Button { document = value } label: {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 8).fill(.white)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(document == value ? StudioPalette.pink.opacity(documentSubmission ? 0.35 : 1) : Color(hex: 0xD2D2D2), lineWidth: 1))
                Image("Studio-Document-\(value == .identity ? "Identity" : value == .driving ? "Driving" : "Passport")")
                    .resizable().frame(width: 24, height: 24)
                    .position(x: 23, y: value == .identity ? 24.666667 : value == .driving ? 25 : 25.333333)
                Text(value.rawValue).font(StudioFont.regular(15.2))
                    .dashboardPosition(x: 45, y: 13, width: 265, height: 24)
                radio(selected: document == value).opacity(documentSubmission ? 0.35 : 1).position(x: 340, y: 24)
                if value == .identity {
                    Text("Recommandé").font(StudioFont.medium(10.8)).foregroundStyle(StudioPalette.pink)
                        .padding(.horizontal, 6).frame(height: 17)
                        .background(Color(hex: 0xFFF0F4), in: RoundedRectangle(cornerRadius: 4))
                        .dashboardPosition(x: 45, y: 43, width: 88, height: 17)
                }
            }.frame(width: 364, height: height)
        }.buttonStyle(.plain)
            .accessibilityIdentifier("setupDocument-\(value == .identity ? "identity" : value == .driving ? "driving" : "passport")")
    }

    private func preparation(height: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            Color.white
            StudioStatusBar(time: "13:55", battery: 82)
            verificationClose
            HStack(spacing: 24) {
                Text("FR").font(.system(size: 15))
                Image(systemName: "questionmark.circle").font(.system(size: 24, weight: .medium))
            }.foregroundStyle(Color(hex: 0x181823)).position(x: 380, y: 114)
            Text(document == .passport ? "Préparez votre passeport" : document == .driving ? "Préparez votre permis de conduire" : "Préparez votre carte d'identité")
                .font(.system(size: 25.75, weight: .bold)).tracking(0.344444).lineLimit(1).minimumScaleFactor(0.8)
                .dashboardPosition(x: 32, y: 164.666667, width: 364, height: 30, alignment: .center)
            Text("Tu dois prendre une photo du recto et du verso du\ndocument d'identité.")
                .font(.system(size: 15.2)).foregroundStyle(Color(hex: 0x444444))
                .multilineTextAlignment(.center)
                .dashboardPosition(x: 31.666667, y: 206.033333, width: 364, height: 39, alignment: .center)
            Image("Studio-IDCard").resizable().frame(width: 153.667, height: 94.333)
                .position(x: 215.5, y: 340.833)
            Image("Studio-IDExamples").resizable().frame(width: 276.667, height: 60)
                .position(x: 214.333, y: 441)
            HStack(alignment: .top, spacing: 0) {
                preparationCaption(["Pas de", "recadrage"], width: 105)
                preparationCaption(["Pas de flou"], width: 90)
                preparationCaption(["Pas", "d'éblouissement"], width: 123)
            }.font(.system(size: 13)).lineSpacing(-1.333333).foregroundStyle(Color(hex: 0x696969)).multilineTextAlignment(.center)
                .dashboardPosition(x: 59.666667, y: 479.333333, width: 318, height: 48, alignment: .topLeading)
            RoundedRectangle(cornerRadius: 10).fill(Color(hex: 0xF8F8F8))
                .dashboardPosition(x: 32, y: 554.3, width: 364, height: 130)
            Text("Évite d'utiliser :").font(.system(size: 16)).tracking(-0.333333).foregroundStyle(Color(hex: 0x444444))
                .dashboardPosition(x: 48, y: 568.666667, width: 332, height: 23)
            Text("•  Un document d'identité photocopié ou\n    imprimé")
                .font(.system(size: 15.5)).foregroundStyle(Color(hex: 0x191923))
                .dashboardPosition(x: 45.333333, y: 600.633333, width: 338, height: 45, alignment: .topLeading)
            Text("•  Un document d'identité expiré")
                .font(.system(size: 15.5)).foregroundStyle(Color(hex: 0x191923))
                .dashboardPosition(x: 45.666667, y: 649.3, width: 338, height: 25, alignment: .topLeading)
            Button { consent.toggle() } label: {
                HStack(alignment: .top, spacing: 10) {
                    Circle().stroke(consent ? StudioPalette.pink : Color(hex: 0xEA4C4C), lineWidth: 1)
                        .background(consent ? StudioPalette.pink : .clear, in: Circle())
                        .overlay { if consent { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white) } }
                        .frame(width: 15, height: 15).padding(.top, 3)
                    Text("J'accepte que ShuftiPro Limited utilise et stocke mes\ndonnées personnelles et biométriques, et je confirme que\nj'ai 18 ans ou plus. ")
                    + Text("Politique de Confidentialité").fontWeight(.semibold)
                }.font(.system(size: 12.5)).tracking(-0.3141).lineSpacing(4.333333).foregroundStyle(Color(hex: 0x242429))
                    .multilineTextAlignment(.leading)
            }.buttonStyle(.plain)
                .dashboardPosition(x: 32, y: height - 163, width: 364, height: 70, alignment: .topLeading)
                .accessibilityIdentifier("setupConsent")
            pinkButton("Suivant", radius: 8, plain: true) {
                localInformation = "La reproduction s’arrête à cette étape. Aucun document ni selfie n’est demandé ou envoyé."
            }
            .dashboardPosition(x: 32, y: max(810, height - 99), width: 364, height: 44)
            .accessibilityIdentifier("setupPrepareNext")
            HStack(spacing: 4) {
                Text("© Offert par").font(.system(size: 8.8)).foregroundStyle(Color(hex: 0x9AA9BC))
                Image("Studio-ShuftiLogo").resizable().frame(width: 50, height: 16.667)
            }.dashboardPosition(x: 154.666667, y: height - 26.333333, width: 120, height: 18, alignment: .center)
        }.frame(width: viewport.canvasWidth, height: height)
    }

    private func preparationCaption(_ lines: [String], width: CGFloat) -> some View {
        VStack(spacing: 0) {
            ForEach(lines, id: \.self) { line in
                Text(line).frame(width: width, height: 13, alignment: .top)
            }
        }.frame(width: width, alignment: .top)
    }

    private func exitSheet(height: CGFloat) -> some View {
        let selectedHeight: CGFloat = exitReason == 0 ? 715.333 : 658.667
        return ZStack(alignment: .topLeading) {
            UnevenRoundedRectangle(topLeadingRadius: 26, topTrailingRadius: 26).fill(.white)
            Button { dismissExit() } label: {
                Image(systemName: "xmark").font(.system(size: 16, weight: .medium)).foregroundStyle(.black).frame(width: 44, height: 44)
            }.position(x: viewport.trailing(400), y: 26)
                .accessibilityIdentifier("setupExitDismiss")
            Text("Avant de quitter la page,\npartage la raison de ton départ")
                .font(StudioFont.bold(23.45)).multilineTextAlignment(.center)
                .dashboardPosition(x: 32, y: 49, width: 364, height: 65, alignment: .center)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(Self.exitReasons.enumerated()), id: \.offset) { index, reason in
                    Button { exitReason = index } label: {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 7) {
                                Text(reason).font(StudioFont.semibold(16)).tracking(0.025).multilineTextAlignment(.leading)
                                if index == 0 && exitReason == 0 {
                                    Text("Ce n'est pas grave, nous t'enverrons une notification via ta boîte de réception dans 72 heures pour terminer ultérieurement.")
                                        .font(StudioFont.regular(14)).foregroundStyle(StudioPalette.secondary).multilineTextAlignment(.leading)
                                }
                            }
                            Spacer(minLength: 4)
                            radio(selected: exitReason == index).padding(.top, 1)
                        }.foregroundStyle(.black).frame(width: 364, alignment: .leading)
                            .padding(.top, 18).padding(.bottom, index == 0 ? 13 : 15)
                    }.buttonStyle(.plain)
                        .accessibilityIdentifier("setupExitReason-\(index)")
                }
            }.dashboardPosition(x: 32, y: 126.667, width: 364, height: selectedHeight - 288, alignment: .topLeading)
                .disabled(exitSubmitting)
            pinkButton("Envoyer et quitter", radius: 10, enabled: exitReason != nil && !exitSubmitting, action: submitExit)
            .dashboardPosition(x: 48, y: selectedHeight - 167, width: 332, height: 52)
            .accessibilityIdentifier("setupExitSubmit")
            Button { dismissExit(returnToPreparation: true) } label: {
                Text("Retour à la vérification").font(StudioFont.semibold(16)).foregroundStyle(.black)
                    .frame(width: 364, height: 44)
            }.dashboardPosition(x: 32, y: selectedHeight - 105, width: 364, height: 44)
        }
        .frame(width: viewport.canvasWidth, height: selectedHeight)
        .position(x: viewport.centerX, y: height - selectedHeight / 2)
        .accessibilityElement(children: .contain).accessibilityIdentifier("setupExitSheet")
    }

    private func radio(selected: Bool, disabled: Bool = false) -> some View {
        Circle().stroke(selected ? StudioPalette.pink : Color(hex: 0xD2D2D2), lineWidth: selected ? 7 : 1.4)
            .background(disabled ? Color(hex: 0xF0F0F0) : .white, in: Circle())
            .frame(width: selected ? 15 : 21, height: selected ? 15 : 21)
            .frame(width: 22, height: 22)
    }

    private func pinkButton(_ title: String, radius: CGFloat, enabled: Bool = true, plain: Bool = false, loading: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack {
                if loading { StudioSetupButtonSpinner() }
                else { Text(title).font(plain ? .system(size: 17) : StudioFont.semibold(17)).foregroundStyle(.white) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(enabled || loading ? StudioPalette.pink : Color(hex: 0xFFABBE), in: RoundedRectangle(cornerRadius: radius))
            .contentShape(RoundedRectangle(cornerRadius: radius))
        }.buttonStyle(StudioSetupButtonStyle()).disabled(!enabled)
    }

    private static let exitReasons = [
        "Je n'ai aucun document d'identité avec moi",
        "Je suis préoccupé(e) par la confidentialité des données",
        "Je rencontre des difficultés pour téléverser ma pièce d'identité",
        "Je ne comprends pas pourquoi mon identité doit être vérifiée",
        "Autre",
    ]

    private func applyLaunchArguments() {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-studio-setup-stage"), arguments.indices.contains(index + 1) else { return }
        configurationLoading = false
        documentProgress = 1
        // Direct reference launches must show the selected page at its resting
        // position; only preparation has an outgoing document page.
        preparationProgress = ["prepare", "shufti"].contains(arguments[index + 1]) ? 1 : 0
        documentPhase = .ready
        switch arguments[index + 1] {
        case "document": stage = .document
        case "country": stage = .document; countryPresented = true
        case "prepare", "shufti": stage = .prepare
        case "exit": stage = .document; exitPresented = true
        case "exit-selected": stage = .document; exitPresented = true; exitReason = 0
        case "toast": stage = .document; exitPresented = true; exitReason = 0; toast = true; exitSubmitting = true
        default: break
        }
    }
}

private struct StudioSetupButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.brightness(configuration.isPressed ? -0.06 : 0)
    }
}

private struct StudioSetupButtonSpinner: View {
    @Environment(\.dashboardViewport) private var viewport
    @State private var started = Date()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { context in
            Circle().trim(from: 0, to: 0.875).stroke(.white, style: StrokeStyle(lineWidth: 2.1, lineCap: .round))
                .frame(width: 16, height: 16)
                .rotationEffect(.radians(context.date.timeIntervalSince(started) * (2 * .pi) + 0.846485))
        }.frame(width: 18, height: 18)
            .accessibilityLabel("Chargement")
            .allowsHitTesting(false)
    }
}

private struct StudioCountryPicker: View {
    @Environment(\.dashboardViewport) private var viewport
    let selected: String
    let close: () -> Void
    let choose: (String) -> Void
    @State private var query = ""

    private static let promoted = ["France", "Afghanistan", "Brésil", "Algérie", "Turquie"]
    private static let countries: [String] = {
        let locale = Locale(identifier: "fr_FR")
        let overrides = ["US": "États-Unis d'Amérique", "KR": "Corée du Sud", "TR": "Turquie", "MM": "Myanmar", "MK": "Macédoine du Nord"]
        return Array(Set(Locale.Region.isoRegions.map(\.identifier).filter { $0.count == 2 }
            .compactMap { code in overrides[code] ?? locale.localizedString(forRegionCode: code) }))
            .filter { !promoted.contains($0) && !["Antarctique", "Île Bouvet", "Îles Heard et McDonald", "Territoire britannique de l’océan Indien", "Wallis-et-Futuna"].contains($0) }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }()
    private var groups: [(String, [String])] {
        let matches = Self.countries.filter { query.isEmpty || $0.localizedCaseInsensitiveContains(query) }
        let grouped = Dictionary(grouping: matches) { name in
            String(name.folding(options: [.caseInsensitive], locale: Locale(identifier: "fr_FR")).prefix(1))
        }
        return grouped.keys.sorted().map { ($0, grouped[$0] ?? []) }
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                UnevenRoundedRectangle(topLeadingRadius: 26, topTrailingRadius: 26).fill(.white)
                Text("Sélectionner le pays ou la région").font(StudioFont.bold(17))
                    .dashboardPosition(x: 32, y: 11, width: 364, height: 30, alignment: .center)
                Button(action: close) {
                    Image(systemName: "xmark").font(.system(size: 21, weight: .medium)).foregroundStyle(.black).frame(width: 44, height: 44)
                }.position(x: viewport.trailing(400), y: 26)
                    .accessibilityIdentifier("setupCountryClose")
                Rectangle().fill(Color(hex: 0xE3E3E5)).frame(width: viewport.canvasWidth, height: 0.5).offset(y: 51.3)
                HStack(spacing: 9) {
                    Image(systemName: "magnifyingglass").font(.system(size: 20))
                    TextField("", text: $query, prompt: Text("Rechercher").foregroundStyle(Color(hex: 0x989FAB)))
                        .font(StudioFont.regular(17)).autocorrectionDisabled()
                        .accessibilityIdentifier("setupCountrySearch")
                }.padding(.horizontal, 8).frame(width: 396, height: 36)
                    .background(Color(hex: 0xF0F0F0), in: RoundedRectangle(cornerRadius: 8))
                    .dashboardPosition(x: 16, y: 64, width: 396, height: 36)
                ScrollViewReader { proxy in
                    ZStack(alignment: .trailing) {
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 0) {
                                if query.isEmpty {
                                    Text("Tu peux sélectionner").font(StudioFont.semibold(15))
                                        .frame(width: 396, height: 33, alignment: .leading)
                                    ForEach(Self.promoted, id: \.self) { countryRow($0) }
                                } else {
                                    ForEach(Self.promoted.filter { $0.localizedCaseInsensitiveContains(query) }, id: \.self) { countryRow($0) }
                                }
                                ForEach(groups, id: \.0) { letter, countries in
                                    Text(letter).font(StudioFont.semibold(15))
                                        .frame(width: 396, height: 34, alignment: .leading).id(letter)
                                    ForEach(countries, id: \.self) { countryRow($0) }
                                }
                            }.frame(width: 396, alignment: .leading)
                        }.scrollIndicators(.hidden).frame(width: viewport.canvasWidth)
                        if query.isEmpty {
                            VStack(spacing: 0) {
                                ForEach(groups, id: \.0) { letter, _ in
                                    Button { proxy.scrollTo(letter, anchor: .top) } label: {
                                        Text(letter).font(StudioFont.regular(12)).foregroundStyle(StudioPalette.secondary)
                                            .frame(width: 16, height: 14.5)
                                    }.buttonStyle(.plain)
                                }
                            }.frame(width: 16).padding(.trailing, 1).offset(y: -41)
                        }
                    }
                }.dashboardPosition(x: 0, y: 112, width: viewport.canvasWidth, height: geometry.size.height - 112, alignment: .topLeading)
            }
        }
        .accessibilityElement(children: .contain).accessibilityIdentifier("setupCountryPicker")
    }

    private func countryRow(_ country: String) -> some View {
        Button { choose(country) } label: {
            VStack(alignment: .leading, spacing: 0) {
                Text(country).font(StudioFont.regular(16)).foregroundStyle(.black)
                    .frame(width: 396, height: 51.5, alignment: .leading)
                Rectangle().fill(Color(hex: 0xDDDDDF)).frame(height: 0.8)
            }.frame(width: 396)
        }.buttonStyle(.plain).accessibilityIdentifier("setupCountry-\(country)")
    }
}
