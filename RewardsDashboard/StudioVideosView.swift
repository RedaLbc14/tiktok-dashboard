import SwiftUI
import UIKit
import PhotosUI
import AVFoundation
import CoreTransferable
import UniformTypeIdentifiers

extension StudioVideo {
    var hasAdditionalReward: Bool {
        additional > 0 || (rewardOverride != nil && total > 0)
    }
}

/// A publication window uses civil day IDs. UTC arithmetic keeps a 365-day
/// window inclusive across leap days and device daylight-saving changes.
struct StudioVideoDateWindow {
    let startID: String
    let endID: String

    @MainActor
    init(through endID: String, dayCount: Int = 365) {
        self.endID = endID
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        if let end = RewardsStore.date(endID),
           let first = calendar.date(byAdding: .day, value: -(max(1, dayCount) - 1), to: end) {
            startID = RewardsStore.dateID(first)
        } else {
            startID = endID
        }
    }

    func contains(_ dateID: String) -> Bool {
        dateID >= startID && dateID <= endID
    }
}

struct StudioVideosView: View {
    @Environment(\.dashboardViewport) private var viewport
    @ObservedObject var studio: StudioStore
    var close: () -> Void
    var initialVideo: StudioVideo? = nil
    var initialLoading = false
    @State private var selectedVideo: StudioVideo?
    @State private var loadingPhase = 0
    @State private var loadingTask: Task<Void, Never>?

    var body: some View {
        ZStack(alignment: .topLeading) {
            if initialLoading && loadingPhase == 0 {
                StudioLoadingScreen(time: "13:58", battery: 81)
            } else {
            StudioPage(title: "Toutes les vidéos", time: "13:58", background: StudioPalette.background, navigationHeight: 55, back: close) {
                ScrollView(.vertical) {
                    VStack(spacing: 0) {
                    StudioVideoListCard(studio: studio, allVideos: true, openAll: {}, openVideo: { selectedVideo = $0 }, loadingPhase: initialLoading ? loadingPhase : 3, paginated: initialLoading)
                        .padding(.horizontal, 12)
                        .padding(.bottom, initialLoading && loadingPhase == 1 ? 12 : 34)
                    if initialLoading && loadingPhase == 1 {
                        Text("Seules les vidéos publiées au cours des 365 derniers jours sont\naffichées.")
                            .font(StudioFont.regular(12.5)).foregroundStyle(StudioPalette.secondary)
                            .multilineTextAlignment(.center)
                            .accessibilityHidden(true)
                    }
                    }
                }.scrollIndicators(.hidden)
                    .accessibilityIdentifier("allVideosScroll")
            }
            }
            if let selectedVideo {
                StudioVideoDetailView(studio: studio, video: selectedVideo, close: { self.selectedVideo = nil })
            }
        }.onAppear {
            if let initialVideo { selectedVideo = initialVideo }
            guard initialLoading, loadingTask == nil else { return }
            loadingTask = Task { @MainActor in
                do {
                    try await StudioMotion.pause(1.35)
                    loadingPhase = 1
                    try await StudioMotion.pause(0.6)
                    loadingPhase = 2
                    try await StudioMotion.pause(0.6)
                    loadingPhase = 3
                } catch { }
            }
        }
            .onDisappear { loadingTask?.cancel() }
            .accessibilityElement(children: .contain).accessibilityIdentifier("studioVideos")
    }
}

struct StudioRecentVideosSection: View {
    @Environment(\.dashboardViewport) private var viewport
    @ObservedObject var studio: StudioStore
    var openAll: () -> Void
    var openVideo: (StudioVideo) -> Void

    var body: some View {
        StudioVideoListCard(studio: studio, allVideos: false, openAll: openAll, openVideo: openVideo)
    }
}

private enum StudioVideoSort: String, CaseIterable, Identifiable {
    case recent = "Les plus récentes"
    case rewards = "Le plus de récompenses (30 derniers jours)"
    case rpm = "RPM le plus élevé (30 derniers jours)"
    var id: String { rawValue }
}

