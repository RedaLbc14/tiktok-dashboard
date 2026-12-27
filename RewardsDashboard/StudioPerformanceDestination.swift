import SwiftUI
import Combine

/// A presentation model may use RewardsStore's calculations, but must never
/// persist a Performance period over the dashboard's saved selection or money.
@MainActor final class StudioPerformanceSession: ObservableObject {
    let store: RewardsStore
    let motion = StudioPeriodMotion()
    private var entriesObservation: AnyCancellable?
    private var selectionObservation: AnyCancellable?
    private var selectionSyncTask: Task<Void, Never>?

    init(source: RewardsStore) {
        store = RewardsStore(defaults: nil, loadSaved: false, novemberDemo: source.isNovemberDemo)
        // Restore the clock first: enabling it after importing a historical
        // selection would mistake October for a month that follows today.
        followCalendar(from: source)
        do { try store.importData(source.exportData()) }
        catch { preconditionFailure("The active dashboard snapshot must be valid: \(error)") }
        motion.remember(store)
        // @Published sends the new array before the source property is set.
        // Consume that array directly instead of rereading the previous value.
        entriesObservation = source.$entries.sink { [weak self] entries in
            self?.refreshEntries(entries)
        }
        selectionObservation = store.objectWillChange.sink { [weak self] _ in
            self?.scheduleSelectionSync()
        }
    }

    func refreshEntries(_ entries: [RewardEntry]) {
        guard store.entries != entries else { return }
        store.entries = entries
    }

    func followCalendar(from source: RewardsStore) {
        guard source.isLiveCalendar,
              let day = RewardsStore.date(source.currentDateID) else { return }
        store.useLiveCalendar(now: day.addingTimeInterval(12 * 60 * 60),
                              timeZone: TimeZone(secondsFromGMT: 0)!)
    }

    /// Date sheets update several properties synchronously. Observe their final
    /// selection once, while direct period buttons retain motion.select timing.
    private func scheduleSelectionSync() {
        selectionSyncTask?.cancel()
        selectionSyncTask = Task { @MainActor [weak self] in
            await Task.yield()
            guard !Task.isCancelled, let self else { return }
            self.motion.sync(self.store)
        }
    }
}

struct StudioPerformanceDestination: View {
    @ObservedObject var source: RewardsStore
    @ObservedObject var studio: StudioStore
    var initialLoading: Bool
    var opening: StudioPerformanceOpening?
    var openingToken: StudioPerformanceOpening.Token?
    var close: () -> Void
    @StateObject private var session: StudioPerformanceSession

    init(source: RewardsStore, studio: StudioStore, initialLoading: Bool = false,
         opening: StudioPerformanceOpening? = nil, openingToken: StudioPerformanceOpening.Token? = nil,
         close: @escaping () -> Void) {
        self.source = source
        self.studio = studio
        self.initialLoading = initialLoading
        self.opening = opening
        self.openingToken = openingToken
        self.close = close
        _session = StateObject(wrappedValue: StudioPerformanceSession(source: source))
    }

    var body: some View {
        StudioPerformanceView(store: session.store, studio: studio,
                              initialLoading: initialLoading,
                              opening: opening, openingToken: openingToken,
                              periodMotion: session.motion, close: close)
            .onChange(of: source.currentDateID) { _, _ in session.followCalendar(from: source) }
    }
}
