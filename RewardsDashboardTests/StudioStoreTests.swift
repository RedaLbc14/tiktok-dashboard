import XCTest
@testable import RewardsDashboard

@MainActor
final class StudioStoreTests: XCTestCase {
    private func makeStores() -> (StudioStore, RewardsStore, UserDefaults) {
        let suite = "StudioStoreTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        return (StudioStore(defaults: defaults, loadSaved: false), RewardsStore(defaults: defaults, loadSaved: false), defaults)
    }

    func testCreatorProfileKeepsExactMonthlyAndClosedYearComponents() {
        let (studio, rewards, _) = makeStores()
        studio.selectProfile(.creator, rewards: rewards)
        XCTAssertEqual(rewards.referenceProfile, "creator")
        XCTAssertEqual(rewards.effectiveReferenceDate, "2026-11-02")
        XCTAssertEqual(rewards.standardTotal, 6.94)
        XCTAssertEqual(rewards.additionalTotal, 93.37)
        XCTAssertEqual(rewards.total, 100.31)
        XCTAssertEqual(rewards.visibleEntries[0].total, 58.17)
        XCTAssertEqual(rewards.visibleEntries[1].total, 42.14)
        XCTAssertEqual(rewards.chartMaximum, 66)
        XCTAssertEqual(rewards.dateRangeTitle, "1 nov. 2026 - 2 nov. 2026")
        rewards.selectedMonth = 10
        XCTAssertEqual(rewards.total, 1942.84)
        XCTAssertEqual(rewards.standardTotal, 189.73)
        XCTAssertEqual(rewards.additionalTotal, 1753.11)
        XCTAssertEqual(rewards.visibleEntries[0].total, 60.08, "The recorded October 1 tooltip is exact")
        rewards.selectedMonth = 9
        XCTAssertEqual(rewards.total, 261.77)
        XCTAssertEqual(rewards.visibleEntries[29].total, 38.12, "The recorded September 30 tooltip is exact")
        rewards.period = .year
        XCTAssertEqual(rewards.standardTotal, 209.05)
        XCTAssertEqual(rewards.additionalTotal, 1995.56)
        XCTAssertEqual(rewards.total, 2204.61)
        XCTAssertEqual(rewards.chartMaximum, 2139)
        XCTAssertEqual(rewards.dateRangeTitle, "1 janv. 2026 - 31 oct. 2026")
        XCTAssertEqual(rewards.visibleEntries[10].total, 0, "The annual reference covers completed months")
    }

    func testEmptyProfileUsesNovemberReferenceWithoutLosingOriginalPreset() {
        let (studio, rewards, _) = makeStores()
        studio.selectProfile(.empty, rewards: rewards)
        XCTAssertEqual(rewards.selectedMonth, 11)
        XCTAssertEqual(rewards.total, 0)
        XCTAssertFalse(rewards.canMoveForward)
        rewards.selectedMonth = 10
        XCTAssertTrue(rewards.canMoveForward)
        studio.selectProfile(.original, rewards: rewards)
        XCTAssertEqual(rewards.effectiveReferenceDate, "2026-10-29")
        XCTAssertEqual(rewards.selectedMonth, 3)
        XCTAssertEqual(rewards.total, 34.18)
        rewards.period = .year
        XCTAssertEqual(rewards.total, 510.83)
        XCTAssertNil(rewards.annualEndMonthOverride)
    }

    func testReapplyingSavedProfilePreservesIndependentEdits() {
        let (studio, rewards, defaults) = makeStores()
        studio.selectProfile(.creator, rewards: rewards)
        rewards.updateEntry(id: "2026-11-02", standard: 12.34, additional: 56.78)
        studio.balance = 321.09
        studio.paymentOverrides["2026-10"] = 987.65
        studio.creatorMetrics.qualifiedViews = 123456
        let restoredStudio = StudioStore(defaults: defaults)
        let restoredRewards = RewardsStore(defaults: defaults)
        restoredStudio.applyProfile(to: restoredRewards)
        XCTAssertEqual(restoredRewards.entries.first { $0.id == "2026-11-02" }?.total, 69.12)
        XCTAssertEqual(restoredStudio.balance, 321.09)
        XCTAssertEqual(restoredStudio.paymentAmount(year: 2026, month: 10, rewards: restoredRewards), 987.65)
        XCTAssertEqual(restoredStudio.creatorMetrics.qualifiedViews, 123456)
    }

