import Foundation
import Combine
import UIKit

enum StudioProfile: String, Codable, CaseIterable, Identifiable {
    case original, empty, creator
    var id: String { rawValue }
    var title: String {
        switch self {
        case .original: "Captures initiales"
        case .empty: "Compte à zéro"
        case .creator: "Compte créateur"
        }
    }
}

enum StudioCurrency: String, Codable, CaseIterable, Identifiable {
    case usd = "USD", eur = "EUR"
    var id: String { rawValue }
    var symbol: String { self == .usd ? "$" : "€" }
}

struct StudioVideo: Identifiable, Codable, Equatable {
    var id: String
    var title: String
    var publishedAt: String
    var dateID: String
    var duration: String
    var views: Int
    var qualifiedViews: Int
    var standard: Double
    var additional: Double
    var rpm: Double
    var thumbnailName: String
    var rewardOverride: Double?
    var status: String

    var total: Double { RewardEntry.money(rewardOverride ?? (standard + additional)) }

    init(id: String, title: String, publishedAt: String = "", dateID: String = "", duration: String = "",
         views: Int = 0, qualifiedViews: Int = 0, standard: Double = 0, additional: Double = 0,
         rpm: Double = 0, thumbnailName: String = "", rewardOverride: Double? = nil, status: String = "") {
        self.id = id; self.title = title; self.publishedAt = publishedAt; self.dateID = dateID
        self.duration = duration; self.views = views; self.qualifiedViews = qualifiedViews
        self.standard = standard; self.additional = additional; self.rpm = rpm
        self.thumbnailName = thumbnailName; self.rewardOverride = rewardOverride; self.status = status
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, publishedAt, dateID, duration, views, qualifiedViews, standard, additional, rpm, thumbnailName, rewardOverride, status
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try values.decode(String.self, forKey: .id), title: try values.decode(String.self, forKey: .title),
                  publishedAt: try values.decodeIfPresent(String.self, forKey: .publishedAt) ?? "",
                  dateID: try values.decodeIfPresent(String.self, forKey: .dateID) ?? "",
                  duration: try values.decodeIfPresent(String.self, forKey: .duration) ?? "",
                  views: try values.decodeIfPresent(Int.self, forKey: .views) ?? 0,
                  qualifiedViews: try values.decodeIfPresent(Int.self, forKey: .qualifiedViews) ?? 0,
                  standard: try values.decodeIfPresent(Double.self, forKey: .standard) ?? 0,
                  additional: try values.decodeIfPresent(Double.self, forKey: .additional) ?? 0,
                  rpm: try values.decodeIfPresent(Double.self, forKey: .rpm) ?? 0,
                  thumbnailName: try values.decodeIfPresent(String.self, forKey: .thumbnailName) ?? "",
                  rewardOverride: try values.decodeIfPresent(Double.self, forKey: .rewardOverride),
                  status: try values.decodeIfPresent(String.self, forKey: .status) ?? "")
    }
}

struct StudioMetrics: Codable, Equatable {
    var views = 0
    var qualifiedViews = 0
    var rpm = 0.0
    var videoCount = 0
    var followers = 0
    var likes = 0
    var qualityScore = 0.0
}

/// Supplementary Studio values use their own snapshot. Existing reward imports
/// and edited daily records remain the source of truth for the main graph.
@MainActor
final class StudioStore: ObservableObject {
    @Published var currentDateID = DashboardCalendar.dayID()
    @Published var profile: StudioProfile = .original { didSet { persist() } }
    @Published var currency: StudioCurrency = .eur { didSet { persist() } }
    @Published var videos: [StudioVideo] = [] { didSet { persist() } }
    @Published var balance = 0.0 { didSet { persist() } }
    @Published var scheduledPayment = 0.0 { didSet { persist() } }
    @Published var minimumWithdrawal = 10.0 { didSet { persist() } }
    @Published var liveRewards = 0.0 { didSet { persist() } }
    @Published var creatorScheduledPayment = 0.0 { didSet { persist() } }
    @Published var artistRewards = 0.0 { didSet { persist() } }
    @Published var creatorMetrics = StudioMetrics() { didSet { persist() } }
    @Published var onboardingCompleted = true { didSet { persist() } }
    @Published var tutorialSeen = false { didSet { persist() } }
    @Published var showTutorial = false { didSet { persist() } }
    @Published var welcomeDismissed = false { didSet { persist() } }
    @Published var paymentOverrides: [String: Double] = [:] { didSet { persist() } }

