import SwiftUI
import UniformTypeIdentifiers

struct DebugEditor: View {
    @ObservedObject var store: RewardsStore
    @ObservedObject var studio: StudioStore
    let close: () -> Void
    let toggleNovemberDemo: () -> Void
    @State private var selectedID: String?
    @State private var editingPeriodAmount: StudioPeriodAmount?
    @State private var showingImporter = false
    @State private var showingExporter = false
    @State private var showingReset = false
    @State private var exportDocument = RewardsJSONDocument()
    @State private var errorMessage: String?

    private var editableBarEntries: [RewardEntry] { DebugBarEditing.editableEntries(in: store) }
    private var selectedEntry: RewardEntry? {
        editableBarEntries.first { $0.id == selectedID } ?? editableBarEntries.first
    }

    init(store: RewardsStore, studio: StudioStore? = nil, close: @escaping () -> Void, toggleNovemberDemo: @escaping () -> Void = {}) {
        self.store = store
        self.studio = studio ?? StudioStore()
        self.close = close
        self.toggleNovemberDemo = toggleNovemberDemo
    }

    var body: some View {
        if store.isNovemberDemo { demoOptions }
        else { editor }
    }

    private var demoOptions: some View {
        NavigationStack {
            Form {
                Section {
                    Button("Quitter la démonstration", action: toggleNovemberDemo)
                        .accessibilityIdentifier("closeNovemberDemo")
                } footer: {
                    Text("Les récompenses de cette démonstration sont fictives et s’arrêtent au \(store.referenceDay) novembre \(store.referenceYear).")
                }
            }
            .navigationTitle("Démo de novembre 2026")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Terminé", action: close).accessibilityIdentifier("debugDone") } }
            .accessibilityIdentifier("debugForm")
        }
        .tint(DashboardStyle.blue)
    }

