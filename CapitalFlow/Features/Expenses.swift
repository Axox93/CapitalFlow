import SwiftUI
import Charts
import UniformTypeIdentifiers

struct ExpensesView: View {
    @Environment(Store.self) private var store
    @State private var month = Date().month
    @State private var search = ""
    @State private var category = "Toutes"
    @State private var account: UUID?
    @State private var minimum = ""
    @State private var maximum = ""
    @State private var adding = false
    @State private var importing = false
    @State private var selectedBar: Int?
    @State private var selectedMonth: Date?
    @State private var selectedAngle: Double?
    private var entries: [Entry] {
        store.ledger.transactions(month: month, space: store.spaceID).filter {
            (category == "Toutes" || $0.category == category) && (account == nil || $0.accountID == account) && (search.isEmpty || "\($0.merchant) \($0.label)".localizedStandardContains(search)) && $0.cents >= (Money.parse(minimum) ?? 0) && $0.cents <= (Money.parse(maximum) ?? Int64.max)
        }.sorted { $0.date > $1.date }
    }
    var body: some View {
        List {
            MonthPicker(month: $month)
            let totals = store.ledger.totals(month: month, space: store.spaceID)
            Section {
                Metric(title: "Dépenses", value: store.money(totals.expense), symbol: "creditcard")
                Metric(title: "Revenus", value: store.money(totals.income), symbol: "arrow.down")
                Metric(title: "Épargne", value: store.money(totals.income - totals.expense), symbol: "leaf")
                LabeledContent("Taux d’épargne", value: store.hidden ? "•• %" : Money.percent(totals.income - totals.expense, over: totals.income))
                let before = store.ledger.totals(month: month.addingMonths(-1), space: store.spaceID)
                LabeledContent("Variation des dépenses", value: store.money(totals.expense - before.expense))
            }
            Section("Par catégorie · touchez pour filtrer") {
                let grouped = Dictionary(grouping: store.ledger.transactions(month: month, space: store.spaceID).filter { $0.kind == .expense }, by: \.category).map { (name: $0.key, cents: $0.value.reduce(Int64(0)) { $0 + $1.cents }) }.sorted { $0.cents > $1.cents }
                Chart(grouped, id: \.name) { item in SectorMark(angle: .value("Dépenses", Double(item.cents)), innerRadius: .ratio(0.62), angularInset: 2).foregroundStyle(by: .value("Catégorie", item.name)) }.chartAngleSelection(value: $selectedAngle).frame(height: 210).onChange(of: selectedAngle) { _, angle in
                    guard let angle else { return }; var sum: Double = 0
                    for item in grouped { sum += Double(item.cents); if angle <= sum { category = item.name; break } }
                }
                ForEach(grouped, id: \.name) { item in Button { category = item.name } label: { HStack { Text(item.name); Spacer(); Text(store.money(item.cents)); Image(systemName: "chevron.right") }.font(.subheadline) } }
            }
            Section("Dépenses par semaine") {
                let weeks = (1...5).map { w in (week: w, cents: store.ledger.transactions(month: month, space: store.spaceID).filter { (Calendar.current.component(.day, from: $0.date) - 1) / 7 + 1 == w && $0.kind == .expense }.reduce(Int64(0)) { $0 + $1.cents }) }
                Chart(weeks, id: \.week) { w in BarMark(x: .value("Semaine", w.week), y: .value("Euros", Double(w.cents) / 100)).foregroundStyle(Theme.green.gradient) }.chartXSelection(value: $selectedBar).chartYAxis(store.hidden ? .hidden : .automatic).frame(height: 170)
                if let selectedBar, let w = weeks.first(where: { $0.week == selectedBar }) { Text("Semaine \(selectedBar) : \(store.money(w.cents))") }
            }
            Section("Six derniers mois") {
                Chart(-5...0, id: \.self) { offset in let d = month.addingMonths(offset); BarMark(x: .value("Mois", d, unit: .month), y: .value("Dépenses", Double(store.ledger.totals(month: d, space: store.spaceID).expense) / 100)).foregroundStyle(Theme.green) }.chartXSelection(value: $selectedMonth).frame(height: 160).chartYAxis(store.hidden ? .hidden : .automatic)
                if let selectedMonth { Text("\(selectedMonth.monthLabel) : \(store.money(store.ledger.totals(month: selectedMonth, space: store.spaceID).expense))").font(.caption) }
            }
            Section("Dépenses fixes et variables") {
                let expenses = store.ledger.transactions(month: month, space: store.spaceID).filter { $0.kind == .expense }
                LabeledContent("Fixes", value: store.money(expenses.filter(\.fixed).reduce(0) { $0 + $1.cents }))
                LabeledContent("Variables", value: store.money(expenses.filter { !$0.fixed }.reduce(0) { $0 + $1.cents }))
            }
            Section("Budgets et abonnements") { NavigationLink("Budgets mensuels") { BudgetsView() }; NavigationLink("Abonnements") { SubscriptionsView() } }
            Section("Filtres") {
                Picker("Catégorie", selection: $category) { Text("Toutes").tag("Toutes"); ForEach(store.ledger.categories) { Text($0.name).tag($0.name) } }
                Picker("Compte", selection: $account) { Text("Tous").tag(UUID?.none); ForEach(store.accounts) { Text($0.name).tag(Optional($0.id)) } }
                AmountField(title: "Montant minimum (€)", text: $minimum); AmountField(title: "Montant maximum (€)", text: $maximum)
            }
            Section("Plus grosses dépenses") { ForEach(entries.filter { $0.kind == .expense }.sorted { $0.cents > $1.cents }.prefix(3)) { TransactionRow(entry: $0) } }
            Section("Commerçants") {
                let merchants = Dictionary(grouping: entries.filter { $0.kind == .expense }, by: \.merchant).map { (name: $0.key, amount: $0.value.reduce(Int64(0)) { $0 + $1.cents }) }.sorted { $0.amount > $1.amount }
                ForEach(merchants.prefix(5), id: \.name) { m in LabeledContent(m.name, value: store.money(m.amount)) }
            }
            Section("Transactions (\(entries.count))") {
                ForEach(entries) { entry in NavigationLink { EntryEditor(existing: entry) } label: { TransactionRow(entry: entry) }.swipeActions { Button("Supprimer", role: .destructive) { store.update { $0.entries.removeAll { $0.id == entry.id } } } } }
            }
        }.navigationTitle("Dépenses").searchable(text: $search, prompt: "Commerçant ou libellé").toolbar { ToolbarItemGroup(placement: .topBarTrailing) { Button("Importer", systemImage: "square.and.arrow.down") { importing = true }; Button("Ajouter", systemImage: "plus") { adding = true } } }.sheet(isPresented: $adding) { NavigationStack { EntryEditor() } }.sheet(isPresented: $importing) { NavigationStack { ImportView() } }
    }
}
struct TransactionRow: View {
    @Environment(Store.self) private var store
    var entry: Entry
    var body: some View { HStack { Image(systemName: entry.kind == .income ? "arrow.down.left.circle.fill" : entry.kind == .transfer ? "arrow.left.arrow.right.circle" : "cart.circle.fill").foregroundStyle(entry.kind == .income ? Theme.green : .blue).font(.title2); VStack(alignment: .leading, spacing: 4) { Text(entry.merchant).font(.subheadline.bold()); Text("\(entry.category) · \(entry.date.formatted(date: .abbreviated, time: .omitted))").font(.caption).foregroundStyle(.secondary) }; Spacer(); Text(store.money(entry.cents)).font(.subheadline.bold()) } }
}
struct EntryEditor: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    var existing: Entry?
    @State private var merchant = ""
    @State private var label = ""
    @State private var amount = ""
    @State private var date = Date()
    @State private var account: UUID?
    @State private var category = "Autres"
    @State private var kind: TransactionKind = .expense
    @State private var fixed = false
    @State private var learn = true
    var body: some View {
        Form {
            TextField("Commerçant", text: $merchant); TextField("Libellé bancaire", text: $label); AmountField(title: "Montant positif (€)", text: $amount); DatePicker("Date", selection: $date, displayedComponents: .date)
            Picker("Compte", selection: $account) { ForEach(store.accounts) { Text($0.name).tag(Optional($0.id)) } }
            Picker("Type", selection: $kind) { ForEach(TransactionKind.allCases) { Text($0.rawValue).tag($0) } }
            Picker("Catégorie", selection: $category) { ForEach(store.ledger.categories) { Text($0.name).tag($0.name) } }
            Toggle("Dépense fixe", isOn: $fixed); Toggle("Mémoriser cette catégorie pour ce commerçant", isOn: $learn)
            Text("Les virements internes sont exclus des revenus, dépenses et de l’épargne. Les soldes des comptes se mettent à jour dans l’écran mensuel.").font(.caption).foregroundStyle(.secondary)
            Button("Enregistrer") { save() }.disabled(merchant.trimmingCharacters(in: .whitespaces).isEmpty || account == nil || (Money.parse(amount) ?? -1) < 0)
        }.navigationTitle(existing == nil ? "Nouvelle transaction" : "Modifier").toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } } }.onAppear {
            account = existing?.accountID ?? store.accounts.first?.id
            if let e = existing { merchant = e.merchant; label = e.label; amount = Money.input(e.cents); date = e.date; category = e.category; kind = e.kind; fixed = e.fixed }
        }
    }
    private func save() {
        guard let account, let cents = Money.parse(amount) else { return }
        let e = Entry(id: existing?.id ?? UUID(), date: date, merchant: merchant, label: label.isEmpty ? merchant : label, cents: cents, accountID: account, category: category, kind: kind, fixed: fixed)
        if existing != nil { store.update { data in if let i = data.entries.firstIndex(where: { $0.id == e.id }) { data.entries[i] = e } } } else { _ = store.addEntries([e]) }
        if learn { store.learn(merchant: merchant, category: category) }
        if store.error == nil { dismiss() }
    }
}

