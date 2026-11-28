import SwiftUI
import Charts

struct DashboardView: View {
    @Environment(Store.self) private var store
    @State private var period = 6
    @State private var settings = false
    @State private var monthly = false
    private var change: Int64 { store.gross - store.ledger.assets(at: Date().addingMonths(-1), space: store.spaceID) }
    var body: some View {
        Canvas {
            VStack(alignment: .leading, spacing: 16) {
                HStack { Label("CAPITALFLOW", systemImage: "chart.bar.xaxis").font(.caption.bold()).tracking(2); Spacer(); Button { withAnimation { store.hidden.toggle() } } label: { Image(systemName: store.hidden ? "eye.slash" : "eye") }.accessibilityLabel("Masquer ou afficher les montants") }
                Text("Votre patrimoine total").font(.subheadline).opacity(0.8)
                Text(store.money(store.gross)).font(.system(size: 40, weight: .bold, design: .rounded)).minimumScaleFactor(0.5).lineLimit(1)
                Label("\(store.money(change)) (\(store.hidden ? "••" : Money.percent(change, over: store.gross - change))) ce mois-ci", systemImage: change >= 0 ? "arrow.up.right" : "arrow.down.right").font(.subheadline.bold()).padding(10).background(.white.opacity(0.13), in: Capsule())
                spacePicker
            }.padding(22).foregroundStyle(.white).background(LinearGradient(colors: [Theme.navy, Color(red: 0.07, green: 0.23, blue: 0.35), Theme.green.opacity(0.9)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 28))
            if store.demo { Label("Mode démonstration · données fictives", systemImage: "testtube.2").font(.caption).foregroundStyle(.orange) }
            if store.accounts.isEmpty { ContentUnavailableView("Bienvenue dans CapitalFlow", systemImage: "building.columns", description: Text("Ajoutez votre premier compte dans l’onglet Comptes, ou activez le mode démonstration dans les réglages.")) }
            Card {
                HStack { Text("Évolution du patrimoine").font(.headline); Spacer(); Picker("Période", selection: $period) { ForEach([1, 3, 6, 12, 60, 0], id: \.self) { p in Text(p == 0 ? "Depuis le début" : p < 12 ? "\(p) mois" : "\(p / 12) an(s)").tag(p) } }.pickerStyle(.menu) }
                let start = store.ledger.balances.map(\.month).min() ?? Date().month
                let count = period == 0 ? min(600, max(1, Calendar.current.dateComponents([.month], from: start, to: Date().month).month ?? 1)) : period
                HistoryChart(points: (-count...0).map { let date = Date().month.addingMonths($0); return (date, store.ledger.assets(at: date, space: store.spaceID)) })
            }
            let january = Calendar.current.date(from: Calendar.current.dateComponents([.year], from: Date()))!.addingMonths(-1)
            Card { Metric(title: "Depuis janvier", value: store.money(store.gross - store.ledger.assets(at: january, space: store.spaceID)), symbol: "calendar") }
            Card { Metric(title: "Depuis la création", value: store.money(store.gross - store.ledger.assets(at: store.ledger.balances.map(\.month).min() ?? Date(), space: store.spaceID)), symbol: "chart.line.uptrend.xyaxis") }
            let totals = store.ledger.totals(month: Date(), space: store.spaceID)
            Card {
                Metric(title: "Taux d’épargne mensuel", value: store.hidden ? "•• %" : Money.percent(totals.income - totals.expense, over: totals.income), symbol: "percent")
                Divider(); HStack { VStack(alignment: .leading) { Text("Revenus").foregroundStyle(.secondary); Text(store.money(totals.income)).bold() }; Spacer(); VStack(alignment: .trailing) { Text("Dépenses").foregroundStyle(.secondary); Text(store.money(totals.expense)).bold() } }.font(.subheadline)
            }
            Card { Metric(title: "Patrimoine net", value: store.money(store.gross - store.debt), symbol: "square.3.layers.3d"); NavigationLink("Dettes et crédits") { DebtsView() } }
            Card {
                Text("Répartition du patrimoine").font(.headline)
                AllocationChart()
            }
            Button { monthly = true } label: { Label("Actualiser les soldes", systemImage: "arrow.clockwise").frame(maxWidth: .infinity).padding(10) }.buttonStyle(.borderedProminent)
            NavigationLink("Bilan financier mensuel", destination: ReportView())
        }.navigationTitle("Accueil").toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Réglages", systemImage: "gearshape") { settings = true }.labelStyle(.iconOnly) } }
            .sheet(isPresented: $settings) { NavigationStack { SettingsView() } }.sheet(isPresented: $monthly) { NavigationStack { MonthlyView() } }
    }
    private var spacePicker: some View {
        Picker("Espace financier", selection: Binding(get: { store.spaceID }, set: { store.spaceID = $0 })) {
            Text("Tous les espaces").tag(UUID?.none)
            ForEach(store.ledger.spaces) { Text($0.name).tag(Optional($0.id)) }
        }.tint(.white).pickerStyle(.menu)
    }
}
struct AllocationChart: View {
    @Environment(Store.self) private var store
    @State private var angle: Double?
    var body: some View {
        let accounts = store.accounts.filter { $0.included && store.ledger.balance($0.id) > 0 }
        Chart(accounts) { a in SectorMark(angle: .value(a.name, Double(store.ledger.balance(a.id))), innerRadius: .ratio(0.65), angularInset: 2).foregroundStyle(by: .value("Compte", a.name)).cornerRadius(4) }.chartAngleSelection(value: $angle).frame(height: 220)
        if let angle {
            let selected = selectedAccount(angle, accounts: accounts)
            if let selected { Text("\(selected.name) · \(store.money(store.ledger.balance(selected.id)))").font(.subheadline.bold()) }
        }
    }
    private func selectedAccount(_ angle: Double, accounts: [Account]) -> Account? {
        var total: Double = 0
        for a in accounts { total += Double(store.ledger.balance(a.id)); if angle <= total { return a } }
        return nil
    }
}