    private var editor: some View {
        NavigationStack {
            Form {
                Section {
                    Button("Ouvrir la démo de novembre 2026", action: toggleNovemberDemo)
                        .accessibilityIdentifier("openNovemberDemo")
                }
                Section {
                    preview
                        .listRowInsets(EdgeInsets(top: 18, leading: 16, bottom: 18, trailing: 16))
                } header: {
                    Text("1 · Choisir la période")
                }
                Section {
                    Picker("Vue", selection: $store.period) {
                        ForEach(DashboardPeriod.allCases) { Text($0.title).tag($0) }
                    }.pickerStyle(.segmented).accessibilityIdentifier("debugPeriodPicker")
                    HStack {
                        if store.period == .month {
                            Picker("Mois", selection: $store.selectedMonth) {
                                ForEach(1...12, id: \.self) { Text(RewardsStore.monthNames[$0 - 1].capitalized).tag($0) }
                            }.labelsHidden().accessibilityIdentifier("debugMonthPicker")
                        } else { Text("Année") }
                        Spacer()
                        Stepper(String(store.selectedYear), value: $store.selectedYear, in: 1900...2199)
                            .fixedSize().accessibilityIdentifier("debugYearPicker")
                    }
                    if store.period == .custom {
                        DatePicker("Du", selection: dateBinding(start: true), in: dateBounds(start: true), displayedComponents: .date)
                        DatePicker("Au", selection: dateBinding(start: false), in: dateBounds(start: false), displayedComponents: .date)
                    }
                }
                Section {
                    if let entry = selectedEntry {
                        Picker(store.period == .year ? "Mois sélectionné" : "Jour sélectionné", selection: Binding(get: { entry.id }, set: { selectedID = $0 })) {
                            ForEach(editableBarEntries) { item in Text(DebugBarEditing.title(item, yearly: store.period == .year)).tag(item.id) }
                        }.accessibilityIdentifier("debugSelectedBarPicker")
                        NavigationLink {
                            DebugBarAmountEditor(store: store, studio: studio, entryID: entry.id, yearly: store.period == .year)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Modifier \(DebugBarEditing.title(entry, yearly: store.period == .year))").font(.headline)
                                    Text("Standard \(studio.money(entry.standard)) · Suppl. \(studio.money(entry.additional))")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 8)
                                Text(studio.money(entry.total)).fontWeight(.semibold).monospacedDigit()
                            }.padding(.vertical, 4)
                        }.accessibilityIdentifier("debugEditSelectedBar")
                    }
                    NavigationLink {
                        DebugAllBarsEditor(store: store)
                    } label: {
                        Label("Saisie rapide de toutes les valeurs", systemImage: "tablecells")
                    }.accessibilityIdentifier("debugAllBars")
                    NavigationLink {
                        DebugComposerEditor(store: store, studio: studio)
                    } label: {
                        Label("Créer une répartition", systemImage: "chart.bar.xaxis")
                    }.accessibilityIdentifier("debugComposer")
                } header: { Text("2 · Ajuster le graphique") }
                footer: { Text("Touche une barre dans l’aperçu pour la sélectionner. Les totaux s’additionnent automatiquement.") }

                Section {
                    NavigationLink {
                        StudioDebugEditor(store: store, studio: studio)
                    } label: {
                        DebugCategoryRow(icon: "slider.horizontal.3", title: "Solde, paiements, vidéos", subtitle: "Tous les montants, au même endroit", tint: .blue)
                    }.accessibilityIdentifier("debugAllAmounts")
                } header: { Text("3 · Compléter le dashboard") }
                footer: { Label("Enregistré sur cet iPhone", systemImage: "checkmark.circle.fill").foregroundStyle(.secondary) }

                Section {
                    NavigationLink {
                        advancedOptions
                    } label: { Label("Options avancées", systemImage: "gearshape") }
                    .accessibilityIdentifier("debugAdvanced")
                }
            }
            .accessibilityIdentifier("debugForm")
            .navigationDestination(item: $editingPeriodAmount) { kind in
                StudioPeriodAmountEditor(store: store, studio: studio, kind: kind, completion: { editingPeriodAmount = nil })
            }
            .navigationTitle("Mode debug")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Terminé", action: close).accessibilityIdentifier("debugDone") } }
            .environment(\.locale, Locale(identifier: "fr_FR"))
            .environment(\.timeZone, TimeZone(secondsFromGMT: 0)!)
            .tint(DashboardStyle.blue)
            .fileImporter(isPresented: $showingImporter, allowedContentTypes: [.json]) { result in
                do {
                    let url = try result.get()
                    let granted = url.startAccessingSecurityScopedResource()
                    defer { if granted { url.stopAccessingSecurityScopedResource() } }
                    try store.importData(Data(contentsOf: url))
                    studio.adoptImportedRewards(from: store)
                } catch { errorMessage = error.localizedDescription }
            }
            .fileExporter(isPresented: $showingExporter, document: exportDocument, contentType: .json, defaultFilename: "recompenses-dashboard") { result in
                if case .failure(let error) = result { errorMessage = error.localizedDescription }
            }
            .confirmationDialog("Rétablir les valeurs originales ?", isPresented: $showingReset, titleVisibility: .visible) {
                Button("Rétablir les captures", role: .destructive) {
                    studio.selectProfile(.original, rewards: store)
                    studio.resetProfile(to: store)
                }
            } message: { Text("Toutes tes modifications locales seront remplacées par les valeurs des captures.") }
            .alert("Impossible de modifier les données", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK") { errorMessage = nil }
            } message: { Text(errorMessage ?? "") }
        }
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(store.periodTitle.capitalized).font(.subheadline).foregroundStyle(.secondary)
                Spacer()
                Text("APERÇU EN DIRECT").font(.system(size: 9, weight: .bold)).tracking(0.7)
                    .foregroundStyle(DashboardStyle.blue).padding(.horizontal, 8).padding(.vertical, 5)
                    .background(DashboardStyle.blue.opacity(0.08), in: Capsule())
            }
            Button { editingPeriodAmount = .total } label: {
                HStack(alignment: .firstTextBaseline) {
                    Text(studio.money(store.total)).font(.system(size: 34, weight: .bold)).monospacedDigit().foregroundStyle(.primary).lineLimit(1).minimumScaleFactor(0.55)
                    Spacer()
                    Image(systemName: "square.and.pencil").font(.title3).foregroundStyle(DashboardStyle.blue)
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("debugPeriod-total")
            DebugGraphPreview(entries: editableBarEntries, selectedID: selectedEntry?.id) { selectedID = $0 }
                .frame(height: 134).accessibilityIdentifier("debugGraphPreview")
            HStack(spacing: 10) {
                summaryLink(.standard, color: DashboardStyle.blue)
                summaryLink(.additional, color: DashboardStyle.cyan)
            }
        }
    }

    private func summaryLink(_ kind: StudioPeriodAmount, color: Color) -> some View {
        Button { editingPeriodAmount = kind } label: {
            VStack(alignment: .leading, spacing: 5) {
                Label(kind.title, systemImage: "circle.fill").font(.caption).foregroundStyle(color)
                HStack {
                    Text(studio.money(kind.value(in: store))).font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(.primary)
                    Spacer(minLength: 2)
                    Image(systemName: "pencil").font(.caption).foregroundStyle(.secondary)
                }
            }.padding(11).frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(.separator).opacity(0.3), lineWidth: 0.5))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("debugPeriod-\(kind.rawValue)")
    }

    private var advancedOptions: some View {
        Form {
            StudioDebugAccountSection(store: store, studio: studio)
            Section("Comparaison") { Toggle("Superposition de la capture", isOn: $store.showComparison) }
            Section("Sauvegarde des récompenses") {
                Button("Exporter les valeurs en JSON", systemImage: "square.and.arrow.up") {
                    do { exportDocument = RewardsJSONDocument(data: try store.exportData()); showingExporter = true }
                    catch { errorMessage = error.localizedDescription }
                }
                Button("Importer un fichier JSON", systemImage: "square.and.arrow.down") { showingImporter = true }
            }
            Section("Captures de référence") {
                Button("Afficher octobre 2026 (capture à zéro)") { store.selectedYear = 2026; store.selectedMonth = 10; store.period = .month }
                Button("Afficher mars 2026") { store.selectedYear = 2026; store.selectedMonth = 3; store.period = .month }
                Button("Rétablir toutes les captures de référence", role: .destructive) { showingReset = true }
            }
        }.navigationTitle("Options avancées").navigationBarTitleDisplayMode(.inline)
    }

    private func dateBinding(start: Bool) -> Binding<Date> {
        Binding(get: { RewardsStore.date(start ? store.customStart : store.customEnd) ?? Date() }, set: { date in
            let id = RewardsStore.dateID(date)
            guard let selected = RewardsStore.date(id) else { return }
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(secondsFromGMT: 0)!
            if start {
                store.customStart = id
                let latest = RewardsStore.dateID(calendar.date(byAdding: .day, value: RewardsStore.maximumCustomRangeDays - 1, to: selected)!)
                if id > store.customEnd { store.customEnd = id }
                else if store.customEnd > latest { store.customEnd = latest }
            } else {
                store.customEnd = id
                let earliest = RewardsStore.dateID(calendar.date(byAdding: .day, value: -(RewardsStore.maximumCustomRangeDays - 1), to: selected)!)
                if id < store.customStart { store.customStart = id }
                else if store.customStart < earliest { store.customStart = earliest }
            }
        })
    }
    private func dateBounds(start: Bool) -> ClosedRange<Date> {
        let earliest = RewardsStore.date("1900-01-01")!
        let latest = RewardsStore.date("2199-12-31")!
        guard !start, let first = RewardsStore.date(store.customStart) else { return earliest...latest }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let last = calendar.date(byAdding: .day, value: RewardsStore.maximumCustomRangeDays - 1, to: first)!
        return first...min(last, latest)
    }
}