    private static let storageKey = "RewardsDashboard.studio.snapshot.v1"
    private let defaults: UserDefaults?
    private var restoring = false
    private var seededProfile: StudioProfile = .original

    init(defaults: UserDefaults? = .standard, loadSaved: Bool = true) {
        self.defaults = defaults
        if loadSaved, let data = defaults?.data(forKey: Self.storageKey),
           let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data) {
            restoring = true
            profile = snapshot.profile; currency = snapshot.currency; videos = snapshot.videos
            balance = snapshot.balance; scheduledPayment = snapshot.scheduledPayment
            minimumWithdrawal = snapshot.minimumWithdrawal ?? 10
            liveRewards = snapshot.liveRewards ?? 0
            creatorScheduledPayment = snapshot.creatorScheduledPayment ?? 0
            artistRewards = snapshot.artistRewards ?? 0
            creatorMetrics = snapshot.creatorMetrics; onboardingCompleted = snapshot.onboardingCompleted
            tutorialSeen = snapshot.tutorialSeen; showTutorial = snapshot.showTutorial
            welcomeDismissed = snapshot.welcomeDismissed; paymentOverrides = snapshot.paymentOverrides
            seededProfile = snapshot.seededProfile
            restoring = false
        }
    }

    private static let moneyFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        formatter.usesGroupingSeparator = true
        return formatter
    }()

    static func decimalMoney(_ value: Double) -> String {
        moneyFormatter.string(from: NSNumber(value: value.isFinite ? value : 0)) ?? "0.00"
    }

    func money(_ value: Double) -> String {
        currency.symbol + Self.decimalMoney(value)
    }

    func paymentAmount(year: Int, month: Int, rewards: RewardsStore) -> Double {
        let key = String(format: "%04d-%02d", year, month)
        if let override = paymentOverrides[key] { return RewardEntry.money(override) }
        return RewardEntry.money(rewards.entries.filter { $0.id.hasPrefix(key + "-") }.reduce(0) { $0 + $1.total })
    }

    func applyProfile(to rewards: RewardsStore) {
        if seededProfile != profile { seedSupplementaryValues() }
        // Snapshots written before Studio profiles existed belong to the
        // original dashboard. Opening an upgraded app must preserve their edits.
        guard rewards.referenceProfile != profile.rawValue else { return }
        switch profile {
        case .original:
            rewards.resetReferenceData()
        case .empty:
            rewards.installReferenceProfile(id: profile.rawValue, date: "2026-11-02", annualEndMonth: 10,
                                            entries: [], year: 2026, month: 11)
        case .creator:
            rewards.installReferenceProfile(id: profile.rawValue, date: "2026-11-02", annualEndMonth: 10,
                                            entries: Self.creatorEntries(), year: 2026, month: 11)
        }
    }

    func selectProfile(_ value: StudioProfile, rewards: RewardsStore) {
        profile = value
        applyProfile(to: rewards)
    }

    /// A reward import owns its daily data and reference profile. Adopt that
    /// profile without reseeding either the imported rewards or Studio values
    /// that are outside the reward JSON (balance, videos and other amounts).
    func adoptImportedRewards(from rewards: RewardsStore) {
        let importedProfile = StudioProfile(rawValue: rewards.referenceProfile) ?? .original
        restoring = true
        profile = importedProfile
        seededProfile = importedProfile
        restoring = false
        persist()
    }

    func resetProfile(to rewards: RewardsStore) {
        seedSupplementaryValues()
        if profile == .original { rewards.resetReferenceData() }
        else {
            rewards.installReferenceProfile(id: profile.rawValue, date: "2026-11-02", annualEndMonth: 10,
                                            entries: profile == .creator ? Self.creatorEntries() : [], year: 2026, month: 11)
        }
    }

    func updateVideo(id: String, standard: Double? = nil, additional: Double? = nil,
                     rpm: Double? = nil, reward: Double? = nil) {
        guard let index = videos.firstIndex(where: { $0.id == id }),
              [standard, additional, rpm, reward].compactMap({ $0 }).allSatisfy({ $0.isFinite && $0 >= 0 && $0 <= 1_000_000_000 }) else { return }
        var video = videos[index]
        if let standard { video.standard = RewardEntry.money(standard); video.rewardOverride = nil }
        if let additional { video.additional = RewardEntry.money(additional); video.rewardOverride = nil }
        if let rpm { video.rpm = rpm }
        if let reward { video.rewardOverride = RewardEntry.money(reward) }
        if standard != nil || additional != nil || rpm != nil || reward != nil { video.status = "" }
        videos[index] = video
    }

    private func seedSupplementaryValues() {
        restoring = true
        currency = profile == .creator ? .usd : .eur
        videos = profile == .creator ? Self.creatorVideoDefaults() : []
        balance = 0; scheduledPayment = 0
        minimumWithdrawal = 10; liveRewards = 0; creatorScheduledPayment = 0; artistRewards = 0
        creatorMetrics = StudioMetrics()
        onboardingCompleted = profile != .empty; tutorialSeen = false; showTutorial = false
        welcomeDismissed = false; paymentOverrides = [:]
        seededProfile = profile
        restoring = false
        persist()
    }

    private static func creatorVideoDefaults() -> [StudioVideo] {
        guard let data = NSDataAsset(name: "Studio-CreatorVideos")?.data,
              let videos = try? JSONDecoder().decode([StudioVideo].self, from: data) else { return [] }
        return videos
    }

    private static func creatorEntries() -> [RewardEntry] {
        let november = [RewardEntry(id: "2026-11-01", standard: 4.03, additional: 54.14),
                        RewardEntry(id: "2026-11-02", standard: 2.91, additional: 39.23)]
        // October contains 26 exact tooltip breakdowns and five constrained
        // reconstructions. September uses measured heights, with the exact
        // September 30 breakdown. Analysis records their provenance separately.
        guard let data = NSDataAsset(name: "Studio-CreatorRewards")?.data,
              let completedMonths = try? JSONDecoder().decode([RewardEntry].self, from: data) else { return november }
        return (completedMonths + november).sorted { $0.id < $1.id }
    }

    private func persist() {
        guard !restoring, let defaults else { return }
        let snapshot = Snapshot(profile: profile, currency: currency, videos: videos, balance: balance,
                                scheduledPayment: scheduledPayment, creatorMetrics: creatorMetrics,
                                onboardingCompleted: onboardingCompleted, tutorialSeen: tutorialSeen,
                                showTutorial: showTutorial, welcomeDismissed: welcomeDismissed,
                                paymentOverrides: paymentOverrides, seededProfile: seededProfile,
                                minimumWithdrawal: minimumWithdrawal, liveRewards: liveRewards,
                                creatorScheduledPayment: creatorScheduledPayment, artistRewards: artistRewards)
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        defaults.set(data, forKey: Self.storageKey)
    }

    private struct Snapshot: Codable {
        var profile: StudioProfile
        var currency: StudioCurrency
        var videos: [StudioVideo]
        var balance: Double
        var scheduledPayment: Double
        var creatorMetrics: StudioMetrics
        var onboardingCompleted: Bool
        var tutorialSeen: Bool
        var showTutorial: Bool
        var welcomeDismissed: Bool
        var paymentOverrides: [String: Double]
        var seededProfile: StudioProfile
        var minimumWithdrawal: Double?
        var liveRewards: Double?
        var creatorScheduledPayment: Double?
        var artistRewards: Double?
    }
}