private enum StudioVideoFilter: String, CaseIterable, Identifiable {
    case eligible = "Vidéos éligibles"
    case qualified = "Vidéos qualifiées"
    case ineligible = "Vidéos non éligibles"
    case additional = "Avec récompense supplémentaire"
    case standard = "Sans récompense supplémentaire"
    case incentive = "Incitation à l'activité"
    var id: String { rawValue }
}

private enum StudioVideoPicker: Equatable { case sort, filter, dates, information }

private struct StudioVideoListCard: View {
    @Environment(\.dashboardViewport) private var viewport
    @ObservedObject var studio: StudioStore
    var allVideos: Bool
    var openAll: () -> Void
    var openVideo: (StudioVideo) -> Void
    var loadingPhase = 3
    var paginated = false
    @State private var loadedVideoCount = 20
    @State private var paginationTask: Task<Void, Never>?
    @State private var paginationGeneration = 0
    @State private var sort: StudioVideoSort = .recent
    @State private var filter: StudioVideoFilter = .eligible
    @State private var dateRange = "Toutes les dates"
    @State private var picker: StudioVideoPicker?
    @State private var pickerProgress: CGFloat = 0
    @State private var pickerDimmer: Double = 0
    @State private var pickerTask: Task<Void, Never>?
    @State private var capturePicker = false
    @State private var firstDate = ""
    @State private var lastDate = ""
    @State private var uploadPresented = false
    @State private var uploadSelection: PhotosPickerItem?
    @State private var importMessage: String?
    @StateObject private var videoCalendar = RewardsStore(defaults: nil, loadSaved: false)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                Text(allVideos ? "Tes vidéos" : "Vidéos récentes").font(StudioFont.bold(16))
                Button { showPicker(.information) } label: { InformationIcon() }
                    .accessibilityLabel("À propos des vidéos")
                Spacer(minLength: 0)
                if !allVideos {
                    Button(action: openAll) {
                        HStack(spacing: 5) {
                            Text("Voir toutes les vidéos").font(StudioFont.regular(14))
                            DashboardChevron(right: true).stroke(StudioPalette.secondary, lineWidth: 1.3).frame(width: 4, height: 8)
                        }.foregroundStyle(StudioPalette.secondary)
                    }.accessibilityIdentifier("seeAllVideos")
                }
            }.frame(height: 22).padding(.horizontal, 16).offset(y: -0.333333)
            if !allVideos && studio.videos.isEmpty {
                emptyRecentVideos
            } else {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(descriptionLines, id: \.self) { line in
                    Text(line).font(.custom("TikTokSans12pt-Regular", fixedSize: 12.84))
                        .lineLimit(1).fixedSize(horizontal: false, vertical: true)
                        .frame(height: 17, alignment: .leading)
                }
            }
                .foregroundStyle(Color(hex: 0x858585))
                .frame(height: allVideos ? 68 : 51, alignment: .topLeading)
                .padding(.top, 4)
                .padding(.horizontal, 16)
                .offset(y: -2.666667)
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    videoPill(sort == .recent ? sort.rawValue : (sort == .rewards ? "Le plus de récompenses" : "RPM le plus élevé"), identifier: "videoSort") { showPicker(.sort) }
                    videoPill(filter.rawValue, identifier: "videoFilter") { showPicker(.filter) }
                    if allVideos {
                        videoPill(dateRange, identifier: "videoDates") { openDatePicker() }
                    }
                }.padding(.horizontal, 16)
                    .offset(x: allVideos ? 5.666667 : 0, y: allVideos ? 1 : 0)
            }.scrollIndicators(.hidden)
                .scrollClipDisabled()
                .frame(height: 32)
                .padding(.top, 12)
            if loadingPhase == 1 {
                VStack(spacing: 20) {
                    StudioVideoSkeletonRow()
                    StudioVideoSkeletonRow()
                }.padding(.horizontal, 16).padding(.top, 18.333)
                    .accessibilityIdentifier("videosLoadingSkeleton")
            } else if filteredVideos.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "play.rectangle").font(.system(size: 32)).foregroundStyle(Color(hex: 0xC9C9C9))
                    Text("Aucune vidéo").font(StudioFont.semibold(16))
                    Text("Les vidéos correspondant à ces critères apparaîtront ici.")
                        .font(StudioFont.regular(13)).foregroundStyle(StudioPalette.secondary)
                        .multilineTextAlignment(.center)
                }.frame(maxWidth: .infinity).frame(height: 190).padding(.horizontal, 16)
            } else {
                LazyVStack(spacing: 20.667) {
                    ForEach(displayedVideos) { video in
                        StudioVideoRow(studio: studio, video: video) { openVideo(video) }
                            .onAppear { requestNextPage(after: video.id) }
                    }
                    if displayedVideos.count < filteredVideos.count {
                        StudioVideoSkeletonRow()
                        StudioVideoSkeletonRow()
                    }
                }.padding(.horizontal, 16).padding(.top, 19.333)
            }
            }
        }
        .padding(.top, 16)
        .padding(.bottom, loadingPhase == 1 ? 19 : 16)
        .frame(width: viewport.cardWidth, alignment: .topLeading)
        .background(.white, in: RoundedRectangle(cornerRadius: 8))
        .photosPicker(isPresented: $uploadPresented, selection: $uploadSelection, matching: .videos, preferredItemEncoding: .current)
        .task(id: uploadSelection) {
            if let uploadSelection { await importVideo(uploadSelection) }
        }
        .alert("Vidéo", isPresented: Binding(get: { importMessage != nil }, set: { if !$0 { importMessage = nil } })) {
            Button("OK", role: .cancel) { importMessage = nil }
        } message: { Text(importMessage ?? "") }
        .fullScreenCover(isPresented: Binding(get: { picker != nil }, set: { if !$0 { dismissPicker() } })) {
            GeometryReader { geometry in
                let scale = viewport.scale
                let logicalHeight = geometry.size.height / scale
                pickerCanvas(height: logicalHeight)
                    .frame(width: viewport.canvasWidth, height: logicalHeight)
                    .scaleEffect(scale, anchor: .topLeading)
                    .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
            }.ignoresSafeArea().presentationBackground(.clear)
                .transaction { $0.disablesAnimations = false }
                .onAppear(perform: animatePickerIn)
                .onDisappear { pickerTask?.cancel() }
        }
        .onDisappear { pickerTask?.cancel(); cancelPagination() }
        .onChange(of: sort) { _, _ in resetPagination() }
        .onChange(of: filter) { _, _ in resetPagination() }
        .onChange(of: dateRange) { _, _ in resetPagination() }
        .onChange(of: studio.currentDateID) { _, _ in
            synchronizeVideoDateBounds()
            resetPagination()
        }
        .onAppear {
            synchronizeVideoDateBounds()
            let args = ProcessInfo.processInfo.arguments
            guard allVideos, let index = args.firstIndex(of: "-studio-video-picker"), args.indices.contains(index + 1) else { return }
            switch args[index + 1] {
            case "sort": showPicker(.sort, captured: true)
            case "filter": showPicker(.filter, captured: true)
            case "dates": openDatePicker(captured: true)
            default: break
            }
        }
    }

    private var descriptionLines: [String] {
        allVideos
        ? ["Les vidéos publiées au cours des 365 derniers jours et",
           "éligibles aux récompenses pour les créateurs sont affichées",
           "ici. Les récompenses indiquées peuvent changer après",
           "examen de la plateforme."]
        : ["Seules les vidéos éligibles publiées au cours de l'année",
           "écoulée sont répertoriées. Les récompenses indiquées",
           "peuvent changer après examen par la plateforme."]
    }

    private var emptyRecentVideos: some View {
        VStack(spacing: 0) {
            Image("Studio-EmptyVideos").resizable().frame(width: 128, height: 101)
                .padding(.top, 26)
            Text("Aucune vidéo au cours des 30 derniers jours")
                .font(StudioFont.semibold(16)).lineLimit(1).minimumScaleFactor(0.9)
                .frame(width: viewport.chartWidth, height: 24).padding(.top, 14.333)
            Text("Publie une nouvelle vidéo ou appuie sur « Voir\ntoutes les vidéos » pour consulter ton historique\nde vidéos.")
                .font(StudioFont.regular(15)).lineSpacing(2).foregroundStyle(Color(hex: 0x717171))
                .multilineTextAlignment(.center).frame(width: viewport.chartWidth, height: 58).padding(.top, 7)
            Button { uploadPresented = true } label: {
                Text("Téléverser maintenant").font(StudioFont.semibold(16)).foregroundStyle(.white)
                    .frame(width: 200.667, height: 40)
                    .background(StudioPalette.pink, in: RoundedRectangle(cornerRadius: 10))
            }.buttonStyle(.plain).padding(.top, 14.333).accessibilityIdentifier("importLocalVideo")
        }.frame(width: viewport.cardWidth)
    }

    @MainActor private func importVideo(_ selection: PhotosPickerItem) async {
        do {
            guard let movie = try await selection.loadTransferable(type: StudioImportedMovie.self) else {
                importMessage = "Cette vidéo n'a pas pu être ouverte."
                return
            }
            let asset = AVURLAsset(url: movie.url)
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 432, height: 572)
            let result = try await generator.image(at: .zero)
            let imageURL = movie.url.deletingPathExtension().appendingPathExtension("png")
            guard let bytes = UIImage(cgImage: result.image).pngData() else { throw CocoaError(.fileWriteUnknown) }
            try bytes.write(to: imageURL, options: .atomic)
            let duration = try await asset.load(.duration)
            let rawSeconds = CMTimeGetSeconds(duration)
            let seconds = rawSeconds.isFinite ? max(0, Int(rawSeconds.rounded())) : 0
            let importedDateID = studio.currentDateID
            let video = StudioVideo(id: "imported-" + movie.url.deletingPathExtension().lastPathComponent,
                                    title: "Nouvelle vidéo", publishedAt: RewardsStore.displayDate(importedDateID),
                                    dateID: importedDateID, duration: String(format: "%02d:%02d", seconds / 60, seconds % 60),
                                    thumbnailName: "local:" + imageURL.lastPathComponent,
                                    status: "Estimation des récompenses")
            studio.videos.insert(video, at: 0)
            importMessage = "La vidéo a été ajoutée à ton dashboard sur cet appareil. Elle n'a pas été publiée sur TikTok."
        } catch {
            importMessage = "Impossible d'ajouter cette vidéo. Choisis une autre vidéo et réessaie."
        }
        uploadSelection = nil
    }

    private var filteredVideos: [StudioVideo] {
        let window = publicationWindow
        let recentSortWindow = !allVideos && sort != .recent
            ? StudioVideoDateWindow(through: studio.currentDateID, dayCount: 30) : nil
        let videos = studio.videos.filter { video in
            let matchesFilter: Bool
            switch filter {
            case .eligible: matchesFilter = true
            case .qualified: matchesFilter = video.status.isEmpty && (video.total > 0 || video.qualifiedViews > 0)
            case .ineligible: matchesFilter = video.status == "Vidéo non éligible"
            case .additional: matchesFilter = video.hasAdditionalReward
            case .standard: matchesFilter = !video.hasAdditionalReward
            case .incentive: matchesFilter = video.status == "Incitation à l'activité"
            }
            guard matchesFilter else { return false }
            // Keep undated legacy/imported records available in the default
            // list; an explicit date selection cannot match an unknown date.
            guard !video.dateID.isEmpty else { return dateRange == "Toutes les dates" }
            guard window.contains(video.dateID) else { return false }
            if dateRange != "Toutes les dates" {
                return video.dateID >= firstDate && video.dateID <= lastDate
            }
            if let recentSortWindow { return recentSortWindow.contains(video.dateID) }
            return true
        }
        switch sort {
        case .recent: return videos.sorted { $0.dateID == $1.dateID ? $0.id < $1.id : $0.dateID > $1.dateID }
        case .rewards: return videos.sorted { $0.total == $1.total ? $0.id < $1.id : $0.total > $1.total }
        case .rpm: return videos.sorted { $0.rpm == $1.rpm ? $0.id < $1.id : $0.rpm > $1.rpm }
        }
    }

    private var displayedVideos: [StudioVideo] {
        if loadingPhase == 2 { return Array(filteredVideos.prefix(5)) }
        return paginated ? Array(filteredVideos.prefix(loadedVideoCount)) : filteredVideos
    }

    private func requestNextPage(after id: String) {
        guard paginated, loadingPhase >= 3, paginationTask == nil,
              loadedVideoCount < filteredVideos.count,
              let index = filteredVideos.firstIndex(where: { $0.id == id }), index >= loadedVideoCount - 4 else { return }
        let generation = paginationGeneration
        paginationTask = Task { @MainActor in
            do {
                try await StudioMotion.pause(0.6)
                guard generation == paginationGeneration else { return }
                loadedVideoCount = min(filteredVideos.count, loadedVideoCount + 5)
                paginationTask = nil
            } catch { }
        }
    }

    private func cancelPagination() {
        paginationTask?.cancel()
        paginationTask = nil
        paginationGeneration += 1
    }

    private func resetPagination() {
        cancelPagination()
        loadedVideoCount = 20
    }

    private func videoPill(_ title: String, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Text(title).font(.custom("TikTokSans12pt-SemiBold", fixedSize: 13.75)).lineLimit(1)
                    .offset(y: allVideos ? 0.333333 : 0)
                DashboardChevron(right: true).stroke(Color(hex: 0x545454), lineWidth: 1.333333)
                    .frame(width: 4, height: 7).rotationEffect(.degrees(90)).frame(width: 10)
            }.foregroundStyle(Color(hex: 0x545454)).padding(.horizontal, 12)
                .frame(height: 32).background(Color(hex: 0xF2F2F2), in: Capsule())
        }.buttonStyle(.plain).accessibilityIdentifier(identifier)
    }

    private func pickerCanvas(height: CGFloat) -> some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(0.5 * pickerDimmer).onTapGesture { dismissPicker() }
            Group {
            if picker == .dates {
                DateRangeSheet(store: videoCalendar, close: finishDatePicker, allStartDate: publicationWindow.startID)
                    .frame(width: viewport.canvasWidth, height: min(viewport.calendarSheetHeight, height - 100))
            } else {
            VStack(spacing: 0) {
                ZStack {
                    Text(pickerTitle).font(StudioFont.bold(17))
                    Button { dismissPicker() } label: {
                        Image(systemName: "xmark").font(.system(size: 22, weight: .medium)).foregroundStyle(.black)
                            .frame(width: 44, height: 44)
                    }.position(x: viewport.trailing(400), y: 27)
                }.frame(height: 64)
                if picker == .sort {
                    ForEach(StudioVideoSort.allCases) { option in
                        optionRow(allVideos ? option.rawValue.replacingOccurrences(of: " (30 derniers jours)", with: "") : option.rawValue, selected: sort == option) { sort = option; dismissPicker() }
                    }
                } else if picker == .filter {
                    ForEach(StudioVideoFilter.allCases) { option in
                        optionRow(option.rawValue, selected: filter == option) { filter = option; dismissPicker() }
                    }
                } else {
                    Text("Les vidéos publiées au cours des 365 derniers jours et éligibles aux récompenses pour les créateurs sont affichées ici. Les récompenses indiquées peuvent changer après examen de la plateforme.")
                        .font(StudioFont.regular(14)).lineSpacing(3).padding(.horizontal, 20).padding(.bottom, 24)
                }
                Color.white.frame(height: viewport.canvasWidth >= 440 && (picker == .sort || picker == .filter) ? 58 : 57)
            }.frame(width: viewport.canvasWidth).background(.white)
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: 16, topTrailingRadius: 16))
            }
            }.offset(y: pickerHeight(in: height) * (1 - pickerProgress))
        }.frame(width: viewport.canvasWidth, height: height)
            .accessibilityElement(children: .contain).accessibilityIdentifier("studioVideoPicker")
    }

    private var pickerTitle: String {
        switch picker {
        case .sort: return "Trier par"
        case .filter: return "Filtrer par"
        case .dates: return "Sélectionne une plage de dates"
        case .information, .none: return "Tes vidéos"
        }
    }

    private func optionRow(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title).font(StudioFont.semibold(16)).foregroundStyle(.black)
                Spacer(minLength: 10)
                Circle().stroke(selected ? StudioPalette.pink : Color(hex: 0xD4D4D4), lineWidth: selected ? 6.5 : 1.7)
                    .frame(width: 20, height: 20)
            }.padding(.horizontal, 16).frame(height: 55)
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var publicationWindow: StudioVideoDateWindow {
        StudioVideoDateWindow(through: studio.currentDateID)
    }

    private func synchronizeVideoDateBounds() {
        // Revenue ends yesterday; publications can include today's videos.
        videoCalendar.referenceDateOverride = studio.currentDateID
        if dateRange == "Toutes les dates" {
            firstDate = publicationWindow.startID
            lastDate = publicationWindow.endID
        }
    }

    private func openDatePicker(captured: Bool = false) {
        synchronizeVideoDateBounds()
        videoCalendar.customStart = firstDate
        videoCalendar.customEnd = lastDate
        // The sheet commits .custom only on confirmation; closing it must
        // leave the previously applied absolute range untouched.
        videoCalendar.period = .month
        showPicker(.dates, captured: captured)
    }

    private func finishDatePicker() {
        if videoCalendar.period == .custom {
            firstDate = videoCalendar.customStart
            lastDate = videoCalendar.customEnd
            dateRange = firstDate == publicationWindow.startID && lastDate == publicationWindow.endID
                ? "Toutes les dates" : "Dates personnalisées"
        }
        dismissPicker()
    }

    private func pickerHeight(in height: CGFloat) -> CGFloat {
        switch picker {
        case .dates: return min(viewport.calendarSheetHeight, height - 100)
        case .sort: return viewport.canvasWidth >= 440 ? 287 : 286
        case .filter: return viewport.canvasWidth >= 440 ? 452 : 451
        case .information, .none: return 290
        }
    }

    private func showPicker(_ value: StudioVideoPicker, captured: Bool = false) {
        pickerTask?.cancel()
        capturePicker = captured
        pickerProgress = captured ? 1 : 0
        pickerDimmer = captured ? 1 : 0
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) { picker = value }
    }

    private func animatePickerIn() {
        guard !capturePicker else { return }
        pickerTask?.cancel()
        pickerTask = Task { @MainActor in
            await Task.yield()
            guard !Task.isCancelled else { return }
            withAnimation(StudioMotion.animation("video-sheet-open")) { pickerProgress = 1 }
            withAnimation(.linear(duration: 0.2)) { pickerDimmer = 1 }
        }
    }

    private func dismissPicker() {
        pickerTask?.cancel()
        withAnimation(StudioMotion.animation("video-sheet-close")) { pickerProgress = 0 }
        withAnimation(.linear(duration: 0.2)) { pickerDimmer = 0 }
        pickerTask = Task { @MainActor in
            do {
                try await StudioMotion.pause(max(0.2, StudioMotion.curve("video-sheet-close").duration))
                var transaction = Transaction(animation: nil)
                transaction.disablesAnimations = true
                withTransaction(transaction) { picker = nil }
                capturePicker = false
            } catch { }
        }
    }
}