struct DebugCategoryRow: View {
    let icon: String
    let title: String
    let subtitle: String
    var tint: Color = .blue
    var body: some View {
        HStack(spacing: 13) {
            Image(systemName: icon).font(.system(size: 20, weight: .medium)).foregroundStyle(tint)
                .frame(width: 42, height: 42).background(tint.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
        }.padding(.vertical, 5).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
    }
}

struct DebugGraphPreview: View {
    let entries: [RewardEntry]
    var selectedID: String? = nil
    var select: (String) -> Void = { _ in }
    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let height = geometry.size.height - 16
            let maximum = max(entries.map(\.total).max() ?? 0, 0.01) * 1.12
            let step = width / CGFloat(max(entries.count, 1))
            Canvas { context, _ in
                for fraction in [0.0, 0.5, 1.0] {
                    let y = height * fraction
                    var path = Path(); path.move(to: CGPoint(x: 0, y: y)); path.addLine(to: CGPoint(x: width, y: y))
                    context.stroke(path, with: .color(Color(.separator).opacity(0.4)), style: StrokeStyle(lineWidth: 0.5, dash: fraction == 1 ? [] : [2, 3]))
                }
                for (index, entry) in entries.enumerated() {
                    let x = CGFloat(index) * step
                    if entry.id == selectedID {
                        context.fill(Path(roundedRect: CGRect(x: x, y: 0, width: step, height: height), cornerRadius: 3), with: .color(DashboardStyle.blue.opacity(0.06)))
                    }
                    let barWidth = max(0.5, min(22, step * 0.65))
                    let standardHeight = CGFloat(entry.standard / maximum) * height
                    let totalHeight = CGFloat(entry.total / maximum) * height
                    let rect = CGRect(x: x + (step - barWidth) / 2, y: height - totalHeight, width: barWidth, height: max(0, totalHeight))
                    if totalHeight > 0 {
                        context.fill(Path(roundedRect: rect, cornerRadius: min(2, totalHeight / 2)), with: .color(DashboardStyle.cyan))
                        context.fill(Path(CGRect(x: rect.minX, y: height - standardHeight, width: barWidth, height: standardHeight)), with: .color(DashboardStyle.blue))
                    }
                }
            }
            .contentShape(Rectangle())
            .gesture(SpatialTapGesture().onEnded { tap in
                guard !entries.isEmpty else { return }
                let index = min(entries.count - 1, max(0, Int(tap.location.x / max(step, 0.01))))
                select(entries[index].id)
            })
            .accessibilityLabel("Aperçu du graphique, \(entries.count) valeurs")
            HStack {
                if let first = entries.first { Text(DebugBarEditing.shortTitle(first)) }
                Spacer()
                if let last = entries.last { Text(DebugBarEditing.shortTitle(last)) }
            }.font(.system(size: 10)).foregroundStyle(.secondary).offset(y: height + 4)
        }
    }
}

