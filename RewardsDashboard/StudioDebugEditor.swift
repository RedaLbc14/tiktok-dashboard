import SwiftUI

struct StudioDebugAccountSection: View {
    @ObservedObject var store: RewardsStore
    @ObservedObject var studio: StudioStore
    @State private var pendingProfile: StudioProfile?

    var body: some View {
        Section("Compte et devise") {
            Picker("Compte de référence", selection: Binding(get: { studio.profile }, set: { if $0 != studio.profile { pendingProfile = $0 } })) {
                ForEach(StudioProfile.allCases) { Text($0.title).tag($0) }
            }.pickerStyle(.menu).accessibilityIdentifier("debugProfilePicker")
            Picker("Devise", selection: $studio.currency) {
                ForEach(StudioCurrency.allCases) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented).accessibilityIdentifier("debugCurrency")
        }
        .confirmationDialog("Charger les valeurs de référence ?", isPresented: Binding(get: { pendingProfile != nil }, set: { if !$0 { pendingProfile = nil } }), titleVisibility: .visible) {
            if let target = pendingProfile {
                Button("Charger \(target.title)", role: .destructive) {
                    studio.selectProfile(target, rewards: store)
                    pendingProfile = nil
                }
            }
            Button("Annuler", role: .cancel) { pendingProfile = nil }
        } message: { Text("Les montants actuels seront remplacés par ceux du compte sélectionné.") }
    }
}

private enum DebugDetailCategory: String, CaseIterable, Identifiable {
    case balance = "Solde", payments = "Paiements", videos = "Vidéos", performance = "Performances"
    var id: String { switch self { case .balance: "balance"; case .payments: "payments"; case .videos: "videos"; case .performance: "performance" } }
    var icon: String { switch self { case .balance: "wallet.bifold"; case .payments: "calendar"; case .videos: "play.rectangle"; case .performance: "chart.xyaxis.line" } }
}

struct StudioDebugEditor: View {
    @ObservedObject var store: RewardsStore
    @ObservedObject var studio: StudioStore
    @State private var category: DebugDetailCategory = .balance
    @State private var paymentYear: Int?
    @State private var showingReset = false
    private var years: [Int] {
        Set(store.entries.compactMap { Int($0.id.prefix(4)) } + studio.paymentOverrides.keys.compactMap { Int($0.prefix(4)) } + [store.selectedYear]).sorted(by: >)
    }
    private var selectedPaymentYear: Int { paymentYear ?? store.selectedYear }

