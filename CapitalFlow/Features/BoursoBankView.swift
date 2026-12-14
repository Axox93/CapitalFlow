import SwiftUI

struct BoursoBankView: View {
    @Environment(Store.self) private var store
    @State private var login = ""
    @State private var password = ""
    @State private var code = ""
    @State private var challenge: String?
    @State private var accounts: [BankReply.AccountItem] = []
    @State private var remote: Int?
    @State private var local: UUID?
    @State private var busy = false
    @State private var message = ""
    @State private var draft: Draft?
    @State private var confirmBalance = false

    private struct Draft: Identifiable {
        let id = UUID()
        let csv: String
        let account: UUID
    }

    private var selected: BankReply.AccountItem? { accounts.first { $0.index == remote } }

    var body: some View {
        Form {
            Section("Connexion en lecture seule") {
                TextField("Identifiant BoursoBank", text: $login).keyboardType(.numberPad)
                SecureField("Mot de passe", text: $password)
                Button("Se connecter") {
                    let request = BankRequest(action: "login", login: login, password: password)
                    password = ""
                    accounts = []; remote = nil
                    submit(request)
                }.disabled(busy || login.isEmpty || password.isEmpty)
                if challenge == "code" {
                    SecureField("Code BoursoBank", text: $code).keyboardType(.numberPad)
                }
                if let challenge {
                    if challenge == "app" {
                        Text("Validez la demande dans l’app BoursoBank, puis revenez ici.")
                    }
                    Button("Continuer l’authentification") {
                        let request = BankRequest(action: "resume", code: code)
                        code = ""
                        submit(request)
                    }.disabled(busy || (challenge == "code" && code.isEmpty))
                }
            }

            if !accounts.isEmpty {
                Section("Comptes et opérations") {
                    Picker("Compte BoursoBank", selection: $remote) {
                        ForEach(accounts) { Text($0.label).tag(Optional($0.index)) }
                    }
                    if let selected {
                        if selected.currency == "EUR", let balance = selected.balance.flatMap(Money.parse) {
                            LabeledContent("Solde bancaire", value: store.money(balance))
                        }
                        Picker("Compte dans CapitalFlow", selection: $local) {
                            Text("Sélectionner").tag(UUID?.none)
                            ForEach(store.accounts) { Text($0.name).tag(Optional($0.id)) }
                        }
                        Button("Vérifier les opérations à importer") {
                            submit(BankRequest(action: "history", index: selected.index))
                        }.disabled(busy || local == nil || selected.currency != "EUR" || challenge != nil)
                        Button("Enregistrer le solde de ce mois") { confirmBalance = true }
                            .disabled(busy || local == nil || selected.currency != "EUR" || selected.balance.flatMap(Money.parse) == nil)
                        if selected.currency != "EUR" {
                            Text("L’import et la mise à jour des soldes sont disponibles pour les comptes en euros.")
                        }
                    }
                }.disabled(busy || challenge != nil)
            }
            if busy { ProgressView("Lecture auprès de BoursoBank…") }
            if !message.isEmpty { Text(message).font(.footnote) }
        }
        .navigationTitle("BoursoBank · Test")
        .navigationBarBackButtonHidden(busy)
        .alert("Enregistrer ce solde ?", isPresented: $confirmBalance) {
            Button("Annuler", role: .cancel) {}
            Button("Enregistrer") { saveBalance() }
        } message: { Text("Le solde bancaire remplacera le solde du mois en cours pour le compte CapitalFlow choisi.") }
        .sheet(item: $draft) { item in
            NavigationStack { ImportView(bankCSV: item.csv, bankAccountID: item.account) }
        }
        .onDisappear {
            if draft == nil {
                Task { _ = try? await BankRuntime.shared.request(BankRequest(action: "reset")) }
            }
        }
    }

    private func saveBalance() {
        guard let local, let selected, selected.currency == "EUR",
              let cents = selected.balance.flatMap(Money.parse) else { return }
        let month = Date().month
        var balance = store.ledger.balances.first { $0.accountID == local && $0.month.month == month }
            ?? Balance(accountID: local, month: month, cents: cents)
        balance.cents = cents
        store.saveBalances([balance])
        if store.error == nil { message = "Solde enregistré pour le mois en cours." }
    }

    private func submit(_ request: BankRequest) {
        busy = true
        message = ""
        challenge = nil
        let targetAccount = local
        Task {
            defer { busy = false }
            do {
                let reply = try await BankRuntime.shared.request(request)
                challenge = reply.challenge
                if let error = reply.error { message = error }
                if let items = reply.accounts {
                    accounts = items
                    remote = items.first?.index
                    if items.isEmpty { message = "Aucun compte disponible." }
                }
                if let rows = reply.transactions, let targetAccount {
                    openPreview(rows, account: targetAccount)
                }
            } catch { message = error.localizedDescription }
        }
    }

    private func openPreview(_ rows: [BankReply.Operation], account: UUID) {
        let accepted = rows.compactMap { row -> String? in
            guard let date = row.date, ImportService.date(date) != nil,
                  let label = row.label, !label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  let amount = row.amount, let cents = Money.parse(amount), cents != 0 else { return nil }
            let quoted = label.replacingOccurrences(of: "\"", with: "\"\"")
            return "\(date);\"\(quoted)\";\(Money.input(cents))"
        }
        let omitted = rows.count - accepted.count
        message = "\(accepted.count) opérations lisibles, \(omitted) ignorées."
        if !accepted.isEmpty {
            draft = Draft(csv: (["date;libelle;montant"] + accepted).joined(separator: "\n"), account: account)
        }
    }
}