/// Editing helpers never write during preview or selection. A saved annual bar
/// reallocates the existing daily records within that month in one transaction.
enum DebugBarEditing {
    @MainActor static func editableEntries(in store: RewardsStore) -> [RewardEntry] {
        let entries = store.visibleEntries
        guard store.period == .year,
              let lastMonth = store.effectiveAnnualEndMonth else { return entries }
        return entries.filter { (Int($0.id.dropFirst(5).prefix(2)) ?? 12) <= lastMonth }
    }
    @MainActor static func title(_ entry: RewardEntry, yearly: Bool) -> String {
        let components = entry.id.split(separator: "-")
        guard components.count == 3, let month = Int(components[1]), (1...12).contains(month), let day = Int(components[2]) else { return entry.id }
        return yearly ? RewardsStore.monthNames[month - 1].capitalized : "\(day) \(RewardsStore.monthNames[month - 1])"
    }
    static func shortTitle(_ entry: RewardEntry) -> String { String(entry.id.suffix(2)) + "/" + String(entry.id.dropFirst(5).prefix(2)) }
    static func parse(_ text: String) -> Double? {
        let raw = text.replacingOccurrences(of: "\u{00A0}", with: "").replacingOccurrences(of: "\u{202F}", with: "").replacingOccurrences(of: " ", with: "").replacingOccurrences(of: ",", with: ".")
        guard let value = Double(raw), value.isFinite, (0...1_000_000_000).contains(value) else { return nil }
        return RewardEntry.money(value)
    }
}