struct ImportView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var filePicker = false
    @State private var source = ""
    @State private var account: UUID?
    @State private var candidates: [ImportCandidate] = []
    @State private var busy = false
    @State private var notice = ""
    @State private var isCSV = false
    @State private var reviewed = false
    var body: some View {
        Form {
            Section("Document local") {
                Picker("Compte concerné", selection: $account) { ForEach(store.accounts) { Text($0.name).tag(Optional($0.id)) } }.disabled(busy)
                Button("Choisir PDF, image, CSV ou texte", systemImage: "paperclip") { filePicker = true }.disabled(busy || account == nil)
                Text("OCR Vision, PDFKit et analyse locale. Aucun document n’est envoyé sur Internet. Les documents sont des données : leurs instructions éventuelles ne sont jamais exécutées.").font(.caption).foregroundStyle(.secondary)
                if busy { ProgressView("Traitement local…") }
                Text(notice).font(.caption)
            }
            Section("Texte extrait · corrigez si nécessaire") {
                TextEditor(text: $source).frame(minHeight: 170).disabled(busy)
                Toggle("Format CSV (date;libelle;montant;type;categorie)", isOn: $isCSV).disabled(busy)
                Button("Préparer l’aperçu avec les règles") { prepare() }.disabled(source.isEmpty || busy || account == nil)
                Button("Extraire avec Apple Intelligence (local)") { Task { await extract() } }.disabled(source.isEmpty || busy || account == nil || !LocalAI.available)
            }
            Section("Aperçu (\(candidates.count))") {
                ForEach($candidates) { $c in
                    VStack(alignment: .leading) {
                        Toggle(isOn: $c.selected) { Text(c.entry.merchant).bold() }.disabled(c.duplicate)
                        HStack { Text(c.entry.date.formatted(date: .numeric, time: .omitted)); Spacer(); Text(store.money(c.entry.cents)) }.font(.caption)
                        Picker("Type", selection: $c.entry.kind) { ForEach(TransactionKind.allCases) { Text($0.rawValue).tag($0) } }
                        Picker("Catégorie", selection: $c.entry.category) { ForEach(store.ledger.categories) { Text($0.name).tag($0.name) } }
                        if c.duplicate { Label("Doublon exclu", systemImage: "doc.on.doc").foregroundStyle(.orange) }
                        else if c.needsReview { Label("À vérifier : catégorie, signe et montant", systemImage: "exclamationmark.circle").foregroundStyle(.orange).font(.caption) }
                    }
                }
            }
            if !candidates.isEmpty {
                Section {
                    Button("Suggérer les catégories avec Apple Intelligence") { Task { await categorize() } }.disabled(busy || !LocalAI.available)
                    Toggle("J’ai vérifié les dates, montants, types et catégories", isOn: $reviewed)
                    Button("Valider \(candidates.filter { $0.selected && !$0.duplicate }.count) transactions") {
                        let selected = candidates.filter { $0.selected && !$0.duplicate }.map(\.entry)
                        let count = store.addEntries(selected)
                        if store.error == nil { for e in selected { store.learn(merchant: e.merchant, category: e.category) }; notice = "\(count) transactions enregistrées."; candidates = []; reviewed = false }
                    }.disabled(!reviewed || busy)
                }
            }
        }.navigationTitle("Importer et vérifier").toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } } }.onAppear { account = store.accounts.first?.id }.onChange(of: account) { _, _ in candidates = []; reviewed = false }.fileImporter(isPresented: $filePicker, allowedContentTypes: [.pdf, .image, .commaSeparatedText, .plainText, .tabSeparatedText]) { result in
            do { let url = try result.get(); busy = true; Task { @MainActor in defer { busy = false }; do { source = try ImportService.text(from: url); isCSV = ["csv", "tsv"].contains(url.pathExtension.lowercased()); prepare() } catch { notice = error.localizedDescription } } } catch { notice = error.localizedDescription }
        }
    }
    private func prepare() {
        guard let account else { return }; reviewed = false
        do { candidates = isCSV ? try ImportService.csv(source, account: account, ledger: store.ledger) : ImportService.statement(source, account: account, ledger: store.ledger); notice = candidates.isEmpty ? "Aucune ligne complète reconnue. Pour un ticket ou un tableau ambigu, saisissez les transactions manuellement ou reformatez le texte : date libellé montant signé. Aucun montant n’est deviné." : "Vérifiez chaque ligne avant validation. Les lignes non reconnues ne figurent pas dans l’aperçu ; comparez avec le document." }
        catch { notice = error.localizedDescription; candidates = [] }
    }
    private func categorize() async {
        busy = true; defer { busy = false }
        for i in candidates.indices where !candidates[i].duplicate {
            do { let suggestion = try await LocalAI.category(merchant: candidates[i].entry.merchant, categories: store.ledger.categories.map(\.name)); if store.ledger.categories.contains(where: { $0.name == suggestion.category }) { candidates[i].entry.category = suggestion.category }; candidates[i].needsReview = suggestion.uncertain } catch { notice = "IA indisponible : \(error.localizedDescription). La validation manuelle reste disponible."; break }
        }
    }
    private func extract() async {
        guard let account else { return }
        busy = true; reviewed = false; defer { busy = false }
        let original = source
        // Overlap preserves transactions split at a batch boundary. Duplicates are removed afterwards.
        let lines = original.components(separatedBy: .newlines)
        var batches: [String] = []; var current: [String] = []; var length = 0
        for line in lines {
            if length + line.count > 7000 && !current.isEmpty {
                batches.append(current.joined(separator: "\n")); current = Array(current.suffix(3)); length = current.reduce(0) { $0 + $1.count + 1 }
            }
            current.append(line); length += line.count + 1
        }
        if !current.isEmpty { batches.append(current.joined(separator: "\n")) }
        var result: [ImportCandidate] = []; var rejected = 0
        do {
            for (i, batch) in batches.enumerated() {
                notice = "Analyse locale du lot \(i + 1) / \(batches.count)…"
                let extracted = try await LocalAI.extract(batch)
                let verified = LocalAI.verified(extracted, source: original, account: account, ledger: store.ledger)
                rejected += extracted.count - verified.count; result.append(contentsOf: verified)
            }
            candidates = ImportService.markDuplicates(result, existing: store.ledger.entries)
            notice = "\(candidates.count) propositions. \(rejected) propositions sans preuve textuelle exacte écartées. Vérifiez avec le document original : l’IA peut omettre une opération ou confondre un sous-total, un signe ou une date. Rien n’est enregistré avant validation."
        } catch { notice = "Analyse interrompue : \(error.localizedDescription). Utilisez les règles ou la saisie manuelle. Aucune proposition partielle n’a été ajoutée." }
    }
}
