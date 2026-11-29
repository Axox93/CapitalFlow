import Foundation

enum Money {
    static func parse(_ text: String) -> Int64? {
        let clean = text.replacingOccurrences(of: "€", with: "").replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "\u{202f}", with: "").replacingOccurrences(of: "\u{00a0}", with: "").replacingOccurrences(of: ",", with: ".")
        guard clean.range(of: #"^[+-]?\d+(\.\d{1,2})?$"#, options: .regularExpression) != nil,
              let value = Decimal(string: clean, locale: Locale(identifier: "en_US_POSIX")), abs(value) <= 1_000_000_000 else { return nil }
        return NSDecimalNumber(decimal: value * 100).int64Value
    }
    static func format(_ cents: Int64, hidden: Bool = false) -> String {
        if hidden { return "•••• €" }
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency; formatter.currencyCode = "EUR"; formatter.locale = Locale(identifier: "fr_FR")
        return formatter.string(from: NSDecimalNumber(decimal: Decimal(cents) / 100)) ?? "0 €"
    }
    static func input(_ cents: Int64) -> String { NSDecimalNumber(decimal: Decimal(cents) / 100).stringValue }
    static func percent(_ change: Int64, over base: Int64) -> String {
        guard base != 0 else { return "—" }
        return (Double(change) / Double(abs(base))).formatted(.percent.precision(.fractionLength(1)).locale(Locale(identifier: "fr_FR")))
    }
}

extension Date {
    var month: Date { Calendar.current.date(from: Calendar.current.dateComponents([.year, .month], from: self))! }
    func addingMonths(_ n: Int) -> Date { Calendar.current.date(byAdding: .month, value: n, to: self)! }
    var monthLabel: String { formatted(.dateTime.month(.wide).year().locale(Locale(identifier: "fr_FR"))) }
}

