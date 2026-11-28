import SwiftUI

enum FinancialFacts {
    static func report(_ ledger: Ledger, month: Date, space: UUID?) -> String {
        let t = ledger.totals(month: month, space: space)
        let previous = ledger.totals(month: month.addingMonths(-1), space: space)
        let gross = ledger.assets(at: month, space: space)
        let debts = ledger.debts.filter { space == nil || $0.spaceID == space }.reduce(Int64(0)) { $0 + $1.remaining }
        let expenses = ledger.transactions(month: month, space: space).filter { $0.kind == .expense }
        let byCategory = Dictionary(grouping: expenses, by: \.category).map { "\($0.key) : \(Money.format($0.value.reduce(0) { $0 + $1.cents }))" }.sorted().joined(separator: "\n")
        let months = (-5...0).map { offset in let date = month.addingMonths(offset); let v = ledger.totals(month: date, space: space); return "\(date.monthLabel) : revenus \(Money.format(v.income)), dépenses \(Money.format(v.expense)), épargne \(Money.format(v.income - v.expense))" }.joined(separator: "\n")
        let top = expenses.sorted { $0.cents > $1.cents }.prefix(5).map { "\($0.merchant) : \(Money.format($0.cents))" }.joined(separator: "\n")
        let subscriptions = ledger.subscriptions.filter { space == nil || $0.spaceID == space }.map { "\($0.name) : \(Money.format($0.cents * 12 / Int64($0.intervalMonths))) par an" }.joined(separator: "\n")
        let goals = ledger.goals.map { "\($0.name) : \(Money.format(ledger.goalSaved($0))) sur \(Money.format($0.target))" }.joined(separator: "\n")
        let ids = Set(ledger.accounts.filter { space == nil || $0.spaceID == space }.map(\.id))
        let auto = ledger.entries.filter { $0.date < month.addingMonths(1) && Calendar.current.component(.year, from: $0.date) == Calendar.current.component(.year, from: month) && ["Automobile", "Carburant", "Assurances"].contains($0.category) && $0.kind == .expense && ids.contains($0.accountID) }.reduce(Int64(0)) { $0 + $1.cents }
        return """
        Bilan de \(month.monthLabel). Données enregistrées uniquement ; un mois vide ne prouve pas une absence de dépenses. Les soldes sont mensuels et indépendants des transactions.
        Patrimoine brut : \(Money.format(gross)). Dette restante actuelle : \(Money.format(debts)). Net indicatif : \(Money.format(gross - debts)).
        Évolution mensuelle du patrimoine : \(Money.format(gross - ledger.assets(at: month.addingMonths(-1), space: space))). Performance hors apports/retraits : \(Money.format(ledger.performance(month: month, space: space))).
        Revenus : \(Money.format(t.income)). Dépenses nettes de remboursements : \(Money.format(t.expense)). Épargne : \(Money.format(t.income - t.expense)). Taux : \(Money.percent(t.income - t.expense, over: t.income)).
        Variation des dépenses : \(Money.format(t.expense - previous.expense)). Variation de l’épargne : \(Money.format((t.income - t.expense) - (previous.income - previous.expense))).
        Dépenses par catégorie :
        \(byCategory)
        Historique six mois :
        \(months)
        Principales dépenses :
        \(top)
        Automobile, carburant et assurances cumulés cette année (assurances non exclusivement automobiles) : \(Money.format(auto)).
        Abonnements enregistrés :
        \(subscriptions)
        Objectifs (réserves éventuellement partagées) :
        \(goals)
        """
    }
}
struct AssistantView: View {
    @Environment(Store.self) private var store
    @AppStorage("engine") private var engineName = Engine.apple.rawValue
    @State private var text = ""
    @State private var conversation: UUID?
    @State private var busy = false
    @State private var importing = false
    @State private var consent = false
    private var engine: Engine { Engine(rawValue: engineName) ?? .apple }
    var body: some View {
        VStack(spacing: 0) {
            HStack { Label(engine.rawValue, systemImage: engine.external ? "network" : "iphone"); Spacer(); Menu("Conversations", systemImage: "clock.arrow.circlepath") { Button("Nouvelle conversation") { newConversation() }; ForEach(store.ledger.conversations.sorted { $0.created > $1.created }) { c in Button(c.title) { conversation = c.id } } } }.font(.caption).padding().background(Theme.green.opacity(0.06))
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 16) {
                        if store.ledger.messages.filter({ $0.conversationID == conversation }).isEmpty {
                            ContentUnavailableView("Votre assistant financier", systemImage: "sparkles", description: Text("Interrogez vos données locales. Les calculs sont effectués par CapitalFlow. Joignez un relevé pour l’importer avec validation."))
                            ForEach(["Combien ai-je dépensé au restaurant ce mois-ci ?", "Compare mes dépenses des six derniers mois.", "Pourquoi ai-je moins épargné ce mois-ci ?"], id: \.self) { suggestion in Button(suggestion) { text = suggestion }.buttonStyle(.bordered).padding(.horizontal) }
                        }
                        ForEach(store.ledger.messages.filter { $0.conversationID == conversation }.sorted { $0.date < $1.date }) { m in
                            HStack { if m.isUser { Spacer(minLength: 30) }; Text(store.hidden ? "Contenu masqué · réactivez l’affichage depuis l’accueil." : m.text).textSelection(.enabled).padding(14).background(m.isUser ? Theme.green.opacity(0.16) : Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18)); if !m.isUser { Spacer(minLength: 20) } }.id(m.id)
                        }
                        if busy { ProgressView("Analyse locale ou réponse du moteur…") }
                    }.padding()
                }.onChange(of: store.ledger.messages.count) { _, _ in if let last = store.ledger.messages.last { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } } }
            }
            HStack { Button("Joindre un document", systemImage: "plus") { importing = true }.labelStyle(.iconOnly); TextField("Posez une question à CapitalFlow…", text: $text, axis: .vertical).lineLimit(1...5); Button("Envoyer", systemImage: "arrow.up.circle.fill") { if engine.external { consent = true } else { Task { await send() } } }.labelStyle(.iconOnly).font(.title2).disabled(busy || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }.padding().background(.bar)
        }.navigationTitle("Assistant IA").navigationBarTitleDisplayMode(.inline).sheet(isPresented: $importing) { NavigationStack { ImportView() } }.onAppear { conversation = conversation ?? store.ledger.conversations.last?.id }.confirmationDialog("Envoyer cette question et le bilan financier des six derniers mois à \(engine.rawValue) ?", isPresented: $consent, titleVisibility: .visible) { Button("Autoriser cet envoi") { Task { await send() } }; Button("Annuler", role: .cancel) {} } message: { Text("Le bilan contient montants, catégories, principaux commerçants, objectifs et abonnements. Aucun document brut n’est joint. Le fournisseur applique ses propres conditions et peut facturer l’API.") }
    }
    private func newConversation() { let c = Conversation(title: "Nouvelle conversation"); if store.update({ $0.conversations.append(c) }) { conversation = c.id } }
    private func send() async {
        guard !busy else { return }; busy = true; defer { busy = false }
        if conversation == nil { newConversation() }; guard let conversation else { return }
        let question = text; text = ""
        guard store.update({ data in data.messages.append(Message(text: question, isUser: true, conversationID: conversation)); if let i = data.conversations.firstIndex(where: { $0.id == conversation }), data.conversations[i].title == "Nouvelle conversation" { data.conversations[i].title = String(question.prefix(50)) } }) else { return }
        let facts = FinancialFacts.report(store.ledger, month: Date(), space: store.spaceID)
        let history = store.ledger.messages.filter { $0.conversationID == conversation }.suffix(4).map { "\($0.isUser ? "Utilisateur" : "Assistant") : \($0.text.prefix(600))" }.joined(separator: "\n")
        let answer: String
        do {
            if engine.external { answer = try await ExternalAI.respond(engine: engine, prompt: "\(facts)\nQuestion : \(question)") }
            else if engine == .apple && LocalAI.available { answer = try await LocalAI.explain(question: "\(history)\n\(question)", facts: facts) }
            else { answer = "Mode sans IA : voici le bilan calculé de vos données. Activez Apple Intelligence sur un appareil compatible pour une réponse conversationnelle.\n\n\(facts)" }
        } catch { answer = "Le moteur n’a pas pu répondre : \(error.localizedDescription)\n\nBilan local disponible :\n\(facts)" }
        store.update { $0.messages.append(Message(text: answer, isUser: false, conversationID: conversation)) }
    }
}
