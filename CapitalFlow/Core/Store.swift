import Foundation
import SwiftData
import Observation

@Model final class LedgerRecord {
    var key: String = "main"
    var payload: Data = Data()
    init(key: String = "main", payload: Data) { self.key = key; self.payload = payload }
}

@MainActor @Observable final class Store {
    private(set) var ledger: Ledger
    private(set) var demo = false
    var spaceID: UUID?
    var error: String?
    var hidden = UserDefaults.standard.bool(forKey: "hideAmounts") {
        didSet { UserDefaults.standard.set(hidden, forKey: "hideAmounts"); if !demo { WidgetSnapshot.publish(ledger, enabled: UserDefaults.standard.bool(forKey: "widgetEnabled"), hidden: hidden) } }
    }
    private let context: ModelContext
    private let record: LedgerRecord
    private var realLedger: Ledger?
    init(context: ModelContext) throws {
        self.context = context
        let records = try context.fetch(FetchDescriptor<LedgerRecord>())
        if let existing = records.first {
            record = existing
            ledger = try JSONDecoder().decode(Ledger.self, from: existing.payload)
        } else {
            let empty = Ledger()
            ledger = empty
            record = LedgerRecord(payload: try JSONEncoder().encode(empty))
            context.insert(record)
            try context.save()
        }
    }
    var accounts: [Account] { ledger.accounts.filter { !$0.archived && (spaceID == nil || $0.spaceID == spaceID) } }
    var gross: Int64 { ledger.assets(space: spaceID) }
    var debt: Int64 { ledger.debts.filter { spaceID == nil || $0.spaceID == spaceID }.reduce(0) { $0 + $1.remaining } }
    func money(_ cents: Int64) -> String { Money.format(cents, hidden: hidden) }
    @discardableResult func update(_ body: (inout Ledger) throws -> Void) -> Bool {
        let previous = ledger
        do {
            try body(&ledger)
            if !demo { record.payload = try JSONEncoder().encode(ledger); try context.save() }
            if !demo { let snapshot = ledger; WidgetSnapshot.publish(snapshot, enabled: UserDefaults.standard.bool(forKey: "widgetEnabled"), hidden: hidden); Task { await Notifications.checkBudgets(snapshot) } }
            return true
        } catch {
            ledger = previous; context.rollback(); self.error = error.localizedDescription; return false
        }
    }
    func setDemo(_ enabled: Bool) {
        if enabled && !demo { realLedger = ledger; ledger = Self.sample(); demo = true }
        else if !enabled && demo { ledger = realLedger ?? Ledger(); realLedger = nil; demo = false }
        spaceID = nil
    }
    func upsert(_ account: Account, opening: Int64? = nil) {
        update { data in
            if let i = data.accounts.firstIndex(where: { $0.id == account.id }) { data.accounts[i] = account }
            else {
                data.accounts.append(account)
                if let opening { data.balances.append(Balance(accountID: account.id, month: account.created.month, cents: opening, contribution: opening)) }
            }
        }
    }
    func deleteAccount(_ id: UUID) {
        update { data in
            data.accounts.removeAll { $0.id == id }; data.balances.removeAll { $0.accountID == id }; data.entries.removeAll { $0.accountID == id }
            for i in data.goals.indices { data.goals[i].accountIDs.removeAll { $0 == id } }
        }
    }
    func saveBalances(_ balances: [Balance]) {
        update { data in
            for var value in balances {
                value.month = value.month.month
                if let i = data.balances.firstIndex(where: { $0.accountID == value.accountID && $0.month.month == value.month }) { value.id = data.balances[i].id; data.balances[i] = value }
                else { data.balances.append(value) }
            }
        }
    }
    func addEntries(_ entries: [Entry]) -> Int {
        commitImport(entries, rememberCategories: false)
    }
    // Persist entries and approved merchant rules together, with one save and one refresh.
    @discardableResult func commitImport(_ entries: [Entry], rememberCategories: Bool = true) -> Int {
        var count = 0
        let saved = update { data in
            let accounts = Set(data.accounts.map(\.id)), categories = Set(data.categories.map(\.name))
            guard entries.allSatisfy({ accounts.contains($0.accountID) && categories.contains($0.category) && $0.cents >= 0 && $0.cents <= 100_000_000_000 }) else { throw AppError.invalid("Compte, catégorie ou montant invalide. Aucune dépense enregistrée.") }
            var fingerprints = Set(data.entries.map(\.fingerprint))
            var inserted: [Entry] = []
            for entry in entries where !fingerprints.contains(entry.fingerprint) {
                inserted.append(entry); fingerprints.insert(entry.fingerprint)
            }
            guard data.entries.count + inserted.count <= 100000 else { throw AppError.invalid("Limite de 100 000 transactions atteinte.") }
            data.entries.append(contentsOf: inserted); count = inserted.count
            if rememberCategories { MerchantMemory.rememberConfirmed(inserted, in: &data) }
        }
        return saved ? count : 0
    }
    func learn(merchant: String, category: String) {
        update { data in
            MerchantMemory.remember(merchant, category: category, in: &data)
        }
    }
    @discardableResult func saveEntry(_ entry: Entry, rememberPattern: String?) -> Bool {
        update { data in
            guard data.accounts.contains(where: { $0.id == entry.accountID }), data.categories.contains(where: { $0.name == entry.category }), entry.cents >= 0, entry.cents <= 100_000_000_000 else { throw AppError.invalid("Transaction invalide.") }
            if let i = data.entries.firstIndex(where: { $0.id == entry.id }) { data.entries[i] = entry }
            else {
                guard !data.entries.contains(where: { $0.fingerprint == entry.fingerprint }) else { throw AppError.invalid("Cette transaction existe déjà.") }
                data.entries.append(entry)
            }
            if let rememberPattern { MerchantMemory.remember(rememberPattern, category: entry.category, in: &data) }
        }
    }
    func backup() throws -> Data { try JSONEncoder().encode(ledger) }
    func restore(_ data: Data) throws {
        let decoded = try JSONDecoder().decode(Ledger.self, from: data)
        try decoded.validate()
        guard update({ $0 = decoded }) else { throw AppError.invalid(error ?? "Échec de restauration") }
        spaceID = nil
    }
    static func sample() -> Ledger {
        var data = Ledger(); let space = data.spaces[0].id
        let names: [(String, AccountType, Int64)] = [("Compte courant", .current, 284000), ("PEA", .pea, 2850000), ("CTO", .cto, 1432000), ("Livret A", .livretA, 2295000), ("Crypto", .crypto, 534000), ("Assurance-vie", .life, 1350000)]
        for (index, item) in names.enumerated() {
            let a = Account(name: item.0, bank: "Établissement de démonstration", type: item.1, created: Date().month.addingMonths(-12), color: index % 2 == 0 ? "blue" : "emerald", symbol: item.1.symbol, spaceID: space)
            data.accounts.append(a)
            for m in -12...0 {
                let amount = item.2 + Int64(m) * (item.2 / 100)
                data.balances.append(Balance(accountID: a.id, month: Date().month.addingMonths(m), cents: amount, contribution: m == -12 ? amount : item.2 / 200))
            }
        }
        for m in -6...0 {
            for (i, item) in [("Supermarché", "Courses", Int64(72000)), ("Loyer", "Logement", 60000), ("Restaurant", "Restaurants", 42000), ("Mobilité", "Transport", 28000), ("Streaming", "Abonnements", 1599)].enumerated() {
                data.entries.append(Entry(date: Date().month.addingMonths(m).addingTimeInterval(Double(i + 1) * 86400), merchant: item.0, label: item.0, cents: item.2, accountID: data.accounts[0].id, category: item.1, kind: .expense, fixed: i == 1 || i == 4))
            }
            data.entries.append(Entry(date: Date().month.addingMonths(m), merchant: "Employeur", label: "Salaire", cents: 430000, accountID: data.accounts[0].id, category: "Salaire", kind: .income))
        }
        data.goals = [Goal(name: "Achat maison", target: 5000000, deadline: Date().addingMonths(48), accountIDs: [data.accounts[1].id], symbol: "house.fill"), Goal(name: "Épargne de sécurité", target: 1500000, deadline: Date().addingMonths(6), accountIDs: [data.accounts[3].id], symbol: "checkmark.shield.fill")]
        return data
    }
}
enum AppError: LocalizedError {
    case invalid(String)
    var errorDescription: String? { switch self { case .invalid(let text): text } }
}