enum AccountType: String, Codable, CaseIterable, Identifiable {
    case current = "Compte courant", livretA = "Livret A", ldds = "LDDS", lep = "LEP", pea = "PEA", cto = "CTO", life = "Assurance-vie", retirement = "PER / PERCO", crypto = "Cryptomonnaies", property = "Immobilier", cash = "Espèces", business = "Compte professionnel", other = "Autre"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .current, .business: "creditcard.fill"
        case .livretA, .ldds, .lep: "eurosign.circle.fill"
        case .pea, .life, .retirement: "leaf.fill"
        case .cto: "chart.bar.fill"
        case .crypto: "bitcoinsign.circle.fill"
        case .property: "house.fill"
        default: "banknote.fill"
        }
    }
}
struct Account: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var bank = ""
    var type: AccountType = .current
    var created = Date()
    var color = "emerald"
    var symbol = "creditcard.fill"
    var spaceID: UUID
    var included = true
    var archived = false
}
struct Balance: Codable, Identifiable, Equatable {
    var id = UUID()
    var accountID: UUID
    var month: Date
    var cents: Int64
    // External contributions only. Personal transfers must be offset across accounts.
    var contribution: Int64 = 0
    var withdrawal: Int64 = 0
}
enum TransactionKind: String, Codable, CaseIterable, Identifiable {
    case expense = "Dépense", income = "Revenu", refund = "Remboursement", transfer = "Virement interne"
    var id: String { rawValue }
}
struct Entry: Codable, Identifiable, Equatable {
    var id = UUID()
    var date: Date
    var merchant: String
    var label: String
    var cents: Int64
    var accountID: UUID
    var category: String
    var kind: TransactionKind
    var fixed = false
    var fingerprint: String {
        let day = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return "\(accountID)|\(day.year ?? 0)-\(day.month ?? 0)-\(day.day ?? 0)|\(cents)|\(kind.rawValue)|\(merchant.normalized)"
    }
}
extension String {
    var normalized: String { folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "fr_FR")).trimmingCharacters(in: .whitespacesAndNewlines) }
}
struct Space: Codable, Identifiable, Equatable { var id = UUID(); var name: String }
struct Category: Codable, Identifiable, Equatable { var id = UUID(); var name: String; var parent: String? = nil }
struct Rule: Codable, Identifiable, Equatable { var id = UUID(); var merchant: String; var category: String }
struct Budget: Codable, Identifiable, Equatable { var id = UUID(); var category: String; var cents: Int64; var spaceID: UUID }
struct Goal: Codable, Identifiable, Equatable {
    var id = UUID(); var name: String; var target: Int64; var deadline: Date
    var accountIDs: [UUID] = []; var symbol = "target"
}
struct Debt: Codable, Identifiable, Equatable {
    var id = UUID(); var name: String; var initial: Int64; var monthly: Int64; var end: Date; var spaceID: UUID
    var repayments: [Repayment] = []
    var remaining: Int64 { max(0, initial - repayments.reduce(0) { $0 + $1.principal }) }
}
struct Repayment: Codable, Identifiable, Equatable { var id = UUID(); var date: Date; var principal: Int64 }
struct Subscription: Codable, Identifiable, Equatable {
    var id = UUID(); var name: String; var cents: Int64; var intervalMonths = 1; var next: Date; var spaceID: UUID
    var priceHistory: [Int64] = []
}
struct Message: Codable, Identifiable, Equatable { var id = UUID(); var date = Date(); var text: String; var isUser: Bool; var conversationID: UUID }
struct Conversation: Codable, Identifiable, Equatable { var id = UUID(); var title: String; var created = Date() }
struct Ledger: Codable, Equatable {
    var version = 1
    var accounts: [Account] = []
    var balances: [Balance] = []
    var entries: [Entry] = []
    var spaces: [Space] = [Space(name: "Personnel")]
    var categories: [Category] = ["Courses", "Restaurants", "Logement", "Carburant", "Transport", "Automobile", "Abonnements", "Assurances", "Santé", "Enfants", "Shopping", "Loisirs", "Vacances", "Impôts", "Revenus professionnels", "Salaire", "Autres"].map { Category(name: $0) }
    var rules: [Rule] = []
    var budgets: [Budget] = []
    var goals: [Goal] = []
    var debts: [Debt] = []
    var subscriptions: [Subscription] = []
    var messages: [Message] = []
    var conversations: [Conversation] = []

