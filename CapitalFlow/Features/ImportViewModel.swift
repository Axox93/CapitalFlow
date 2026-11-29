import Foundation
import Observation

struct ImportPlan: Identifiable, Sendable {
    let id = UUID()
    let text: String
    let accountID: UUID
    let engine: Engine
    let configuration: ExternalAI.Configuration?
    var batches: [String] { ExtractionBatching.batches(text) }
    init(source: String, accountID: UUID, engine: Engine, configuration: ExternalAI.Configuration? = nil) throws {
        let text = ExtractionBatching.normalized(source)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw AppError.invalid("Importez un document ou collez son texte avant de lancer l’extraction.") }
        guard text.count <= 500_000 else { throw AppError.invalid("Texte limité à 500 000 caractères. Divisez le relevé en plusieurs fichiers.") }
        if engine.external {
            guard let configuration, configuration.engine == engine else { throw AppError.invalid("Configuration du moteur externe manquante.") }
        }
        self.text = text; self.accountID = accountID; self.engine = engine; self.configuration = configuration
    }
}

@MainActor @Observable final class ImportViewModel {
    var source = "" {
        didSet { if source != oldValue { candidates = []; reviewed = false } }
    }
    var filename = ""
    var accountID: UUID?
    var candidates: [ImportCandidate] = []
    var isCSV = false
    var busy = false
    var notice = ""
    var reviewed = false
    var engine = Engine(rawValue: UserDefaults.standard.string(forKey: "engine") ?? "") ?? .apple

    func load(_ url: URL, ledger: Ledger) async {
        busy = true; candidates = []; reviewed = false; notice = "Téléchargement et lecture du document…"
        defer { busy = false }
        do {
            let result = try await DocumentReader.read(url)
            try Task.checkCancellation()
            source = ExtractionBatching.normalized(result.text); filename = result.filename; isCSV = result.isCSV
            prepare(ledger)
        } catch is CancellationError { notice = "Lecture annulée. Aucune transaction enregistrée." }
        catch { notice = "Import impossible : \(error.localizedDescription)" }
    }

    func prepare(_ ledger: Ledger) {
        reviewed = false; candidates = []
        guard let accountID else { notice = "Ajoutez ou sélectionnez d’abord un compte pour enregistrer vos dépenses."; return }
        do {
            candidates = isCSV ? try ImportService.csv(source, account: accountID, ledger: ledger) : ImportService.statement(source, account: accountID, ledger: ledger)
            notice = candidates.isEmpty ? "Le document est chargé. Aucune ligne complète reconnue avec les règles : choisissez un moteur IA pour les tableaux complexes et les tickets, ou corrigez le texte." : "\(candidates.count) lignes proposées avec les règles locales. Vérifiez le document original avant validation."
        } catch { notice = error.localizedDescription }
    }

    func plan() throws -> ImportPlan {
        guard let accountID else { throw AppError.invalid("Sélectionnez un compte avant l’extraction.") }
        return try ImportPlan(source: source, accountID: accountID, engine: engine, configuration: engine.external ? ExternalAI.Configuration.load(engine) : nil)
    }

    // External plans arrive here only after the explicit document approval in ImportView.
    func extract(_ plan: ImportPlan, ledger: Ledger) async {
        busy = true; reviewed = false
        defer { busy = false }
        do {
            if plan.engine == .rules { prepare(ledger); return }
            if plan.engine == .apple && !LocalAI.available { throw AppError.invalid(AppleIntelligenceState.current().description) }
            let batches = plan.batches
            var proposals: [ImportCandidate] = [], rejected = 0
            for (i, batch) in batches.enumerated() {
                try Task.checkCancellation()
                notice = "\(plan.engine.rawValue) · analyse du lot \(i + 1) / \(batches.count)…"
                let extracted: [ExtractedTransaction]
                if let configuration = plan.configuration { extracted = try await ExternalAI.extract(configuration: configuration, text: batch) }
                else { extracted = try await LocalAI.extract(batch) }
                try Task.checkCancellation()
                let verified = LocalAI.verified(extracted, source: batch, account: plan.accountID, ledger: ledger).filter { plan.text.contains($0.entry.label) }
                rejected += extracted.count - verified.count; proposals.append(contentsOf: verified)
            }
            candidates = ImportService.markDuplicates(proposals, existing: ledger.entries)
            notice = "\(candidates.count) propositions ; \(rejected) sans preuve textuelle exacte écartées. Vérifiez dates, signes, montants et sous-totaux avec le document original. Rien n’est enregistré avant votre validation."
        } catch is CancellationError { notice = "Analyse annulée. Aucun résultat partiel enregistré." }
        catch { notice = "Analyse interrompue : \(error.localizedDescription) Aucun résultat partiel ajouté. Les règles et la saisie manuelle restent disponibles." }
    }

    func categorize(_ ledger: Ledger) async {
        busy = true; reviewed = false; defer { busy = false }
        do {
            guard LocalAI.available else { throw AppError.invalid(AppleIntelligenceState.current().description) }
            for i in candidates.indices where !candidates[i].duplicate {
                let suggestion = try await LocalAI.category(merchant: candidates[i].entry.merchant, categories: ledger.categories.map(\.name))
                try Task.checkCancellation()
                if ledger.categories.contains(where: { $0.name == suggestion.category }) { candidates[i].entry.category = suggestion.category }
                candidates[i].needsReview = suggestion.uncertain
            }
        } catch { notice = "Catégorisation interrompue : \(error.localizedDescription) Vérifiez les catégories manuellement." }
    }
}