    var body: some View {
        Form {
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(DebugDetailCategory.allCases) { item in
                            Button { category = item } label: {
                                Label(item.rawValue, systemImage: item.icon).font(.subheadline.weight(.medium))
                                    .padding(.horizontal, 13).padding(.vertical, 10)
                                    .foregroundStyle(category == item ? .white : .primary)
                                    .background(category == item ? DashboardStyle.blue : Color(.tertiarySystemGroupedBackground), in: Capsule())
                                    .contentShape(Rectangle())
                            }.buttonStyle(.plain).accessibilityIdentifier("debugCategory-\(item.id)")
                        }
                    }
                }.listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                    .listRowBackground(Color.clear)
            }
            switch category {
            case .balance: balanceSections
            case .payments: paymentSections
            case .videos: videoSections
            case .performance: performanceSections
            }
            Section {
                NavigationLink {
                    Form {
                        StudioDebugAccountSection(store: store, studio: studio)
                        Section("Parcours du compte") {
                            Toggle("Configuration des paiements terminée", isOn: $studio.onboardingCompleted)
                            Toggle("Tutoriel consulté", isOn: $studio.tutorialSeen)
                            Toggle("Afficher le tutoriel", isOn: $studio.showTutorial)
                            Toggle("Message de bienvenue fermé", isOn: $studio.welcomeDismissed)
                        }
                        Section {
                            Button("Rétablir les valeurs de ce compte", role: .destructive) { showingReset = true }
                        }
                    }.navigationTitle("Compte et options").navigationBarTitleDisplayMode(.inline)
                } label: { Label("Compte et options avancées", systemImage: "gearshape") }
            }
        }
        .navigationTitle("Tous les montants").navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("studioDebugForm")
        .confirmationDialog("Rétablir les valeurs de ce compte ?", isPresented: $showingReset, titleVisibility: .visible) {
            Button("Rétablir ce compte", role: .destructive) { studio.resetProfile(to: store) }
        }
    }

    private var balanceSections: some View {
        Group {
            Section {
                VStack(alignment: .leading, spacing: 5) {
                    Label("Solde total", systemImage: "wallet.bifold").font(.subheadline).foregroundStyle(.secondary)
                    Text(studio.money(studio.balance)).font(.system(size: 34, weight: .bold)).monospacedDigit()
                }.padding(.vertical, 8)
                amountLink("Modifier le solde", value: studio.balance, id: "balance") { studio.balance = $0 }
                amountLink("Récompenses de LIVE", value: studio.liveRewards, id: "live") { studio.liveRewards = $0 }
            }
            Section("Paiements programmés") {
                amountLink("Total programmé", value: studio.scheduledPayment, id: "scheduled") { studio.scheduledPayment = $0 }
                amountLink("Récompenses pour les créateurs", value: studio.creatorScheduledPayment, id: "creatorScheduled") { studio.creatorScheduledPayment = $0 }
                amountLink("Travailler avec les artistes", value: studio.artistRewards, id: "artists") { studio.artistRewards = $0 }
                amountLink("Seuil de retrait", value: studio.minimumWithdrawal, id: "minimumWithdrawal") { studio.minimumWithdrawal = $0 }
            }
        }
    }
    private var paymentSections: some View {
        Group {
            Section {
                Picker("Année", selection: Binding(get: { selectedPaymentYear }, set: { paymentYear = $0 })) {
                    ForEach(years, id: \.self) { Text(String($0)).tag($0) }
                }.accessibilityIdentifier("debugPaymentYear")
            }
            Section {
                ForEach((1...12).reversed(), id: \.self) { month in
                    let key = String(format: "%04d-%02d", selectedPaymentYear, month)
                    amountLink(RewardsStore.monthNames[month - 1].capitalized,
                               value: studio.paymentAmount(year: selectedPaymentYear, month: month, rewards: store), id: "payment-\(key)") {
                        studio.paymentOverrides[key] = $0
                    }
                }
            } header: { Text("Paiements de \(String(selectedPaymentYear))") }
            footer: { Text("Chaque paiement est indépendant des récompenses du graphique.") }
        }
    }
    private var videoSections: some View {
        Section {
            if studio.videos.isEmpty {
                ContentUnavailableView("Aucune vidéo", systemImage: "play.rectangle", description: Text("Ce compte ne contient aucune vidéo à modifier."))
            }
            ForEach(studio.videos) { video in
                NavigationLink {
                    StudioDebugVideoEditor(studio: studio, videoID: video.id)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "play.fill").font(.system(size: 18)).foregroundStyle(DashboardStyle.blue)
                            .frame(width: 42, height: 52).background(DashboardStyle.blue.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                        VStack(alignment: .leading, spacing: 5) {
                            Text(video.title).font(.subheadline.weight(.medium)).lineLimit(2)
                            Text(video.publishedAt).font(.caption).foregroundStyle(.secondary)
                            Text(studio.money(video.total)).font(.subheadline.weight(.semibold)).monospacedDigit()
                        }
                    }.padding(.vertical, 4)
                }.accessibilityIdentifier("debugVideo-\(video.id)")
            }
        } header: { Text("\(studio.videos.count) vidéos") }
        footer: { Text("Récompenses, vues et RPM peuvent être modifiés pour chaque vidéo.") }
    }
    private var performanceSections: some View {
        Group {
            Section("Récompenses · \(store.periodTitle)") {
                ForEach(StudioPeriodAmount.allCases) { kind in
                    NavigationLink {
                        StudioPeriodAmountEditor(store: store, studio: studio, kind: kind)
                    } label: { LabeledContent(kind.title, value: studio.money(kind.value(in: store))) }
                        .accessibilityIdentifier("debugAllPeriod-\(kind.rawValue)")
                }
            }
            Section("Performances du compte") {
                integerLink("Vues admissibles", value: studio.creatorMetrics.qualifiedViews, id: "qualifiedViews") { studio.creatorMetrics.qualifiedViews = $0 }
                rateLink("RPM", value: studio.creatorMetrics.rpm, id: "rpm") { studio.creatorMetrics.rpm = $0 }
                integerLink("Vues", value: studio.creatorMetrics.views, id: "views") { studio.creatorMetrics.views = $0 }
                integerLink("Nombre de vidéos", value: studio.creatorMetrics.videoCount, id: "videoCount") { studio.creatorMetrics.videoCount = $0 }
                integerLink("Abonnés", value: studio.creatorMetrics.followers, id: "followers") { studio.creatorMetrics.followers = $0 }
                integerLink("J’aime", value: studio.creatorMetrics.likes, id: "likes") { studio.creatorMetrics.likes = $0 }
            }
        }
    }

    private func amountLink(_ title: String, value: Double, id: String, save: @escaping (Double) -> Void) -> some View {
        NavigationLink {
            StudioNumberEditor(title: title, amount: value, symbol: studio.currency.symbol, save: save)
        } label: {
            LabeledContent(title, value: studio.money(value))
        }.accessibilityIdentifier("debugAmount-\(id)")
    }

    private func rateLink(_ title: String, value: Double, id: String, save: @escaping (Double) -> Void) -> some View {
        NavigationLink {
            StudioNumberEditor(title: title, amount: value, symbol: studio.currency.symbol, precision: 4, save: save)
        } label: {
            LabeledContent(title, value: studio.money(value))
        }.accessibilityIdentifier("debugMetric-\(id)")
    }

    private func integerLink(_ title: String, value: Int, id: String, save: @escaping (Int) -> Void) -> some View {
        NavigationLink {
            StudioNumberEditor(title: title, amount: Double(value), symbol: "", precision: 0) { save(Int($0)) }
        } label: {
            LabeledContent(title, value: value.formatted(.number.locale(Locale(identifier: "fr_FR"))))
        }.accessibilityIdentifier("debugMetric-\(id)")
    }
}

