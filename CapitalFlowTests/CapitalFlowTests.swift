import XCTest
import SwiftData
@testable import CapitalFlow

final class CapitalFlowTests: XCTestCase {
    func testExactEuroParsing() {
        XCTAssertEqual(Money.parse("1 234,56 €"), 123456)
        XCTAssertEqual(Money.parse("0,10"), 10)
        XCTAssertEqual(Money.parse("-42.01"), -4201)
        XCTAssertNil(Money.parse("NaN")); XCTAssertNil(Money.parse("1.005")); XCTAssertNil(Money.parse("9999999999999999999"))
    }
    func testProjectionWithoutInterest() {
        let values = Finance.projection(initial: 100000, monthly: 10000, annual: 0, years: 2)
        XCTAssertEqual(values.last?.capital, 340000); XCTAssertEqual(values.last?.contributed, 340000)
    }
    func testProjectionCompounding() {
        let values = Finance.projection(initial: 100000, monthly: 0, annual: 12, years: 1)
        XCTAssertEqual(values.last?.capital, 112683)
    }
    func testTransfersDoNotCountAsIncomeOrExpense() {
        var data = Ledger(); let a = Account(name: "Compte", spaceID: data.spaces[0].id); data.accounts = [a]
        data.entries = [Entry(date: Date(), merchant: "Virement", label: "Interne", cents: 50000, accountID: a.id, category: "Autres", kind: .transfer), Entry(date: Date(), merchant: "Salaire", label: "Paie", cents: 200000, accountID: a.id, category: "Salaire", kind: .income), Entry(date: Date(), merchant: "Magasin", label: "Achat", cents: 10000, accountID: a.id, category: "Courses", kind: .expense), Entry(date: Date(), merchant: "Magasin", label: "Retour", cents: 2000, accountID: a.id, category: "Courses", kind: .refund)]
        XCTAssertEqual(data.totals(month: Date()).income, 200000); XCTAssertEqual(data.totals(month: Date()).expense, 8000)
    }
    func testCSVQuotedAndDuplicate() throws {
        let data = Ledger(); let id = UUID()
        let csv = "date;libelle;montant\n01/11/2026;\"Restaurant; Paris\";-12,50\n01/11/2026;\"Restaurant; Paris\";-12,50"
        let candidates = try ImportService.csv(csv, account: id, ledger: data)
        XCTAssertEqual(candidates.count, 2); XCTAssertEqual(candidates[0].entry.cents, 1250); XCTAssertEqual(candidates[0].entry.merchant, "Restaurant; Paris"); XCTAssertTrue(candidates[1].duplicate); XCTAssertFalse(candidates[1].selected)
        XCTAssertThrowsError(try ImportService.csv("date;libelle;montant\n31/02/2026;Test;10", account: id, ledger: data))
        XCTAssertThrowsError(try ImportService.rows("\"broken", separator: ";"))
    }
    func testIncompleteStatementNeverInventsTransaction() {
        XCTAssertTrue(ImportService.statement("Restaurant 12,50\n01/11/2026 Montant inconnu", account: UUID(), ledger: Ledger()).isEmpty)
    }
    @MainActor func testPDFRoundTripExtraction() async throws {
        let text = "01/11/2026 Supermarche -42,50"
        let pdf = ExportService.pdf(text: text)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        try pdf.write(to: url)
        let extracted = try ImportService.text(from: url)
        XCTAssertTrue(extracted.contains("Supermarche"))
        let rows = ImportService.statement(extracted, account: UUID(), ledger: Ledger())
        XCTAssertEqual(rows.count, 1); XCTAssertEqual(rows.first?.entry.cents, 4250)
    }
    func testMalformedBackupCannotOverflowOrDivideByZero() throws {
        var data = Ledger(); let a = Account(name: "Test", spaceID: data.spaces[0].id); data.accounts = [a]
        data.balances = [Balance(accountID: a.id, month: Date(), cents: Int64.min)]
        XCTAssertThrowsError(try data.validate())
        data.balances = []; data.subscriptions = [Subscription(name: "Bad", cents: 100, intervalMonths: 0, next: Date(), spaceID: data.spaces[0].id)]
        XCTAssertThrowsError(try data.validate())
    }
    func testAIExtractionRequiresExactSourceEvidence() {
        let source = "Supermarche\n01/11/2026\nTOTAL 42,50 €"
        let valid = ExtractedTransaction(date: "01/11/2026", merchant: "Supermarche", amount: "42,50", source: source, kind: "Dépense")
        let invented = ExtractedTransaction(date: "01/11/2026", merchant: "Supermarche", amount: "99,00", source: source, kind: "Dépense")
        let candidates = LocalAI.verified([valid, invented], source: source, account: UUID(), ledger: Ledger())
        XCTAssertEqual(candidates.count, 1); XCTAssertEqual(candidates.first?.entry.cents, 4250); XCTAssertTrue(candidates.first?.needsReview == true)
    }
    func testContributionIsExcludedFromPerformance() {
        var data = Ledger(); let a = Account(name: "PEA", created: Date().addingMonths(-2), spaceID: data.spaces[0].id); data.accounts = [a]
        data.balances = [Balance(accountID: a.id, month: Date().addingMonths(-1).month, cents: 100000), Balance(accountID: a.id, month: Date().month, cents: 115000, contribution: 10000)]
        XCTAssertEqual(data.performance(month: Date()), 5000)
    }
    @MainActor func testPersistenceHistoryAndRestore() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("CapitalFlow-\(UUID()).store")
        let config = ModelConfiguration(url: url, cloudKitDatabase: .none)
        let container = try ModelContainer(for: LedgerRecord.self, configurations: config)
        let store = try Store(context: ModelContext(container))
        let a = Account(name: "Livret A", created: Date().addingMonths(-2), spaceID: store.ledger.spaces[0].id)
        store.upsert(a, opening: 10000)
        store.saveBalances([Balance(accountID: a.id, month: Date().month, cents: 20000)])
        store.saveBalances([Balance(accountID: a.id, month: Date().month, cents: 25000)])
        XCTAssertEqual(store.ledger.balances.count, 2)
        let secondContext = ModelContext(container)
        let reopened = try Store(context: secondContext)
        XCTAssertEqual(reopened.ledger.balance(a.id), 25000)
        XCTAssertEqual(reopened.ledger.balance(a.id, at: Date().addingMonths(-2)), 10000)
        let backup = try store.backup(); store.update { $0 = Ledger() }; try store.restore(backup)
        XCTAssertEqual(store.ledger.accounts.first?.name, "Livret A")
    }
    @MainActor func testDemoIsIsolatedAndDuplicateInsertionIsIdempotent() async throws {
        let container = try ModelContainer(for: LedgerRecord.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        let store = try Store(context: ModelContext(container)); let original = store.ledger
        store.setDemo(true); XCTAssertFalse(store.ledger.accounts.isEmpty); store.setDemo(false); XCTAssertEqual(store.ledger, original)
        let a = Account(name: "Compte", spaceID: store.ledger.spaces[0].id); store.upsert(a, opening: 0)
        let e = Entry(date: Date(), merchant: "Test", label: "Test", cents: 100, accountID: a.id, category: "Autres", kind: .expense)
        XCTAssertEqual(store.addEntries([e, e]), 1); XCTAssertEqual(store.addEntries([e]), 0)
    }
    func testGoalDoesNotDoubleCountAssets() {
        var data = Ledger(); let a = Account(name: "Épargne", spaceID: data.spaces[0].id); data.accounts = [a]; data.balances = [Balance(accountID: a.id, month: Date().month, cents: 10000)]
        data.goals = [Goal(name: "Maison", target: 20000, deadline: Date(), accountIDs: [a.id, a.id]), Goal(name: "Auto", target: 20000, deadline: Date(), accountIDs: [a.id])]
        XCTAssertEqual(data.assets(), 10000); XCTAssertEqual(data.goalSaved(data.goals[0]), 10000)
    }
}