private struct StudioVideoSkeletonRow: View {
    @Environment(\.dashboardViewport) private var viewport
    @State private var pulse: Double = 0

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 10.5).fill(shade)
                .dashboardPosition(x: 0, y: 0, width: 72, height: 96)
            Rectangle().fill(shade).dashboardPosition(x: 84, y: 0, width: 200, height: 20)
            Rectangle().fill(shade).dashboardPosition(x: 84, y: 22, width: 100, height: 20)
            Rectangle().fill(shade).dashboardPosition(x: 84, y: 76, width: 80, height: 20)
        }.frame(width: viewport.chartWidth, height: 96)
            .accessibilityHidden(true)
            .onAppear {
                withAnimation(.linear(duration: 0.75).repeatForever(autoreverses: true)) { pulse = 1 }
            }
    }

    private var shade: Color { Color(white: (249 - 7 * pulse) / 255) }
}

struct StudioVideoRow: View {
    @Environment(\.dashboardViewport) private var viewport
    @ObservedObject var studio: StudioStore
    let video: StudioVideo
    var open: () -> Void

    var body: some View {
        Button(action: open) {
            ZStack(alignment: .topLeading) {
                Group {
                    if let localThumbnail {
                        Image(uiImage: localThumbnail).resizable().aspectRatio(contentMode: .fill)
                            .overlay(alignment: .bottom) {
                                Text(video.duration).font(StudioFont.semibold(13)).foregroundStyle(.white)
                                    .shadow(color: .black.opacity(0.45), radius: 2).padding(.bottom, 6)
                            }
                    } else if !video.thumbnailName.isEmpty {
                        Image(video.thumbnailName).resizable().aspectRatio(contentMode: .fill)
                    } else {
                        ZStack {
                            Color(hex: 0xF1F1F1)
                            Image(systemName: "play.fill").font(.system(size: 22)).foregroundStyle(Color(hex: 0xC1C1C1))
                        }
                    }
                }.frame(width: 72, height: 95.333)
                    .clipShape(RoundedRectangle(cornerRadius: 10.5))
                    .accessibilityHidden(true)
                Text(video.title).font(StudioFont.semibold(15.15)).foregroundStyle(.black)
                    .lineLimit(1).truncationMode(.tail)
                    .dashboardPosition(x: 84, y: -2.333333, width: 288, height: 24)
                HStack(spacing: 6.666667) {
                    Text(video.publishedAt).font(StudioFont.regular(12.333333)).foregroundStyle(Color(hex: 0x858585))
                    if video.hasAdditionalReward {
                        Text("Récompense supplémentaire").font(.custom("TikTokSans12pt-SemiBold", fixedSize: 12))
                            .foregroundStyle(Color(hex: 0x017F92)).padding(.horizontal, 5).padding(.vertical, 0.5)
                            .background(Color(hex: 0xE1F3FA), in: RoundedRectangle(cornerRadius: 4))
                    }
                }.lineLimit(1).dashboardPosition(x: 84, y: 23.666667, width: 288, height: 18)
                if !video.status.isEmpty {
                    Text(video.status).font(StudioFont.semibold(13.333333)).foregroundStyle(Color(hex: 0x858585))
                        .dashboardPosition(x: 84, y: 78.666667, width: 288, height: 18)
                } else {
                    rewardMetric(studio.money(video.total), label: "Total des récompenses")
                        .dashboardPosition(x: 84, y: 60, width: 148, height: 38)
                    rewardMetric(studio.money(video.rpm), label: "RPM")
                        .dashboardPosition(x: 232, y: 60, width: 130, height: 38)
                }
            }.frame(width: viewport.chartWidth, height: 95.333)
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(video.title), \(video.publishedAt), \(video.status.isEmpty ? studio.money(video.total) : video.status)")
            .accessibilityIdentifier("studioVideo-\(video.id)")
    }

    private func rewardMetric(_ value: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value).font(StudioFont.semibold(15)).foregroundStyle(.black)
            Text(label).font(StudioFont.regular(12.5)).foregroundStyle(Color(hex: 0x858585)).lineLimit(1)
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

struct StudioVideoDetailView: View {
    @Environment(\.dashboardViewport) private var viewport
    @ObservedObject var studio: StudioStore
    let video: StudioVideo
    var close: () -> Void

    var body: some View {
        StudioPage(title: "Détails de la vidéo", time: "13:58", background: StudioPalette.background, navigationHeight: 55, back: close) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    StudioVideoRow(studio: studio, video: currentVideo, open: {}).padding(16)
                        .background(.white, in: RoundedRectangle(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Total des récompenses").font(StudioFont.bold(17))
                        Text(studio.money(currentVideo.total)).font(.custom("TikTokSans36pt-Bold", fixedSize: 32))
                        HStack {
                            metric("Vues admissibles", value: currentVideo.qualifiedViews.formatted())
                            Spacer()
                            metric("RPM", value: studio.money(currentVideo.rpm))
                        }
                    }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
                        .background(.white, in: RoundedRectangle(cornerRadius: 8))
                }.padding(12)
            }.scrollIndicators(.hidden)
        }.accessibilityElement(children: .contain).accessibilityIdentifier("studioVideoDetail")
    }

    private var currentVideo: StudioVideo { studio.videos.first(where: { $0.id == video.id }) ?? video }
    private func metric(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(StudioFont.regular(13)).foregroundStyle(StudioPalette.secondary)
            Text(value).font(StudioFont.semibold(20))
        }
    }
}

private struct StudioImportedMovie: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("StudioImports", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let destination = folder.appendingPathComponent(UUID().uuidString).appendingPathExtension("mov")
            try FileManager.default.copyItem(at: received.file, to: destination)
            return StudioImportedMovie(url: destination)
        }
    }
}