private struct DebugBarAmountEditor: View {
    @ObservedObject var store: RewardsStore
    @ObservedObject var studio: StudioStore
    let entryID: String
    let yearly: Bool
    @State private var totalText = ""
    @State private var standardText = ""
    @State private var additionalText = ""
    @State private var mode = 0
    @State private var initialized = false
    @State private var errorMessage: String?
    @Environment(\.dismiss) private var dismiss
    private var entry: RewardEntry? { store.visibleEntries.first { $0.id == entryID } }
    private var components: (Double, Double)? {
        guard let entry else { return nil }
        if mode == 0 {
            guard let total = DebugBarEditing.parse(totalText) else { return nil }
            let standard = entry.total > 0 ? RewardEntry.money(total * entry.standard / entry.total) : total
            return (standard, RewardEntry.money(total - standard))
        }
        guard let standard = DebugBarEditing.parse(standardText), let additional = DebugBarEditing.parse(additionalText) else { return nil }
        return (standard, additional)
    }
    var body: some View {
        Form {
            if let entry {
                Section {
                    Text(studio.money(components.map { $0.0 + $0.1 } ?? entry.total))
                        .font(.system(size: 34, weight: .bold)).monospacedDigit().padding(.vertical, 8)
                    Picker("Modifier", selection: $mode) { Text("Total").tag(0); Text("Standard + suppl.").tag(1) }.pickerStyle(.segmented)
                    if mode == 0 { field("Total", text: $totalText, id: "debugBarTotal") }
                    else {
                        field("Standard", text: $standardText, id: "debug-standard-\(entryID)")
                        field("Supplémentaire", text: $additionalText, id: "debug-additional-\(entryID)")
                    }
                } footer: { Text(mode == 0 ? "Le total conserve la proportion standard / supplémentaire." : "Les deux montants s’additionnent pour former le total.") }
                Section {
                    Button {
                        guard let components else { return }
                        do {
                            try StudioPeriodReallocation.applyBar(standard: components.0, additional: components.1, entry: entry, yearly: yearly, to: store)
                            dismiss()
                        } catch { errorMessage = error.localizedDescription }
                    } label: {
                        Text("Enregistrer").frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }.disabled(components == nil).accessibilityIdentifier("debugBarSave")
                } footer: { Text(yearly ? "Seul ce mois est modifié. La forme de ses journées est conservée." : "Seule cette journée est modifiée.") }
            }
        }.navigationTitle(entry.map { DebugBarEditing.title($0, yearly: yearly) } ?? "Modifier la barre")
            .navigationBarTitleDisplayMode(.inline).accessibilityIdentifier("debugBarEditor")
            .onAppear {
                guard !initialized, let entry else { return }; initialized = true
                totalText = String(format: "%.2f", entry.total); standardText = String(format: "%.2f", entry.standard); additionalText = String(format: "%.2f", entry.additional)
            }
            .onChange(of: mode) { _, next in
                guard let entry else { return }
                if next == 1, let total = DebugBarEditing.parse(totalText) {
                    let standard = entry.total > 0 ? RewardEntry.money(total * entry.standard / entry.total) : total
                    standardText = String(format: "%.2f", standard)
                    additionalText = String(format: "%.2f", RewardEntry.money(total - standard))
                } else if next == 0, let standard = DebugBarEditing.parse(standardText), let additional = DebugBarEditing.parse(additionalText) {
                    totalText = String(format: "%.2f", RewardEntry.money(standard + additional))
                }
            }
            .alert("Impossible de modifier", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) { Button("OK") { errorMessage = nil } } message: { Text(errorMessage ?? "") }
    }
    private func field(_ title: String, text: Binding<String>, id: String) -> some View {
        HStack { Text(title); Spacer(); Text(studio.currency.symbol).foregroundStyle(.secondary); TextField("0,00", text: text).keyboardType(.decimalPad).multilineTextAlignment(.trailing).monospacedDigit().accessibilityIdentifier(id) }
    }
}

