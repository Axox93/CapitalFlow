import SwiftUI

struct BoursoBankView: View {
    let bank: String
    let bankName: String

    init(bank: String = "boursorama", bankName: String = "BoursoBank") {
        self.bank = bank
        self.bankName = bankName
    }
    @State private var remember = false
    @State private var pendingLogin: SavedBankLogin?
    @State private var month = Date().month
    private var months: [Date] { (0..<36).map { Date().month.addingMonths(-$0) } }
    private var monthKey: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM"
        return formatter.string(from: month)
    }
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
                TextField("Identifiant", text: $login).textInputAutocapitalization(.never).autocorrectionDisabled()
                SecureField("Mot de passe", text: $password)
                Toggle("Mémoriser les identifiants", isOn: $remember)
                Button("Se connecter") {
                    let request = BankRequest(action: "login", login: login, password: password)
                    pendingLogin = remember ? SavedBankLogin(login: login, password: password) : nil
                    password = ""
                    accounts = []; remote = nil
                    submit(request)
                }.disabled(busy || login.isEmpty || password.isEmpty)
                if challenge == "code" {
                    SecureField("Code de confirmation", text: $code).keyboardType(.numberPad)
                }
                if let challenge {
                    if challenge == "app" {
                        Text("Validez la demande dans l’app bancaire, puis revenez ici.")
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
                    Picker("Compte bancaire", selection: $remote) {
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
                        Picker("Mois des opérations", selection: $month) {
                            ForEach(months, id: \.self) { date in
                                Text(date.formatted(.dateTime.month(.wide).year().locale(Locale(identifier: "fr_FR")))).tag(date)
                            }
                        }
                        Button("Vérifier les opérations à importer") {
                            submit(BankRequest(action: "history", index: selected.index, month: monthKey))
                        }.disabled(busy || local == nil || selected.currency != "EUR" || challenge != nil)
                        Button("Enregistrer le solde de ce mois") { confirmBalance = true }
                            .disabled(busy || local == nil || selected.currency != "EUR" || selected.balance.flatMap(Money.parse) == nil)
                        if selected.currency != "EUR" {
                            Text("L’import et la mise à jour des soldes sont disponibles pour les comptes en euros.")
                        }
                    }
                }.disabled(busy || challenge != nil)
            }
            if busy { ProgressView("Lecture auprès de la banque…") }
            if !message.isEmpty { Text(message).font(.footnote) }
        }
        .navigationTitle(bankName)
        .navigationBarBackButtonHidden(busy)
        .alert("Enregistrer ce solde ?", isPresented: $confirmBalance) {
            Button("Annuler", role: .cancel) {}
            Button("Enregistrer") { saveBalance() }
        } message: { Text("Le solde bancaire remplacera le solde du mois en cours pour le compte CapitalFlow choisi.") }
        .sheet(item: $draft) { item in
            NavigationStack { ImportView(bankCSV: item.csv, bankAccountID: item.account, bankImportName: bankName) }
        }
        .task {
            if let saved = SavedBankLogin.load(bank) {
                remember = true
                login = saved.login
                password = saved.password
            }
            if !busy { submit(BankRequest(action: "session")) }
        }
        .onChange(of: remember) { _, value in
            if !value {
                pendingLogin = nil
                do { try Keychain.write("", name: SavedBankLogin.key(bank)) }
                catch { message = error.localizedDescription }
            }
        }
        .toolbar {
            if !accounts.isEmpty || challenge != nil {
                Button("Déconnecter") {
                    accounts = []; remote = nil; code = ""; pendingLogin = nil
                    submit(BankRequest(action: "reset"))
                }.disabled(busy)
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

    private func submit(_ input: BankRequest) {
        var request = input
        request.bank = bank
        busy = true
        message = ""
        challenge = nil
        let targetAccount = local
        Task {
            defer { busy = false }
            do {
                let reply = try await BankRuntime.shared.request(request)
                challenge = reply.challenge
                if let error = reply.error { message = error; pendingLogin = nil }
                if let items = reply.accounts {
                    if request.action != "session", let saved = pendingLogin {
                        do { try saved.save(bank) } catch { message = error.localizedDescription }
                        pendingLogin = nil
                    }
                    accounts = items
                    remote = items.first?.index
                    if items.isEmpty { message = "Aucun compte disponible." }
                }
                if let rows = reply.transactions, let targetAccount {
                    openPreview(rows, account: targetAccount)
                    if reply.historyLimited == true { message += " Historique partiel : limite de lecture atteinte." }
                }
            } catch { message = error.localizedDescription; pendingLogin = nil }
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
