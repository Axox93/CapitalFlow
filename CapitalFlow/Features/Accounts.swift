import SwiftUI

struct AccountsView: View {
    @Environment(Store.self) private var store
    @State private var adding = false
    @State private var archives = false
    @State private var revolutImport = false
    var body: some View {
        List {
            Section {
                HStack { Text("Mes comptes"); Spacer(); Text(store.money(store.gross)).bold() }
                Toggle("Afficher les archives", isOn: $archives)
                if BankRuntime.available {
                    NavigationLink("Connecter BoursoBank") { BoursoBankView() }
                    NavigationLink("Connecter Fortuneo") { BoursoBankView(bank: "fortuneo", bankName: "Fortuneo") }
                    NavigationLink("Connecter Hello bank!") { BoursoBankView(bank: "hellobank", bankName: "Hello bank!") }
                }
                Button("Importer un relevé Revolut", systemImage: "doc.badge.plus") { revolutImport = true }
            }
            ForEach(store.ledger.accounts.filter { (store.spaceID == nil || $0.spaceID == store.spaceID) && ($0.archived == archives) }) { a in
                NavigationLink { AccountDetail(id: a.id) } label: { AccountRow(account: a) }
            }
            Section { Button("Ajouter un compte", systemImage: "plus.circle.fill") { adding = true }; NavigationLink("Mise à jour mensuelle") { MonthlyView() } }
        }.navigationTitle("Comptes").sheet(isPresented: $adding) { NavigationStack { AccountEditor() } }
            .sheet(isPresented: $revolutImport) {
                NavigationStack { ImportView(bankAccountID: store.accounts.first { $0.bank.normalized == "revolut" }?.id, bankImportName: "Revolut") }
            }
    }
}
struct AccountRow: View {
    @Environment(Store.self) private var store
    var account: Account
    var body: some View { HStack(spacing: 12) { Image(systemName: account.symbol).font(.title2).foregroundStyle(Theme.color(account.color)).frame(width: 36); VStack(alignment: .leading, spacing: 5) { Text(account.name).font(.headline); Text(account.bank.isEmpty ? account.type.rawValue : account.bank).font(.caption).foregroundStyle(.secondary) }; Spacer(); Text(store.money(store.ledger.balance(account.id))).font(.subheadline.bold()).monospacedDigit() }.padding(.vertical, 8) }
}
struct AccountEditor: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    var existing: Account?
    @State private var name = ""
    @State private var bank = ""
    @State private var type: AccountType = .current
    @State private var opening = ""
    @State private var date = Date()
    @State private var included = true
    @State private var color = "emerald"
    @State private var symbol = "creditcard.fill"
    @State private var space: UUID?
    @State private var goal: UUID?
    var body: some View {
        Form {
            Section("Compte") { TextField("Nom du compte", text: $name); TextField("Banque ou établissement", text: $bank); Picker("Type", selection: $type) { ForEach(AccountType.allCases) { Text($0.rawValue).tag($0) } }.onChange(of: type) { _, value in symbol = value.symbol }; if existing == nil { AmountField(title: "Solde initial en euros", text: $opening) }; DatePicker("Date de création", selection: $date, in: ...Date(), displayedComponents: .date); Toggle("Inclure dans le patrimoine", isOn: $included) }
            Section("Personnalisation") {
                Picker("Espace", selection: $space) { ForEach(store.ledger.spaces) { Text($0.name).tag(Optional($0.id)) } }
                Picker("Couleur", selection: $color) { Text("Émeraude").tag("emerald"); Text("Bleu").tag("blue"); Text("Orange").tag("orange"); Text("Violet").tag("purple") }
                Picker("Icône", selection: $symbol) { ForEach(["creditcard.fill", "leaf.fill", "chart.bar.fill", "eurosign.circle.fill", "bitcoinsign.circle.fill", "house.fill", "banknote.fill"], id: \.self) { Label($0, systemImage: $0).tag($0) } }
                Picker("Objectif facultatif", selection: $goal) { Text("Aucun").tag(UUID?.none); ForEach(store.ledger.goals) { Text($0.name).tag(Optional($0.id)) } }
            }
        }.navigationTitle(existing == nil ? "Nouveau compte" : "Modifier le compte").toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) { Button("Enregistrer") { save() }.disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || space == nil || (existing == nil && Money.parse(opening) == nil)) }
        }.onAppear { space = existing?.spaceID ?? store.spaceID ?? store.ledger.spaces.first?.id; if let a = existing { name = a.name; bank = a.bank; type = a.type; date = a.created; included = a.included; color = a.color; symbol = a.symbol; goal = store.ledger.goals.first { $0.accountIDs.contains(a.id) }?.id } }
    }
    private func save() {
        guard let space else { return }
        var a = existing ?? Account(name: name, spaceID: space)
        a.name = name; a.bank = bank; a.type = type; a.created = date; a.included = included; a.color = color; a.symbol = symbol; a.spaceID = space
        store.upsert(a, opening: Money.parse(opening))
        if store.error == nil {
            store.update { data in
                for i in data.goals.indices {
                    data.goals[i].accountIDs.removeAll { $0 == a.id }
                    if data.goals[i].id == goal { data.goals[i].accountIDs.append(a.id) }
                }
            }
            if store.error == nil { dismiss() }
        }
    }
}
struct AccountDetail: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    var id: UUID
    @State private var edit = false
    @State private var deleting = false
    var body: some View {
        if let a = store.ledger.accounts.first(where: { $0.id == id }) {
            List {
                Section { AccountRow(account: a); Text(a.type.rawValue); Toggle("Archivé", isOn: Binding(get: { a.archived }, set: { value in var copy = a; copy.archived = value; store.upsert(copy) })) }
                Section("Évolution") {
                    HistoryChart(points: store.ledger.balances.filter { $0.accountID == id }.sorted { $0.month < $1.month }.map { ($0.month, $0.cents) })
                    let current = store.ledger.balance(id), old = store.ledger.balance(id, at: Date().addingMonths(-1))
                    LabeledContent("Variation mensuelle", value: store.money(current - old))
                    LabeledContent("Variation relative", value: store.hidden ? "•• %" : Money.percent(current - old, over: old))
                    let snapshot = store.ledger.balances.first { $0.accountID == id && $0.month.month == Date().month }
                    LabeledContent("Performance hors apports/retraits", value: store.money(current - old - (snapshot?.contribution ?? 0) + (snapshot?.withdrawal ?? 0)))
                }
                Section("Historique des soldes") { ForEach(store.ledger.balances.filter { $0.accountID == id }.sorted { $0.month > $1.month }) { b in VStack(alignment: .leading) { HStack { Text(b.month.monthLabel); Spacer(); Text(store.money(b.cents)).bold() }; Text("Versements : \(store.money(b.contribution)) · Retraits : \(store.money(b.withdrawal))").font(.caption).foregroundStyle(.secondary) } } }
                Section("Transactions") { ForEach(store.ledger.entries.filter { $0.accountID == id }.sorted { $0.date > $1.date }) { TransactionRow(entry: $0) } }
                Button("Modifier") { edit = true }
                Button("Supprimer le compte et son historique", role: .destructive) { deleting = true }
            }.navigationTitle(a.name).iPhoneBackNavigation().sheet(isPresented: $edit) { NavigationStack { AccountEditor(existing: a) } }.confirmationDialog("Suppression définitive du compte, des soldes et de ses transactions ?", isPresented: $deleting, titleVisibility: .visible) { Button("Supprimer", role: .destructive) { store.deleteAccount(id); if store.error == nil { dismiss() } } }
        }
    }
}
struct MonthlyView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var month = Date().month
    @State private var amounts: [UUID: String] = [:]
    @State private var contributions: [UUID: String] = [:]
    @State private var withdrawals: [UUID: String] = [:]
    @State private var saved = false
    private var valid: Bool { store.accounts.allSatisfy { Money.parse(amounts[$0.id] ?? "") != nil && (Money.parse(contributions[$0.id] ?? "0") ?? -1) >= 0 && (Money.parse(withdrawals[$0.id] ?? "0") ?? -1) >= 0 } }
    private var delta: Int64 { store.accounts.reduce(0) { $0 + (Money.parse(amounts[$1.id] ?? "") ?? 0) - store.ledger.balance($1.id, at: month.addingMonths(-1)) } }
    var body: some View {
        Form {
            MonthPicker(month: $month)
            Section { Text("Les soldes sont des photographies de fin de mois. Les transactions ne les modifient pas automatiquement. Les versements et retraits servent à isoler la performance ; les virements internes doivent s’équilibrer entre comptes.").font(.caption).foregroundStyle(.secondary) }
            ForEach(store.accounts) { a in
                Section(a.name) {
                    let old = store.ledger.balance(a.id, at: month.addingMonths(-1))
                    LabeledContent("Ancien solde", value: store.money(old))
                    AmountField(title: "Nouveau solde (€)", text: binding($amounts, a.id))
                    AmountField(title: "Versements (€)", text: binding($contributions, a.id))
                    AmountField(title: "Retraits (€)", text: binding($withdrawals, a.id))
                    let difference = (Money.parse(amounts[a.id] ?? "") ?? old) - old
                    LabeledContent("Évolution", value: "\(store.money(difference)) · \(store.hidden ? "••" : Money.percent(difference, over: old))")
                }
            }
            Section("Évolution globale des comptes affichés") { Text(store.money(delta)).font(.title2.bold()).foregroundStyle(Theme.green) }
            Button("Enregistrer la mise à jour") {
                store.saveBalances(store.accounts.map { Balance(accountID: $0.id, month: month.month, cents: Money.parse(amounts[$0.id] ?? "") ?? 0, contribution: Money.parse(contributions[$0.id] ?? "0") ?? 0, withdrawal: Money.parse(withdrawals[$0.id] ?? "0") ?? 0) }); saved = store.error == nil
            }.disabled(!valid || store.accounts.isEmpty || month.month > Date().month)
        }.navigationTitle("Mise à jour mensuelle").navigationBarTitleDisplayMode(.inline).iPhoneBackNavigation().onAppear { load() }.onChange(of: month) { _, _ in load() }.alert("Soldes enregistrés", isPresented: $saved) { Button("Terminer") { dismiss() } } message: { Text("Les autres mois ont été conservés.") }
    }
    private func binding(_ values: Binding<[UUID: String]>, _ id: UUID) -> Binding<String> { Binding(get: { values.wrappedValue[id] ?? "" }, set: { values.wrappedValue[id] = $0 }) }
    private func load() {
        for a in store.accounts {
            let existing = store.ledger.balances.first { $0.accountID == a.id && $0.month.month == month.month }
            amounts[a.id] = Money.input(existing?.cents ?? store.ledger.balance(a.id, at: month))
            contributions[a.id] = Money.input(existing?.contribution ?? 0); withdrawals[a.id] = Money.input(existing?.withdrawal ?? 0)
        }
    }
}