private struct DebugAllBarsEditor: View {
    @ObservedObject var store: RewardsStore
    var body: some View {
        Form {
            Section {
                ForEach(DebugBarEditing.editableEntries(in: store)) { entry in
                    DebugValueRow(entry: entry, isYear: store.period == .year) { standard, additional in
                        try? StudioPeriodReallocation.applyBar(standard: standard, additional: additional, entry: entry, yearly: store.period == .year, to: store)
                    }
                }
            } header: { HStack { Text(store.period == .year ? "Mois" : "Jour"); Spacer(); Text("Standard / Supplémentaire") } }
            footer: { Text("Chaque saisie valide est enregistrée immédiatement. Les autres journées et mois restent inchangés.") }
        }.navigationTitle("Saisie rapide").navigationBarTitleDisplayMode(.inline).accessibilityIdentifier("debugAllBarsForm")
    }
}

private struct DebugComposerEditor: View {
    @ObservedObject var store: RewardsStore
    @ObservedObject var studio: StudioStore
    @State private var standardText = ""
    @State private var additionalText = ""
    @State private var pattern: RewardsStore.DistributionPattern = .even
    @State private var initialized = false
    @State private var undoData: Data?
    @State private var message: String?
    @State private var errorMessage: String?
    private var preview: [RewardEntry] {
        let entries = DebugBarEditing.editableEntries(in: store).filter { !store.isLiveCalendar || $0.id <= store.effectiveReferenceDate }
        guard let standard = DebugBarEditing.parse(standardText), let additional = DebugBarEditing.parse(additionalText), !entries.isEmpty else { return [] }
        let weights = entries.indices.map { index -> Double in
            switch pattern {
            case .even: return 1
            case .rising: return Double(index + 1)
            case .falling: return Double(entries.count - index)
            case .peaks: return index % 7 == 0 ? 5 : (index % 3 == 0 ? 2 : 0.6)
            }
        }
        let first = StudioPeriodReallocation.allocate(amount: standard, weights: weights, fallback: weights)
        let second = StudioPeriodReallocation.allocate(amount: additional, weights: weights, fallback: weights)
        return entries.enumerated().map { RewardEntry(id: $0.element.id, standard: first[$0.offset], additional: second[$0.offset]) }
    }
    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    Text(studio.money(preview.reduce(0) { $0 + $1.total })).font(.system(size: 30, weight: .bold)).monospacedDigit()
                    DebugGraphPreview(entries: preview).frame(height: 140)
                }.padding(.vertical, 8)
            } header: { Text("Aperçu · \(store.periodTitle)") }
            footer: { Text("Cet aperçu ne change aucun montant avant d’appuyer sur Appliquer.") }
            Section("Montants à répartir") {
                field("Standard", text: $standardText, id: "debugBulkStandard")
                field("Supplémentaire", text: $additionalText, id: "debugBulkAdditional")
            }
            Section("Forme du graphique") {
                ForEach(RewardsStore.DistributionPattern.allCases) { item in
                    Button { pattern = item; message = nil } label: {
                        HStack {
                            Image(systemName: icon(item)).frame(width: 27)
                            Text(item.rawValue).foregroundStyle(.primary)
                            Spacer()
                            if item == pattern { Image(systemName: "checkmark.circle.fill") }
                        }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }.accessibilityIdentifier("debugPattern-\(item.id)")
                }
            }
            Section {
                Button {
                    guard let first = DebugBarEditing.parse(standardText), let second = DebugBarEditing.parse(additionalText), !preview.isEmpty else { return }
                    do {
                        undoData = try store.exportData()
                        store.distribute(standard: first, additional: second, pattern: pattern)
                        message = "\(studio.money(store.total)) répartis sur \(preview.count) valeurs."
                    } catch { errorMessage = error.localizedDescription }
                } label: {
                    Text("Appliquer à cette période").fontWeight(.semibold).frame(maxWidth: .infinity).padding(.vertical, 7).contentShape(Rectangle())
                }.disabled(preview.isEmpty).accessibilityIdentifier("debugBulkApply")
                if let message { Label(message, systemImage: "checkmark.circle.fill").font(.footnote).foregroundStyle(.green) }
                if let undoData {
                    Button {
                        do { try store.importData(undoData); self.undoData = nil; message = "La répartition précédente a été restaurée." }
                        catch { errorMessage = error.localizedDescription }
                    } label: {
                        Label("Annuler la dernière répartition", systemImage: "arrow.uturn.backward")
                            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }.accessibilityIdentifier("debugBulkUndo")
                }
            } footer: { Text("Remplace uniquement les valeurs de cette période. Les autres périodes sont conservées.") }
        }.navigationTitle("Créer une répartition").navigationBarTitleDisplayMode(.inline)
            .accessibilityIdentifier("debugComposerForm")
            .onAppear {
                guard !initialized else { return }; initialized = true
                standardText = String(format: "%.2f", store.standardTotal); additionalText = String(format: "%.2f", store.additionalTotal)
            }
            .alert("Impossible de répartir", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) { Button("OK") { errorMessage = nil } } message: { Text(errorMessage ?? "") }
    }
    private func field(_ title: String, text: Binding<String>, id: String) -> some View {
        HStack { Text(title); Spacer(); Text(studio.currency.symbol).foregroundStyle(.secondary); TextField("0,00", text: text).keyboardType(.decimalPad).multilineTextAlignment(.trailing).monospacedDigit().accessibilityIdentifier(id) }
    }
    private func icon(_ pattern: RewardsStore.DistributionPattern) -> String {
        switch pattern { case .even: "equal"; case .rising: "chart.line.uptrend.xyaxis"; case .falling: "chart.line.downtrend.xyaxis"; case .peaks: "waveform.path" }
    }
}