    func testCurrencyFormattingAndPaymentOverrides() {
        let (studio, rewards, _) = makeStores()
        XCTAssertEqual(studio.money(34.18), "€34.18")
        studio.selectProfile(.creator, rewards: rewards)
        XCTAssertEqual(studio.currency.rawValue, "USD")
        XCTAssertEqual(studio.currency.symbol, "$")
        XCTAssertEqual(studio.money(1942.84), "$1,942.84")
        XCTAssertEqual(studio.paymentAmount(year: 2026, month: 10, rewards: rewards), 1942.84)
        studio.paymentOverrides["2026-10"] = 12.34
        XCTAssertEqual(studio.paymentAmount(year: 2026, month: 10, rewards: rewards), 12.34)
        studio.paymentOverrides.removeValue(forKey: "2026-10")
        XCTAssertEqual(studio.paymentAmount(year: 2026, month: 10, rewards: rewards), 1942.84)
    }

    func testExistingRewardExportWithoutStudioKeysStillImports() throws {
        let (_, source, _) = makeStores()
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: source.exportData()) as? [String: Any])
        for key in ["referenceDateOverride", "annualEndMonthOverride", "referenceProfile"] { object.removeValue(forKey: key) }
        let (_, destination, _) = makeStores()
        try destination.importData(JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(destination.total, 34.18)
        XCTAssertEqual(destination.referenceProfile, "original")
        XCTAssertEqual(destination.effectiveReferenceDate, "2026-10-29")
    }

    func testFirstUpgradeKeepsLegacyEditedUserDefaultsAndSelectedPeriod() throws {
        let (_, source, defaults) = makeStores()
        source.updateEntry(id: "2026-03-01", standard: 99.44, additional: 3)
        source.period = .custom
        source.customStart = "2026-03-01"
        source.customEnd = "2026-03-31"
        let expectedEntries = source.entries
        XCTAssertEqual(source.total, 132.76)
        var legacyObject = try XCTUnwrap(JSONSerialization.jsonObject(with: source.exportData()) as? [String: Any])
        for key in ["referenceProfile", "referenceDateOverride", "annualEndMonthOverride"] { legacyObject.removeValue(forKey: key) }
        let legacyData = try JSONSerialization.data(withJSONObject: legacyObject)
        defaults.set(legacyData, forKey: "RewardsDashboard.snapshot.v1")
        XCTAssertNil(defaults.data(forKey: "RewardsDashboard.studio.snapshot.v1"), "Simulate the first launch before any Studio snapshot exists")

        let upgradedRewards = RewardsStore(defaults: defaults)
        let newStudio = StudioStore(defaults: defaults)
        newStudio.applyProfile(to: upgradedRewards)
        XCTAssertEqual(upgradedRewards.entries, expectedEntries)
        XCTAssertEqual(upgradedRewards.total, 132.76)
        XCTAssertEqual(upgradedRewards.period, .custom)
        XCTAssertEqual(upgradedRewards.customStart, "2026-03-01")
        XCTAssertEqual(upgradedRewards.customEnd, "2026-03-31")
        XCTAssertEqual(upgradedRewards.referenceProfile, "original")

        let relaunchedRewards = RewardsStore(defaults: defaults)
        let relaunchedStudio = StudioStore(defaults: defaults)
        relaunchedStudio.applyProfile(to: relaunchedRewards)
        XCTAssertEqual(relaunchedRewards.entries, expectedEntries)
        XCTAssertEqual(relaunchedRewards.total, 132.76)
        XCTAssertEqual(relaunchedRewards.period, .custom)
        XCTAssertEqual(relaunchedRewards.customStart, "2026-03-01")
        XCTAssertEqual(relaunchedRewards.customEnd, "2026-03-31")
    }

    func testRecordedVideoTotalsRemainExactAndEditable() {
        let (studio, rewards, defaults) = makeStores()
        studio.selectProfile(.creator, rewards: rewards)
        XCTAssertFalse(studio.videos.isEmpty, "The bundled video catalogue must load in the app")
        guard let first = studio.videos.first else { return }
        studio.updateVideo(id: first.id, reward: 12.34)
        XCTAssertEqual(studio.videos.first?.total, 12.34)
        XCTAssertEqual(studio.videos.first?.status, "", "An edited reward must replace a recorded pending-status label")
        studio.updateVideo(id: first.id, standard: 1.23, additional: 4.56, rpm: 0.78)
        XCTAssertEqual(studio.videos.first?.total, 5.79)
        XCTAssertEqual(studio.videos.first?.rpm, 0.78)
        let restored = StudioStore(defaults: defaults)
        XCTAssertEqual(restored.videos.first?.total, 5.79)
        XCTAssertEqual(restored.videos.first?.rpm, 0.78)
    }

    func testAnnualComposerHonoursClosedMonthsAndPreservesNovember() {
        let (studio, rewards, _) = makeStores()
        studio.selectProfile(.creator, rewards: rewards)
        let november = rewards.entries.filter { $0.id.hasPrefix("2026-11-") }
        rewards.period = .year
        rewards.distribute(standard: 120, additional: 0, pattern: .even)
        XCTAssertEqual(rewards.standardTotal, 120)
        XCTAssertEqual(rewards.additionalTotal, 0)
        XCTAssertEqual(rewards.total, 120)
        XCTAssertEqual(rewards.entries.filter { $0.id.hasPrefix("2026-11-") }, november)
        rewards.period = .month
        rewards.selectedMonth = 11
        XCTAssertEqual(rewards.total, 100.31)
    }

    func testCrossProfileImportSurvivesRelaunchWithoutResettingOtherAmounts() throws {
        let (studio, destination, defaults) = makeStores()
        studio.selectProfile(.creator, rewards: destination)
        studio.balance = 123.45
        studio.scheduledPayment = 67.89
        let (sourceStudio, source, _) = makeStores()
        sourceStudio.selectProfile(.original, rewards: source)
        source.updateEntry(id: "2026-03-01", standard: 12.34, additional: 56.78)
        let importedEntries = source.entries
        let videosBeforeImport = studio.videos
        try destination.importData(source.exportData())
        studio.adoptImportedRewards(from: destination)
        XCTAssertEqual(studio.profile, .original)
        XCTAssertEqual(destination.entries, importedEntries)
        XCTAssertEqual(studio.balance, 123.45)
        XCTAssertEqual(studio.scheduledPayment, 67.89)
        XCTAssertEqual(studio.videos, videosBeforeImport)
        let restoredStudio = StudioStore(defaults: defaults)
        let restoredRewards = RewardsStore(defaults: defaults)
        restoredStudio.applyProfile(to: restoredRewards)
        XCTAssertEqual(restoredRewards.entries, importedEntries)
        XCTAssertEqual(restoredRewards.total, source.total)
        XCTAssertEqual(restoredStudio.balance, 123.45)
        XCTAssertEqual(restoredStudio.scheduledPayment, 67.89)
        XCTAssertEqual(restoredStudio.videos, videosBeforeImport)
    }

    func testAdditionalRewardFilterDistinguishesKnownAndRecordedComponents() {
        XCTAssertFalse(StudioVideo(id: "standard", title: "Standard", standard: 5, additional: 0).hasAdditionalReward)
        XCTAssertTrue(StudioVideo(id: "additional", title: "Supplémentaire", additional: 5).hasAdditionalReward)
        XCTAssertTrue(StudioVideo(id: "recorded", title: "Montant enregistré", rewardOverride: 5).hasAdditionalReward)
        let (studio, _, _) = makeStores()
        studio.videos = [StudioVideo(id: "edited", title: "À modifier", rewardOverride: 5, status: "Estimation des récompenses")]
        studio.updateVideo(id: "edited", additional: 0)
        XCTAssertNil(studio.videos[0].rewardOverride)
        XCTAssertFalse(studio.videos[0].hasAdditionalReward)
        XCTAssertEqual(studio.videos[0].status, "")
    }

    func testReusedMoneyFormatterPreservesEveryPriorDisplayString() {
        let (studio, _, _) = makeStores()
        let values: [Double] = [
            0, -0.0, 0.004, 0.005, 0.015, 0.105, 1.005, 2.675, 34.18,
            999.994, 999.995, 1_000, 1_942.84, 1_000_000_000.01,
            -0.005, -34.18, .infinity, -.infinity, .nan, .greatestFiniteMagnitude
        ]
        for currency in StudioCurrency.allCases {
            studio.currency = currency
            for value in values {
                // This is the formatter configuration used before reuse. Keep
                // it independent so rounding, grouping and invalid values are
                // compared against the previous visible behavior.
                let previous = NumberFormatter()
                previous.locale = Locale(identifier: "en_US")
                previous.numberStyle = .decimal
                previous.minimumFractionDigits = 2
                previous.maximumFractionDigits = 2
                previous.usesGroupingSeparator = true
                let decimal = previous.string(from: NSNumber(value: value.isFinite ? value : 0)) ?? "0.00"
                XCTAssertEqual(StudioStore.decimalMoney(value), decimal, "Decimal presentation for \(value)")
                XCTAssertEqual(studio.money(value), currency.symbol + decimal, "\(currency.rawValue) presentation for \(value)")
            }
        }
        studio.currency = .usd
        XCTAssertEqual(studio.money(1_942.84), "$1,942.84")
        studio.currency = .eur
        XCTAssertEqual(studio.money(34.18), "€34.18")
        XCTAssertEqual(studio.money(.nan), "€0.00")
    }
}