private struct StudioDebugVideoEditor: View {
    @ObservedObject var studio: StudioStore
    let videoID: String
    private var video: StudioVideo? { studio.videos.first { $0.id == videoID } }

    var body: some View {
        Form {
            if let video {
                Section {
                    Text(video.title)
                    if !video.publishedAt.isEmpty { Text(video.publishedAt).foregroundStyle(.secondary) }
                }
                Section("Montants de cette vidéo") {
                    videoAmount("Récompenses totales", amount: video.total, id: "total") {
                        studio.updateVideo(id: videoID, reward: $0)
                    }
                    videoAmount("Récompense standard", amount: video.standard, id: "standard") {
                        studio.updateVideo(id: videoID, standard: $0)
                    }
                    videoAmount("Récompense supplémentaire", amount: video.additional, id: "additional") {
                        studio.updateVideo(id: videoID, additional: $0)
                    }
                    videoAmount("RPM", amount: video.rpm, id: "rpm", precision: 4) {
                        studio.updateVideo(id: videoID, rpm: $0)
                    }
                }
                Section("Vues de cette vidéo") {
                    NavigationLink {
                        StudioNumberEditor(title: "Vues admissibles", amount: Double(video.qualifiedViews), symbol: "", precision: 0) { value in
                            updateViews(qualified: Int(value))
                        }
                    } label: {
                        LabeledContent("Vues admissibles", value: video.qualifiedViews.formatted())
                    }.accessibilityIdentifier("debugVideoAmount-qualified")
                    NavigationLink {
                        StudioNumberEditor(title: "Vues", amount: Double(video.views), symbol: "", precision: 0) { value in
                            updateViews(total: Int(value))
                        }
                    } label: {
                        LabeledContent("Vues", value: video.views.formatted())
                    }.accessibilityIdentifier("debugVideoAmount-views")
                }
            }
        }.navigationTitle("Modifier la vidéo").navigationBarTitleDisplayMode(.inline)
            .accessibilityIdentifier("debugVideoForm")
    }

    private func videoAmount(_ title: String, amount: Double, id: String, precision: Int = 2, save: @escaping (Double) -> Void) -> some View {
        NavigationLink {
            StudioNumberEditor(title: title, amount: amount, symbol: studio.currency.symbol, precision: precision, save: save)
        } label: {
            LabeledContent(title, value: studio.money(amount))
        }.accessibilityIdentifier("debugVideoAmount-\(id)")
    }

    private func updateViews(total: Int? = nil, qualified: Int? = nil) {
        guard let index = studio.videos.firstIndex(where: { $0.id == videoID }) else { return }
        var value = studio.videos[index]
        if let total { value.views = total }
        if let qualified { value.qualifiedViews = qualified }
        studio.videos[index] = value
    }
}

struct StudioNumberEditor: View {
    let title: String
    let symbol: String
    let precision: Int
    let save: (Double) throws -> Void
    let completion: (() -> Void)?
    @State private var text: String
    @State private var errorMessage: String?
    @Environment(\.dismiss) private var dismiss

