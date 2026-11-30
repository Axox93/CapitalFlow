import Foundation

enum MerchantMemory {
    private static let paymentWords: Set<String> = ["cb", "carte", "card", "achat", "paiement", "payment", "visa", "mastercard", "debit", "credit", "prlv", "prelevement", "sepa", "contactless", "sans", "contact", "ref", "reference", "www", "com", "fr", "http", "https"]
    static func words(_ text: String) -> [String] {
        text.normalized.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
    }
    // Brand aliases identify merchants only. Categories always come from the user's rules.
    static func key(_ merchant: String) -> String {
        let tokens = words(merchant)
        let meaningful = tokens.filter { !paymentWords.contains($0) && $0.rangeOfCharacter(from: .letters) != nil }
        if tokens.contains("aliexpress") || (" " + tokens.joined(separator: " ") + " ").contains(" ali express ") { return "aliexpress" }
        let first = meaningful.first == "supermarche" || meaningful.first == "hypermarche" ? meaningful.dropFirst().first : meaningful.first
        if let first, ["carrefour", "carrefourmarket", "carrefourcity", "carrefourexpress"].contains(first) {
            if let special = tokens.first(where: { ["voyages", "banque", "assurance", "assurances", "station", "carburant"].contains($0) }) { return "carrefour " + special }
            return "carrefour"
        }
        return meaningful.joined(separator: " ")
    }
    static func category(for merchant: String, in ledger: Ledger) -> String? {
        let valid = Set(ledger.categories.map(\.name))
        let tokens = " " + words(merchant).joined(separator: " ") + " "
        let canonical = key(merchant)
        var matches: [(score: Int, category: String)] = []
        for rule in ledger.rules where valid.contains(rule.category) {
            if canonical != "carrefour" && key(rule.merchant) == "carrefour" { continue }
            let ruleWords = words(rule.merchant)
            guard !ruleWords.isEmpty else { continue }
            let pattern = ruleWords.joined(separator: " ")
            if merchant.normalized == rule.merchant.normalized { matches.append((10000 + pattern.count, rule.category)) }
            else if canonical == key(rule.merchant) { matches.append((1000, rule.category)) }
            else if pattern.count >= 3 && tokens.contains(" " + pattern + " ") { matches.append((pattern.count, rule.category)) }
        }
        guard let best = matches.map(\.score).max() else { return nil }
        let winners = Set(matches.filter { $0.score == best }.map(\.category))
        return winners.count == 1 ? winners.first : nil
    }
    static func remember(_ pattern: String, category: String, in ledger: inout Ledger) {
        let cleaned = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, !key(cleaned).isEmpty, ledger.categories.contains(where: { $0.name == category }) else { return }
        let canonical = key(cleaned)
        ledger.rules.removeAll { key($0.merchant) == canonical }
        ledger.rules.append(Rule(merchant: canonical, category: category))
    }
    static func rememberConfirmed(_ entries: [Entry], in ledger: inout Ledger) {
        let groups = Dictionary(grouping: entries.filter { $0.category != "Autres" && $0.kind != .transfer }, by: { key($0.merchant) })
        for (pattern, values) in groups {
            let categories = Set(values.map(\.category))
            if categories.count == 1, let category = categories.first { remember(pattern, category: category, in: &ledger) }
        }
    }
}
