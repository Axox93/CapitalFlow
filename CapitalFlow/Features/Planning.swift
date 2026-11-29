import SwiftUI
import Charts

struct GoalsView: View {
    @Environment(Store.self) private var store
    @State private var edit: Goal?
    @State private var adding = false
    var body: some View {
        Canvas {
            if store.ledger.goals.isEmpty { ContentUnavailableView("Vos projets commencent ici", systemImage: "target", description: Text("Associez vos comptes à un objectif, sans ajouter leurs soldes une seconde fois au patrimoine.")) }
            ForEach(store.ledger.goals) { goal in
                Card {
                    let saved = store.ledger.goalSaved(goal)
                    HStack { Image(systemName: goal.symbol).font(.title2).foregroundStyle(Theme.green); VStack(alignment: .leading) { Text(goal.name).font(.headline); Text("\(store.money(saved)) / \(store.money(goal.target))").font(.caption).foregroundStyle(.secondary) }; Spacer(); Button("Modifier", systemImage: "pencil") { edit = goal }.labelStyle(.iconOnly) }
                    ProgressView(value: min(Double(max(0, saved)), Double(goal.target)), total: Double(max(1, goal.target))).tint(Theme.green)
                    LabeledContent("Reste à épargner", value: store.money(max(0, goal.target - saved))).font(.subheadline)
                    let months = max(1, Calendar.current.dateComponents([.month], from: Date(), to: goal.deadline).month ?? 1)
                    LabeledContent("Épargne mensuelle nécessaire", value: store.money(max(0, goal.target - saved) / Int64(months))).font(.caption)
                    Text("Échéance cible : \(goal.deadline.formatted(date: .abbreviated, time: .omitted))").font(.caption).foregroundStyle(.secondary)
                    let contributions = store.ledger.balances.filter { goal.accountIDs.contains($0.accountID) && $0.month.month == Date().month }.reduce(Int64(0)) { $0 + $1.contribution - $1.withdrawal }
                    if saved >= goal.target { Text("Objectif atteint").foregroundStyle(Theme.green) }
                    else if contributions > 0 { let needed = (goal.target - saved + contributions - 1) / contributions; Text("Au rythme du mois : \(Date().addingMonths(Int(min(needed, 1200))).monthLabel)").font(.caption) }
                }
            }
            Button("Créer un objectif", systemImage: "plus") { adding = true }.buttonStyle(.borderedProminent)
            Card { SimulatorView() }
        }.navigationTitle("Objectifs").sheet(isPresented: $adding) { NavigationStack { GoalEditor() } }.sheet(item: $edit) { goal in NavigationStack { GoalEditor(existing: goal) } }
    }
}
struct GoalEditor: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    var existing: Goal?
    @State private var name = ""
    @State private var target = ""
    @State private var deadline = Date().addingMonths(12)
    @State private var ids: Set<UUID> = []
    @State private var symbol = "target"
    var body: some View {
        Form {
            TextField("Nom de l’objectif", text: $name); AmountField(title: "Montant cible (€)", text: $target); DatePicker("Date cible", selection: $deadline, in: Date()..., displayedComponents: .date)
            Picker("Icône", selection: $symbol) { ForEach(["target", "house.fill", "car.fill", "airplane", "checkmark.shield.fill", "chart.bar.fill"], id: \.self) { Label($0, systemImage: $0).tag($0) } }
            Section("Comptes associés") { ForEach(store.ledger.accounts) { a in Toggle(a.name, isOn: Binding(get: { ids.contains(a.id) }, set: { if $0 { ids.insert(a.id) } else { ids.remove(a.id) } })) }; Text("Un compte partagé par plusieurs objectifs représente la même réserve : les objectifs ne s’ajoutent pas au patrimoine.").font(.caption) }
            Button("Enregistrer") {
                guard let cents = Money.parse(target) else { return }
                let goal = Goal(id: existing?.id ?? UUID(), name: name, target: cents, deadline: deadline, accountIDs: Array(ids), symbol: symbol)
                if store.update({ data in if let i = data.goals.firstIndex(where: { $0.id == goal.id }) { data.goals[i] = goal } else { data.goals.append(goal) } }) { dismiss() }
            }.disabled(name.isEmpty || (Money.parse(target) ?? 0) <= 0)
            if let existing { Button("Supprimer", role: .destructive) { if store.update({ $0.goals.removeAll { $0.id == existing.id } }) { dismiss() } } }
        }.navigationTitle("Objectif").toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } } }.onAppear { if let g = existing { name = g.name; target = Money.input(g.target); deadline = g.deadline; ids = Set(g.accountIDs); symbol = g.symbol } }
    }
}
struct SimulatorView: View {
    @Environment(Store.self) private var store
    @State private var initial = "34000"
    @State private var monthly = "500"
    @State private var rate = 6.0
    @State private var years = 20
    @State private var selection: Int?
    private var points: [Finance.Point] { Finance.projection(initial: max(0, Money.parse(initial) ?? 0), monthly: max(0, Money.parse(monthly) ?? 0), annual: Decimal(rate), years: years) }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Simulateur de projection", systemImage: "chart.line.uptrend.xyaxis").font(.headline)
            AmountField(title: "Capital initial (€)", text: $initial).textFieldStyle(.roundedBorder)
            AmountField(title: "Épargne mensuelle (€)", text: $monthly).textFieldStyle(.roundedBorder)
            Text("Rendement annuel hypothétique : \(rate.formatted(.number.precision(.fractionLength(1)))) %").font(.subheadline)
            Slider(value: $rate, in: -10...15, step: 0.5)
            Stepper("Durée : \(years) ans", value: $years, in: 1...50)
            if let last = points.last {
                Text("Capital futur estimé").font(.subheadline).foregroundStyle(.secondary)
                Text(store.money(last.capital)).font(.largeTitle.bold()).foregroundStyle(Theme.green).minimumScaleFactor(0.6)
                LabeledContent("Versements", value: store.money(last.contributed)); LabeledContent("Gains potentiels", value: store.money(last.capital - last.contributed))
            }
            Chart {
                ForEach([-2.0, 0, 2.0], id: \.self) { delta in
                    ForEach(Finance.projection(initial: max(0, Money.parse(initial) ?? 0), monthly: max(0, Money.parse(monthly) ?? 0), annual: Decimal(rate + delta), years: years)) { p in
                        LineMark(x: .value("Année", p.id), y: .value("Capital", Double(p.capital) / 100)).foregroundStyle(by: .value("Rendement", "\((rate + delta).formatted()) %"))
                    }
                }
            }.chartXSelection(value: $selection).chartYAxis(store.hidden ? .hidden : .automatic).frame(height: 220)
            if let selection, let p = points.first(where: { $0.id == selection }) { Text("Année \(selection) : \(store.money(p.capital))").font(.caption.bold()) }
            Text("Simulation à taux nominal annuel, capitalisation mensuelle et versements en fin de mois. Hors frais, fiscalité et inflation. Les rendements ne sont pas garantis.").font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct BudgetsView: View {
    @Environment(Store.self) private var store
    @State private var category = "Global"
    @State private var amount = ""
    @State private var month = Date().month
    var body: some View {
        List {
            MonthPicker(month: $month)
            ForEach(store.ledger.budgets.filter { store.spaceID == nil || $0.spaceID == store.spaceID }) { b in
                let spent = store.ledger.transactions(month: month, space: b.spaceID).filter { (b.category == "Global" || $0.category == b.category) }.reduce(Int64(0)) { $0 + ($1.kind == .expense ? $1.cents : $1.kind == .refund ? -$1.cents : 0) }
                VStack(alignment: .leading, spacing: 8) { Text(b.category).bold(); ProgressView(value: Double(min(max(0, spent), b.cents)), total: Double(max(1, b.cents))).tint(spent > b.cents ? .red : Theme.green); Text("\(store.money(spent)) / \(store.money(b.cents)) · Reste \(store.money(b.cents - spent))").font(.caption) }.swipeActions { Button("Supprimer", role: .destructive) { store.update { $0.budgets.removeAll { $0.id == b.id } } } }
            }
            Section("Créer ou modifier un budget") {
                Picker("Catégorie", selection: $category) { Text("Global").tag("Global"); ForEach(store.ledger.categories) { Text($0.name).tag($0.name) } }
                AmountField(title: "Limite mensuelle (€)", text: $amount)
                Text("Le budget est associé à l’espace sélectionné, ou au premier espace si la vue globale est active.").font(.caption)
                Button("Enregistrer") {
                    guard let cents = Money.parse(amount), let space = store.spaceID ?? store.ledger.spaces.first?.id else { return }
                    store.update { data in if let i = data.budgets.firstIndex(where: { $0.category == category && $0.spaceID == space }) { data.budgets[i].cents = cents } else { data.budgets.append(Budget(category: category, cents: cents, spaceID: space)) } }; amount = ""
                }.disabled((Money.parse(amount) ?? 0) <= 0)
            }
            Button("Activer et vérifier les alertes de budget") { Task { do { try await Notifications.authorize(); await Notifications.checkBudgets(store.ledger) } catch { store.error = error.localizedDescription } } }
        }.navigationTitle("Budgets").iPhoneBackNavigation()
    }
}
struct SubscriptionsView: View {
    @Environment(Store.self) private var store
    @State private var name = ""
    @State private var amount = ""
    @State private var frequency = 1
    @State private var next = Date()
    @State private var message = ""
    var body: some View {
        List {
            ForEach(store.ledger.subscriptions.filter { store.spaceID == nil || $0.spaceID == store.spaceID }) { s in
                VStack(alignment: .leading, spacing: 6) {
                    Text(s.name).font(.headline)
                    Text("\(store.money(s.cents)) tous les \(s.intervalMonths) mois · \(store.money(s.cents * 12 / Int64(s.intervalMonths))) / an").font(.subheadline)
                    Text("Prochain prélèvement estimé : \(s.next.formatted(date: .abbreviated, time: .omitted))").font(.caption)
                    if s.priceHistory.count > 1, let first = s.priceHistory.first { Text("Évolution du prix : \(store.money(s.cents - first))").font(.caption) }
                    Button("Reporter à l’échéance suivante") { store.update { data in if let i = data.subscriptions.firstIndex(where: { $0.id == s.id }) { data.subscriptions[i].next = s.next.addingMonths(s.intervalMonths) } } }
                }.swipeActions { Button("Supprimer", role: .destructive) { store.update { $0.subscriptions.removeAll { $0.id == s.id } } } }
            }
            Section("Détection locale") { Button("Rechercher les paiements récurrents") { detect() }; Text(message).font(.caption); Text("Deux paiements au même commerçant, espacés de 25 à 35 jours et de montants proches sont proposés comme abonnements. Vérifiez les résultats.").font(.caption).foregroundStyle(.secondary) }
            Section("Ajouter ou actualiser par nom") {
                TextField("Nom", text: $name); AmountField(title: "Montant par paiement (€)", text: $amount); Picker("Fréquence", selection: $frequency) { Text("Mensuelle").tag(1); Text("Trimestrielle").tag(3); Text("Annuelle").tag(12) }; DatePicker("Prochain paiement", selection: $next, displayedComponents: .date)
                Button("Enregistrer") {
                    guard let cents = Money.parse(amount), let space = store.spaceID ?? store.ledger.spaces.first?.id else { return }
                    store.update { data in if let i = data.subscriptions.firstIndex(where: { $0.name.normalized == name.normalized && $0.spaceID == space }) { data.subscriptions[i].cents = cents; data.subscriptions[i].priceHistory.append(cents); data.subscriptions[i].intervalMonths = frequency; data.subscriptions[i].next = next } else { data.subscriptions.append(Subscription(name: name, cents: cents, intervalMonths: frequency, next: next, spaceID: space, priceHistory: [cents])) } }; name = ""; amount = ""
                }.disabled(name.isEmpty || (Money.parse(amount) ?? 0) <= 0)
            }
        }.navigationTitle("Abonnements").iPhoneBackNavigation()
    }
    private func detect() {
        let grouped = Dictionary(grouping: store.ledger.entries.filter { $0.kind == .expense }, by: { "\($0.accountID)|\($0.merchant.normalized)" })
        var found: [Subscription] = []
        for values in grouped.values {
            let sorted = values.sorted { $0.date < $1.date }; guard sorted.count >= 2, let last = sorted.last, let a = store.ledger.accounts.first(where: { $0.id == last.accountID }), store.spaceID == nil || store.spaceID == a.spaceID else { continue }
            let previous = sorted[sorted.count - 2]
            let days = Calendar.current.dateComponents([.day], from: previous.date, to: last.date).day ?? 0
            if (25...35).contains(days), abs(last.cents - previous.cents) <= max(100, previous.cents / 10), !store.ledger.subscriptions.contains(where: { $0.name.normalized == last.merchant.normalized && $0.spaceID == a.spaceID }) {
                found.append(Subscription(name: last.merchant, cents: last.cents, next: last.date.addingMonths(1), spaceID: a.spaceID, priceHistory: sorted.map(\.cents)))
            }
        }
        store.update { $0.subscriptions.append(contentsOf: found) }; message = "\(found.count) abonnements détectés ajoutés. Vous pouvez supprimer les faux positifs."
    }
}
struct DebtsView: View {
    @Environment(Store.self) private var store
    @State private var name = ""
    @State private var initial = ""
    @State private var monthly = ""
    @State private var end = Date().addingMonths(60)
    @State private var payments: [UUID: String] = [:]
    var body: some View {
        List {
            ForEach(store.ledger.debts.filter { store.spaceID == nil || $0.spaceID == store.spaceID }) { debt in
                Section(debt.name) {
                    LabeledContent("Montant initial", value: store.money(debt.initial)); LabeledContent("Capital restant dû", value: store.money(debt.remaining)); LabeledContent("Mensualité", value: store.money(debt.monthly)); Text("Fin : \(debt.end.formatted(date: .abbreviated, time: .omitted))")
                    ForEach(debt.repayments) { p in LabeledContent(p.date.formatted(date: .abbreviated, time: .omitted), value: store.money(p.principal)) }
                    AmountField(title: "Capital remboursé hors intérêts (€)", text: Binding(get: { payments[debt.id] ?? "" }, set: { payments[debt.id] = $0 }))
                    Button("Enregistrer ce remboursement") { guard let amount = Money.parse(payments[debt.id] ?? ""), amount > 0, amount <= debt.remaining else { return }; store.update { data in if let i = data.debts.firstIndex(where: { $0.id == debt.id }) { data.debts[i].repayments.append(Repayment(date: Date(), principal: amount)) } }; payments[debt.id] = "" }
                    Button("Supprimer le crédit", role: .destructive) { store.update { $0.debts.removeAll { $0.id == debt.id } } }
                }
            }
            Section("Ajouter un crédit") { TextField("Nom", text: $name); AmountField(title: "Capital initial (€)", text: $initial); AmountField(title: "Mensualité (€)", text: $monthly); DatePicker("Date de fin", selection: $end, displayedComponents: .date); Button("Ajouter") { guard let capital = Money.parse(initial), let payment = Money.parse(monthly), let space = store.spaceID ?? store.ledger.spaces.first?.id else { return }; store.update { $0.debts.append(Debt(name: name, initial: capital, monthly: payment, end: end, spaceID: space)) }; name = ""; initial = ""; monthly = "" }.disabled(name.isEmpty || (Money.parse(initial) ?? 0) <= 0 || (Money.parse(monthly) ?? -1) < 0) }
        }.navigationTitle("Dettes et crédits").iPhoneBackNavigation()
    }
}