    init(title: String, amount: Double, symbol: String, precision: Int = 2, completion: (() -> Void)? = nil, save: @escaping (Double) throws -> Void) {
        self.title = title; self.symbol = symbol; self.precision = precision; self.save = save; self.completion = completion
        _text = State(initialValue: String(format: "%.*f", precision, amount))
    }

    private var parsed: Double? {
        let raw = text.replacingOccurrences(of: "\u{00A0}", with: "").replacingOccurrences(of: "\u{202F}", with: "")
            .replacingOccurrences(of: " ", with: "").replacingOccurrences(of: ",", with: ".")
        guard let value = Double(raw), value.isFinite, (0...1_000_000_000).contains(value) else { return nil }
        let factor = pow(10.0, Double(precision))
        return (value * factor).rounded() / factor
    }

    var body: some View {
        Form {
            Section(title) {
                HStack {
                    if !symbol.isEmpty { Text(symbol).foregroundStyle(.secondary) }
                    TextField(precision == 0 ? "0" : "0,00", text: $text)
                        .keyboardType(precision == 0 ? .numberPad : .decimalPad)
                        .monospacedDigit().multilineTextAlignment(.trailing)
                        .accessibilityLabel(title).accessibilityIdentifier("debugMoneyInput")
                }
                Button {
                    guard let parsed else { return }
                    do {
                        try save(parsed)
                        if let completion { completion() } else { dismiss() }
                    }
                    catch { errorMessage = error.localizedDescription }
                } label: {
                    Text("Enregistrer").frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.disabled(parsed == nil).accessibilityIdentifier("debugMoneySave")
                if parsed == nil && !text.isEmpty {
                    Text("Saisis une valeur entre 0 et 1 000 000 000.").font(.footnote).foregroundStyle(.red)
                }
            }
        }
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("debugMoneyEditor")
        .alert("Impossible de modifier le montant", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK") { errorMessage = nil }
        } message: { Text(errorMessage ?? "") }
    }
}

enum StudioPeriodAmount: String, CaseIterable, Identifiable, Hashable {
    case total, standard, additional
    var id: String { rawValue }
    var title: String {
        switch self {
        case .total: return "Récompenses totales"
        case .standard: return "Standard"
        case .additional: return "Supplémentaire"
        }
    }
    @MainActor func value(in store: RewardsStore) -> Double {
        switch self {
        case .total: return store.total
        case .standard: return store.standardTotal
        case .additional: return store.additionalTotal
        }
    }
}

struct StudioPeriodAmountEditor: View {
    @ObservedObject var store: RewardsStore
    @ObservedObject var studio: StudioStore
    let kind: StudioPeriodAmount
    var completion: (() -> Void)? = nil

    var body: some View {
        StudioNumberEditor(title: kind.title, amount: kind.value(in: store), symbol: studio.currency.symbol, completion: completion) { amount in
            try StudioPeriodReallocation.apply(amount: amount, kind: kind, to: store)
        }
    }
}

/// Changes one aggregate without flattening the user's graph. The import is a
/// single validated transaction, including for an annual view with daily rows.
enum StudioPeriodReallocation {
    @MainActor static func apply(amount: Double, kind: StudioPeriodAmount, to store: RewardsStore) throws {
        guard amount.isFinite, (0...1_000_000_000).contains(amount) else { throw RewardsStore.ImportError.invalidFile }
        var visible = store.visibleEntries
        if store.period == .year {
            // The annual reference can deliberately end at the last completed
            // month. Future-month records still exist for the monthly view and
            // must remain completely outside this edit, including zero months.
            if let lastMonth = store.annualEndMonthOverride,
               store.selectedYear == Int(store.effectiveReferenceDate.prefix(4)) {
                visible = visible.filter { entry in
                    guard let month = Int(entry.id.split(separator: "-")[1]) else { return false }
                    return month <= lastMonth
                }
            }
            let eligibleMonths = Set(visible.map { String($0.id.prefix(7)) })
            var daily = Dictionary(store.entries.filter { eligibleMonths.contains(String($0.id.prefix(7))) }.map { ($0.id, $0) }, uniquingKeysWith: { _, new in new })
            for month in visible where daily[month.id] == nil { daily[month.id] = RewardEntry(id: month.id, standard: 0, additional: 0) }
            visible = daily.values.sorted { $0.id < $1.id }
        }
        guard !visible.isEmpty else { throw RewardsStore.ImportError.invalidFile }
        let target = RewardEntry.money(amount)
        let standard: Double
        let additional: Double
        switch kind {
        case .total:
            standard = store.total > 0 ? RewardEntry.money(target * store.standardTotal / store.total) : target
            additional = RewardEntry.money(target - standard)
        case .standard:
            standard = target; additional = store.additionalTotal
        case .additional:
            standard = store.standardTotal; additional = target
        }
        let standards = allocate(amount: standard, weights: visible.map(\.standard), fallback: visible.map(\.total))
        let additionals = allocate(amount: additional, weights: visible.map(\.additional), fallback: visible.map(\.total))
        var merged = Dictionary(store.entries.map { ($0.id, $0) }, uniquingKeysWith: { _, new in new })
        for (index, entry) in visible.enumerated() {
            merged[entry.id] = RewardEntry(id: entry.id, standard: standards[index], additional: additionals[index])
        }
        var snapshot = try JSONSerialization.jsonObject(with: store.exportData()) as? [String: Any] ?? [:]
        snapshot["entries"] = merged.values.sorted { $0.id < $1.id }.map { ["id": $0.id, "standard": $0.standard, "additional": $0.additional] as [String: Any] }
        try store.importData(JSONSerialization.data(withJSONObject: snapshot, options: [.sortedKeys]))
    }

