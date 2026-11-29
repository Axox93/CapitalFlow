import XCTest
import SwiftData
@testable import CapitalFlow

final class CapitalFlowTests: XCTestCase {
    func testExactEuroParsing() {
        XCTAssertEqual(Money.parse("1 234,56 €"), 123456)
        XCTAssertEqual(Money.parse("0,10"), 10)
        XCTAssertEqual(Money.parse("-42.01"), -4201)
        XCTAssertEqual(Money.parse("+42,50"), 4250)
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
        let income = ImportService.statement("01/11/2026 Salaire +42,50", account: UUID(), ledger: Ledger())
        XCTAssertEqual(income.first?.entry.kind, .income); XCTAssertEqual(income.first?.entry.cents, 4250)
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
    func testPDFDetectedByContentWithoutPDFExtension() throws {
        let data = Data("%PDF-1.7\ninvalid".utf8)
        XCTAssertThrowsError(try DocumentReader.decode(data, filename: "releve.data"))
    }
    @MainActor func testProviderCopyWithGenericExtensionLoadsPDF() async throws {
        let data = ExportService.pdf(text: "01/11/2026 Magasin -42,50")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).data")
        defer { try? FileManager.default.removeItem(at: url) }
        try data.write(to: url)
        let document = try await DocumentReader.read(url)
        XCTAssertTrue(document.text.contains("Magasin")); XCTAssertFalse(document.isCSV)
    }
    func testCSVDetectedWithGenericProviderExtension() throws {
        let data = Data("date;libelle;montant\r\n01/11/2026;Magasin;-42,50".utf8)
        let document = try DocumentReader.decode(data, filename: "export.bin")
        XCTAssertTrue(document.isCSV)
        XCTAssertEqual(try ImportService.csv(document.text, account: UUID(), ledger: Ledger()).count, 1)
        XCTAssertThrowsError(try DocumentReader.decode(Data([0, 1, 2, 3]), filename: "unknown.bin"))
        XCTAssertThrowsError(try DocumentReader.decode(Data(), filename: "empty.csv"))
    }
    func testExternalJSONExtractionUsesSameSourceEvidence() throws {
        let json = #"{"transactions":[{"date":"01/11/2026","merchant":"Magasin","amount":"-42,50","source":"01/11/2026 Magasin -42,50","kind":"Dépense"},{"date":"01/11/2026","merchant":"Magasin","amount":"-99,00","source":"01/11/2026 Magasin -99,00","kind":"Dépense"}]}"#
        let extracted = try ExternalAI.decodeExtraction(json)
        let verified = LocalAI.verified(extracted, source: "01/11/2026 Magasin -42,50", account: UUID(), ledger: Ledger())
        XCTAssertEqual(verified.count, 1); XCTAssertEqual(verified[0].entry.cents, 4250)
        XCTAssertThrowsError(try ExternalAI.decodeExtraction(#"{"transactions":[{"amount":42.5}]}"#))
        XCTAssertThrowsError(try ExternalAI.content(from: Data(#"{"choices":[{"message":{"content":"{}"},"finish_reason":"length"}]}"#.utf8)))
        XCTAssertThrowsError(try ExternalAI.content(from: Data(#"{"choices":[{"message":{"content":"   "},"finish_reason":"stop"}]}"#.utf8)))
    }
    func testDeepSeekJSONRequestIsTextOnly() throws {
        let configuration = ExternalAI.Configuration(engine: .deepseek, endpoint: URL(string: Engine.deepseek.endpoint)!, model: "deepseek-flash", apiKey: "not-a-real-key")
        let request = try ExternalAI.request(configuration: configuration, system: "JSON uniquement", prompt: "01/11/2026 Magasin -42,50", json: true)
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
        XCTAssertEqual((body["response_format"] as? [String: String])?["type"], "json_object")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer not-a-real-key")
        XCTAssertNil(body["files"]); XCTAssertNil(body["tools"])
        let messages = try XCTUnwrap(body["messages"] as? [[String: String]])
        XCTAssertEqual(messages.last?["content"], "01/11/2026 Magasin -42,50")
    }
    @MainActor func testImportPlanFreezesTextAndProviderBeforeConsent() throws {
        let configuration = ExternalAI.Configuration(engine: .deepseek, endpoint: URL(string: Engine.deepseek.endpoint)!, model: "deepseek-flash", apiKey: "not-a-real-key")
        var draft = "date\r\nmontant"
        let plan = try ImportPlan(source: draft, accountID: UUID(), engine: .deepseek, configuration: configuration)
        draft = "Texte modifié"
        XCTAssertEqual(plan.text, "date\nmontant"); XCTAssertEqual(plan.configuration?.endpoint.host, "api.deepseek.com")
        XCTAssertThrowsError(try ImportPlan(source: draft, accountID: UUID(), engine: .deepseek))
    }
    func testExtractionBatchesBoundedAndPreserveBoundaryContext() {
        let text = (0..<100).map { "Ligne \($0) " + String(repeating: "x", count: 80) }.joined(separator: "\n")
        let batches = ExtractionBatching.batches(text, limit: 1000)
        XCTAssertGreaterThan(batches.count, 1)
        XCTAssertTrue(batches.allSatisfy { $0.count <= 1000 })
        for line in text.components(separatedBy: "\n") { XCTAssertTrue(batches.contains { $0.contains(line) }) }
        let long = ExtractionBatching.batches(String(repeating: "a", count: 3000), limit: 1000)
        XCTAssertEqual(long.count, 3); XCTAssertTrue(long.allSatisfy { $0.count <= 1000 })
    }
    @MainActor func testRulesProducePreviewWithoutChangingLedger() async throws {
        let storeData = Ledger()
        let model = ImportViewModel(); model.accountID = UUID(); model.source = "01/11/2026 Magasin -42,50"
        let plan = try ImportPlan(source: model.source, accountID: model.accountID!, engine: .rules)
        await model.extract(plan, ledger: storeData)
        XCTAssertEqual(model.candidates.count, 1); XCTAssertTrue(storeData.entries.isEmpty); XCTAssertFalse(model.reviewed)
    }
    @MainActor func testEditingDocumentInvalidatesPreviouslyApprovedPreview() {
        let model = ImportViewModel(); model.accountID = UUID(); model.source = "01/11/2026 Magasin -42,50"
        model.prepare(Ledger()); model.reviewed = true
        XCTAssertEqual(model.candidates.count, 1)
        model.source = "01/11/2026 Magasin -12,00"
        XCTAssertTrue(model.candidates.isEmpty); XCTAssertFalse(model.reviewed)
    }
}