private struct DebugValueRow: View {
    let entry: RewardEntry
    let isYear: Bool
    let changed: (Double, Double) -> Void
    @State private var standard: String
    @State private var additional: String
    private enum Field: Hashable { case standard, additional }
    @FocusState private var activeField: Field?

    init(entry: RewardEntry, isYear: Bool, changed: @escaping (Double, Double) -> Void) {
        self.entry = entry; self.isYear = isYear; self.changed = changed
        _standard = State(initialValue: String(format: "%.2f", entry.standard))
        _additional = State(initialValue: String(format: "%.2f", entry.additional))
    }
    var body: some View {
        HStack {
            Text(title).font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
            TextField("0", text: $standard).frame(width: 90).accessibilityLabel("\(title), récompense standard")
                .accessibilityIdentifier("debug-standard-\(entry.id)")
                .focused($activeField, equals: .standard)
            TextField("0", text: $additional).frame(width: 90).accessibilityLabel("\(title), récompense supplémentaire")
                .accessibilityIdentifier("debug-additional-\(entry.id)")
                .focused($activeField, equals: .additional)
        }
        .keyboardType(.decimalPad).multilineTextAlignment(.trailing).monospacedDigit()
        .onChange(of: standard) { _, _ in update() }
        .onChange(of: additional) { _, _ in update() }
        .onChange(of: entry) { _, value in
            guard activeField == nil else { return }
            standard = String(format: "%.2f", value.standard)
            additional = String(format: "%.2f", value.additional)
        }
        .onChange(of: activeField) { _, field in
            guard field == nil else { return }
            standard = String(format: "%.2f", entry.standard)
            additional = String(format: "%.2f", entry.additional)
        }
    }
    private var title: String {
        let components = entry.id.split(separator: "-")
        guard components.count == 3, let month = Int(components[1]), let day = Int(components[2]) else { return entry.id }
        return isYear ? RewardsStore.shortMonthNames[month - 1] : "\(day) \(RewardsStore.shortMonthNames[month - 1])"
    }
    private func update() {
        guard let first = Double(standard.replacingOccurrences(of: ",", with: ".")),
              let second = Double(additional.replacingOccurrences(of: ",", with: ".")),
              first.isFinite, second.isFinite, first >= 0, second >= 0, first <= 1_000_000_000, second <= 1_000_000_000 else { return }
        if RewardEntry.money(first) != entry.standard || RewardEntry.money(second) != entry.additional { changed(first, second) }
    }
}

struct RewardsJSONDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    var data: Data
    init(data: Data = Data()) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        self.data = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}
