import SwiftUI
import UIKit

@main
struct RewardsDashboardApp: App {
    @StateObject private var store: RewardsStore
    @StateObject private var studio: StudioStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var calendarRevision = 0
    @State private var demo: NovemberDemoSession?
    @State private var normalSessionConfigured: Bool
    private let tracksCalendar: Bool

    init() {
        let store = RewardsStore()
        let arguments = ProcessInfo.processInfo.arguments
        let studio = StudioStore()
        let captureFlags = ["-reference-reset", "-reference-month", "-reference-year", "-reference-date"]
        let tracksCalendar = !captureFlags.contains(where: arguments.contains)
        let startsInDemo = arguments.contains("-november-demo")
        self.tracksCalendar = tracksCalendar
        _store = StateObject(wrappedValue: store)
        _studio = StateObject(wrappedValue: studio)
        _demo = State(initialValue: startsInDemo ? NovemberDemoSession() : nil)
        _normalSessionConfigured = State(initialValue: !startsInDemo)
        if !startsInDemo {
            Self.configureNormalSession(store: store, studio: studio, arguments: arguments, tracksCalendar: tracksCalendar)
        }
    }

    private static func configureNormalSession(store: RewardsStore, studio: StudioStore,
                                               arguments: [String], tracksCalendar: Bool) {
        if let i = arguments.firstIndex(of: "-studio-profile"), arguments.indices.contains(i + 1), let profile = StudioProfile(rawValue: arguments[i + 1]) {
            studio.selectProfile(profile, rewards: store)
            if arguments.contains("-studio-reset") { studio.resetProfile(to: store) }
        } else if arguments.contains(where: { $0.hasPrefix("-reference-") }) {
            studio.selectProfile(.original, rewards: store)
        } else { studio.applyProfile(to: store) }
        if arguments.contains("-reference-reset") { studio.selectProfile(.original, rewards: store); studio.resetProfile(to: store) }
        if let index = arguments.firstIndex(of: "-reference-month"), arguments.indices.contains(index + 1), let month = Int(arguments[index + 1]), (1...12).contains(month) {
            store.period = .month
            store.selectedYear = 2026
            store.selectedMonth = month
        }
        if arguments.contains("-reference-year") { store.period = .year; store.selectedYear = 2026 }
        if let i = arguments.firstIndex(of: "-studio-currency"), arguments.indices.contains(i + 1), let currency = StudioCurrency(rawValue: arguments[i + 1]) { studio.currency = currency }
        if let i = arguments.firstIndex(of: "-reference-date"), arguments.indices.contains(i + 1),
           RewardsStore.date(arguments[i + 1]) != nil {
            store.referenceDateOverride = arguments[i + 1]
        }
        if tracksCalendar {
            store.useLiveCalendar(selectCurrentPeriod: true)
            studio.currentDateID = store.currentDateID
        } else if let i = arguments.firstIndex(of: "-reference-today"), arguments.indices.contains(i + 1),
                  RewardsStore.date(arguments[i + 1]) != nil {
            studio.currentDateID = arguments[i + 1]
        } else {
            studio.currentDateID = studio.profile == .original ? "2026-10-30" : "2026-11-04"
        }
        #if targetEnvironment(simulator)
        // Isolated video-comparison fixtures, never enabled in an iPhone build.
        if arguments.contains("-chart-replay-events"),
           let flag = arguments.firstIndex(of: "-chart-replay-entries"), arguments.indices.contains(flag + 1),
           let data = arguments[flag + 1].data(using: .utf8),
           let records = try? JSONDecoder().decode([RewardEntry].self, from: data),
           records.allSatisfy({ RewardsStore.date($0.id) != nil && $0.standard.isFinite && $0.additional.isFinite && $0.standard >= 0 && $0.additional >= 0 }) {
            let ids = Set(records.map(\.id))
            store.entries = store.entries.filter { !ids.contains($0.id) } + records
            // Match the recorded closed-month window independently of the
            // simulator fixture's profile. This option is absent on devices.
            if let flag = arguments.firstIndex(of: "-chart-replay-annual-end-month"),
               arguments.indices.contains(flag + 1), let month = Int(arguments[flag + 1]),
               (1...12).contains(month) { store.annualEndMonthOverride = month }

        }
        #endif
    }

    private func refreshCalendar() {
        guard tracksCalendar, demo == nil else { return }
        store.useLiveCalendar()
        studio.currentDateID = store.currentDateID
    }

    private func calendarChanged() {
        refreshCalendar()
        calendarRevision += 1
    }

    private func closeNovemberDemo() {
        if !normalSessionConfigured {
            Self.configureNormalSession(store: store, studio: studio,
                                        arguments: ProcessInfo.processInfo.arguments, tracksCalendar: tracksCalendar)
            normalSessionConfigured = true
        }
        demo = nil
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if let demo {
                    DashboardView(store: demo.rewards, studio: demo.studio, toggleNovemberDemo: closeNovemberDemo)
                } else {
                    DashboardView(store: store, studio: studio, toggleNovemberDemo: { demo = NovemberDemoSession() })
                }
            }
                .preferredColorScheme(.light)
                .statusBarHidden(false)
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in calendarChanged() }
                .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in calendarChanged() }
                .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in calendarChanged() }
                .task(id: "\(scenePhase)-\(calendarRevision)-\(demo != nil)") {
                    guard tracksCalendar, demo == nil, scenePhase == .active else { return }
                    refreshCalendar()
                    while !Task.isCancelled {
                        let delay = max(0.05, DashboardCalendar.nextMidnight().timeIntervalSinceNow + 0.05)
                        do { try await Task.sleep(for: .seconds(delay)) } catch { return }
                        refreshCalendar()
                    }
                }
        }
    }
}

@MainActor private struct NovemberDemoSession {
    let rewards = RewardsStore(novemberDemo: true)
    let studio = StudioStore(defaults: nil)

    init() {
        studio.currentDateID = rewards.currentDateID
    }
}