    func balance(_ id: UUID, at date: Date = Date()) -> Int64 {
        balances.filter { $0.accountID == id && $0.month.month <= date.month }.max { $0.month < $1.month }?.cents ?? 0
    }
    func assets(at date: Date = Date(), space: UUID? = nil) -> Int64 {
        accounts.filter { $0.included && (space == nil || $0.spaceID == space) && $0.created.month <= date.month }.reduce(0) { $0 + balance($1.id, at: date) }
    }
    func transactions(month: Date, space: UUID? = nil) -> [Entry] {
        let ids = Set(accounts.filter { space == nil || $0.spaceID == space }.map(\.id))
        return entries.filter { $0.date.month == month.month && ids.contains($0.accountID) }
    }
    func totals(month: Date, space: UUID? = nil) -> (income: Int64, expense: Int64) {
        let values = transactions(month: month, space: space)
        return (values.filter { $0.kind == .income }.reduce(0) { $0 + $1.cents }, values.reduce(0) { $0 + ($1.kind == .expense ? $1.cents : $1.kind == .refund ? -$1.cents : 0) })
    }
    func performance(month: Date, space: UUID? = nil) -> Int64 {
        let ids = Set(accounts.filter { $0.included && (space == nil || $0.spaceID == space) }.map(\.id))
        let flows = balances.filter { ids.contains($0.accountID) && $0.month.month == month.month }.reduce(Int64(0)) { $0 + $1.contribution - $1.withdrawal }
        return assets(at: month, space: space) - assets(at: month.addingMonths(-1), space: space) - flows
    }
    func goalSaved(_ goal: Goal) -> Int64 { Set(goal.accountIDs).reduce(0) { $0 + max(0, balance($1)) } }
    func validate() throws {
        let limit: Int64 = 100_000_000_000
        func unique<T: Identifiable>(_ values: [T]) -> Bool where T.ID: Hashable { Set(values.map(\.id)).count == values.count }
        guard version == 1, !spaces.isEmpty, accounts.count <= 1000, entries.count <= 100000, balances.count <= 100000,
              unique(accounts), unique(balances), unique(entries), unique(spaces), unique(goals), unique(debts), unique(budgets), unique(subscriptions), unique(categories), unique(messages), unique(conversations), unique(rules),
              categories.contains(where: { $0.name == "Autres" }), Set(categories.map(\.name)).count == categories.count else { throw AppError.invalid("Sauvegarde incompatible, trop volumineuse ou identifiants dupliqués.") }
        let ids = Set(accounts.map(\.id)), spaceIDs = Set(spaces.map(\.id)), names = Set(categories.map(\.name)), chats = Set(conversations.map(\.id))
        guard accounts.allSatisfy({ spaceIDs.contains($0.spaceID) && $0.name.count <= 500 }),
              entries.allSatisfy({ ids.contains($0.accountID) && $0.cents >= 0 && $0.cents <= limit && names.contains($0.category) && $0.merchant.count <= 10000 && $0.date.timeIntervalSince1970.isFinite }),
              balances.allSatisfy({ ids.contains($0.accountID) && $0.cents >= -limit && $0.cents <= limit && $0.contribution >= 0 && $0.contribution <= limit && $0.withdrawal >= 0 && $0.withdrawal <= limit && $0.month.timeIntervalSince1970.isFinite }),
              budgets.allSatisfy({ spaceIDs.contains($0.spaceID) && $0.cents > 0 && $0.cents <= limit && ($0.category == "Global" || names.contains($0.category)) }),
              subscriptions.allSatisfy({ spaceIDs.contains($0.spaceID) && (1...12).contains($0.intervalMonths) && $0.cents >= 0 && $0.cents <= limit && $0.priceHistory.allSatisfy { $0 >= 0 && $0 <= limit } }),
              goals.allSatisfy({ $0.target > 0 && $0.target <= limit && Set($0.accountIDs).isSubset(of: ids) }),
              debts.allSatisfy({ spaceIDs.contains($0.spaceID) && $0.initial > 0 && $0.initial <= limit && $0.monthly >= 0 && $0.monthly <= limit && $0.repayments.count <= 10000 && $0.repayments.allSatisfy { $0.principal >= 0 && $0.principal <= limit } && $0.repayments.reduce(Int64(0), { $0 + $1.principal }) <= $0.initial }),
              messages.allSatisfy({ chats.contains($0.conversationID) }), rules.allSatisfy({ names.contains($0.category) }),
              categories.allSatisfy({ $0.parent == nil || (names.contains($0.parent!) && $0.parent != $0.name) }) else { throw AppError.invalid("Références, dates ou montants invalides dans la sauvegarde.") }
        let keys = balances.map { "\($0.accountID)|\($0.month.month.timeIntervalSince1970)" }
        guard Set(keys).count == keys.count else { throw AppError.invalid("Plusieurs soldes pour le même compte et le même mois.") }
    }
}
enum Finance {
    struct Point: Identifiable { var id: Int; var contributed: Int64; var capital: Int64 }
    static func projection(initial: Int64, monthly: Int64, annual: Decimal, years: Int) -> [Point] {
        var capital = Decimal(initial)
        let rate = annual / 100 / 12
        var result = [Point(id: 0, contributed: initial, capital: initial)]
        for month in 1...(max(1, years) * 12) {
            capital = capital * (1 + rate) + Decimal(monthly)
            if month % 12 == 0 {
                var rounded = Decimal(); var value = capital
                NSDecimalRound(&rounded, &value, 0, .bankers)
                result.append(Point(id: month / 12, contributed: initial + monthly * Int64(month), capital: NSDecimalNumber(decimal: rounded).int64Value))
            }
        }
        return result
    }
}