    /// Saves a selected daily/monthly bar without flattening the days behind an
    /// annual aggregate, and without writing any other month.
    @MainActor static func applyBar(standard: Double, additional: Double, entry: RewardEntry, yearly: Bool, to store: RewardsStore) throws {
        guard standard.isFinite, additional.isFinite,
              (0...1_000_000_000).contains(standard), (0...1_000_000_000).contains(additional) else { throw RewardsStore.ImportError.invalidFile }
        guard yearly else {
            store.updateEntry(id: entry.id, standard: standard, additional: additional)
            return
        }
        let prefix = String(entry.id.prefix(7)) + "-"
        var daily = store.entries.filter { $0.id.hasPrefix(prefix) }.sorted { $0.id < $1.id }
        if daily.isEmpty { daily = [RewardEntry(id: entry.id, standard: 0, additional: 0)] }
        let standards = allocate(amount: standard, weights: daily.map(\.standard), fallback: daily.map(\.total))
        let additionals = allocate(amount: additional, weights: daily.map(\.additional), fallback: daily.map(\.total))
        var merged = Dictionary(store.entries.map { ($0.id, $0) }, uniquingKeysWith: { _, new in new })
        for (index, old) in daily.enumerated() {
            merged[old.id] = RewardEntry(id: old.id, standard: standards[index], additional: additionals[index])
        }
        var snapshot = try JSONSerialization.jsonObject(with: store.exportData()) as? [String: Any] ?? [:]
        snapshot["entries"] = merged.values.sorted { $0.id < $1.id }.map { ["id": $0.id, "standard": $0.standard, "additional": $0.additional] as [String: Any] }
        try store.importData(JSONSerialization.data(withJSONObject: snapshot, options: [.sortedKeys]))
    }

    static func allocate(amount: Double, weights: [Double], fallback: [Double]) -> [Double] {
        guard amount.isFinite, amount >= 0, amount < Double(Int.max) / 100, !weights.isEmpty,
              weights.allSatisfy({ $0.isFinite && $0 >= 0 }),
              fallback.count == weights.count, fallback.allSatisfy({ $0.isFinite && $0 >= 0 }) else { return [] }
        let selected = weights.reduce(0, +) > 0 ? weights : (fallback.reduce(0, +) > 0 ? fallback : Array(repeating: 1, count: weights.count))
        let cents = Int((amount * 100).rounded())
        let total = selected.reduce(0, +)
        let exact = selected.map { Double(cents) * $0 / total }
        var allocated = exact.map { Int($0.rounded(.down)) }
        let order = exact.indices.sorted { exact[$0] - Double(allocated[$0]) > exact[$1] - Double(allocated[$1]) }
        let remainder = cents - allocated.reduce(0, +)
        if remainder > 0 {
            for index in 0..<remainder { allocated[order[index % order.count]] += 1 }
        } else if remainder < 0 {
            let reverse = order.reversed().filter { allocated[$0] > 0 }
            for index in 0..<(-remainder) { allocated[reverse[index % reverse.count]] -= 1 }
        }
        return allocated.map { Double($0) / 100 }
    }
}
