import Foundation
import Observation

struct ImportPlan: Identifiable, Sendable {
    let id = UUID()
    let text: String
    let accountID: UUID
    let engine: Engine
    let configuration: ExternalAI.Configuration?
    let photo: PreparedPhoto?
    let fallbackDate: Date?
    var batches: [String] { ExtractionBatching.batches(text) }
    init(source: String, accountID: UUID, engine: Engine, configuration: ExternalAI.Configuration? = nil, photo: PreparedPhoto? = nil, fallbackDate: Date? = nil) throws {
        let text = ExtractionBatching.normalized(source)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || photo != nil else { throw AppError.invalid("Importez un document ou une photo avant de lancer l’extraction.") }
        guard text.count <= 500_000 else { throw AppError.invalid("Texte limité à 500 000 caractères. Divisez le relevé en plusieurs fichiers.") }
        if engine.external {
            guard let configuration, configuration.engine == engine else { throw AppError.invalid("Configuration du moteur externe manquante.") }
        }
        if photo != nil {
            guard engine == .deepseek, let configuration, ["deepseek-flash", "deepseek-v4-flash-vision-exp"].contains(configuration.model) else { throw AppError.invalid("L’analyse directe de photo nécessite DeepSeek avec le modèle deepseek-flash.") }
        }
        self.text = text; self.accountID = accountID; self.engine = engine; self.configuration = configuration; self.photo = photo; self.fallbackDate = fallbackDate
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
    var photo: PreparedPhoto?
    var usePhotoForDeepSeek = true { didSet { candidates = []; reviewed = false } }
    var useFallbackDate = false { didSet { candidates = []; reviewed = false } }
    var fallbackDate = Date() { didSet { candidates = []; reviewed = false } }
    var rememberCategories = true
    var canExtract: Bool { accountID != nil && (!source.isEmpty || (engine == .deepseek && photo != nil && usePhotoForDeepSeek)) }
    var canValidate: Bool {
        let selected = candidates.filter { $0.selected && !$0.duplicate }
        return !busy && reviewed && !selected.isEmpty && selected.allSatisfy {
            (!$0.requiresImageConfirmation || $0.imageConfirmed) && (!$0.requiresSourceConfirmation || $0.sourceConfirmed)
        }
    }
    func candidateValue<Value>(_ id: UUID, _ keyPath: WritableKeyPath<ImportCandidate, Value>, fallback: Value) -> Value {
        candidates.first(where: { $0.id == id })?[keyPath: keyPath] ?? fallback
    }
    func setCandidateValue<Value>(_ id: UUID, _ keyPath: WritableKeyPath<ImportCandidate, Value>, value: Value) {
        guard let index = candidates.firstIndex(where: { $0.id == id }) else { return }
        candidates[index][keyPath: keyPath] = value
        if candidates[index].requiresImageConfirmation && (keyPath as AnyKeyPath) != (\ImportCandidate.imageConfirmed as AnyKeyPath) { candidates[index].imageConfirmed = false }
        if candidates[index].requiresSourceConfirmation && (keyPath as AnyKeyPath) != (\ImportCandidate.sourceConfirmed as AnyKeyPath) { candidates[index].sourceConfirmed = false }
        reviewed = false
    }

    func load(_ url: URL, ledger: Ledger) async {
        busy = true; candidates = []; reviewed = false; notice = "Téléchargement et lecture du document…"
        defer { busy = false }
        do {
            let result = try await DocumentReader.read(url)
            try Task.checkCancellation()
            accept(result, ledger: ledger)
        } catch is CancellationError { notice = "Lecture annulée. Aucune transaction enregistrée." }
        catch { notice = "Import impossible : \(error.localizedDescription)" }
    }
    private func accept(_ result: ImportedDocument, ledger: Ledger) {
        source = ExtractionBatching.normalized(result.text); filename = result.filename; isCSV = result.isCSV; photo = result.photo
        usePhotoForDeepSeek = true
        if !source.isEmpty { prepare(ledger) }
        else { notice = "Photo chargée. Le texte OCR est vide ; choisissez DeepSeek pour analyser directement l’image." }
    }
    func loadPhoto(_ data: Data, ledger: Ledger) async {
        busy = true; candidates = []; reviewed = false; notice = "Préparation de la photo et lecture locale…"
        defer { busy = false }
        do {
            let worker = Task.detached(priority: .userInitiated) { try DocumentReader.decode(data, filename: "Photo.jpg") }
            let result = try await withTaskCancellationHandler(operation: { try await worker.value }, onCancel: { worker.cancel() })
            try Task.checkCancellation(); accept(result, ledger: ledger)
        } catch { notice = "Lecture de photo interrompue : \(error.localizedDescription)" }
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
        return try ImportPlan(source: source, accountID: accountID, engine: engine, configuration: engine.external ? ExternalAI.Configuration.load(engine) : nil, photo: engine == .deepseek && usePhotoForDeepSeek ? photo : nil, fallbackDate: useFallbackDate ? fallbackDate : nil)
    }

    // External plans arrive here only after the explicit document approval in ImportView.
    func extract(_ plan: ImportPlan, ledger: Ledger) async {
        guard !busy else { return }
        busy = true; reviewed = false
        defer { busy = false }
        do {
            if plan.engine == .rules { prepare(ledger); return }
            if plan.engine == .apple && !LocalAI.available { throw AppError.invalid(AppleIntelligenceState.current().description) }
            if let photo = plan.photo, let configuration = plan.configuration {
                notice = "DeepSeek analyse la capture ou la photo…"
                let items = try await ExternalAI.extractPhoto(configuration: configuration, photo: photo, text: plan.text)
                try Task.checkCancellation()
                let proposed = PhotoExtraction.candidates(items, ocr: plan.text, account: plan.accountID, ledger: ledger, fallbackDate: plan.fallbackDate)
                candidates = ImportService.markDuplicates(proposed, existing: ledger.entries)
                notice = "\(candidates.count) opérations proposées depuis l’image ; \(items.count - proposed.count) sans date ou montant exploitable écartées. Vérifiez chaque opération sur l’image et confirmez-la individuellement. Aucun enregistrement automatique."
                return
            }
            let batches = plan.batches
            var proposals: [ImportCandidate] = [], rejected = 0
            for (i, batch) in batches.enumerated() {
                try Task.checkCancellation()
                notice = "\(plan.engine.rawValue) · analyse du lot \(i + 1) / \(batches.count)…"
                let extracted: [ExtractedTransaction]
                if let configuration = plan.configuration { extracted = try await ExternalAI.extract(configuration: configuration, text: batch) }
                else { extracted = try await LocalAI.extract(batch) }
                try Task.checkCancellation()
                let batchProposals = LocalAI.proposals(extracted, source: batch, account: plan.accountID, ledger: ledger)
                rejected += extracted.count - batchProposals.count; proposals.append(contentsOf: batchProposals)
            }
            candidates = ImportService.markDuplicates(proposals, existing: ledger.entries)
            let uncertain = candidates.filter { $0.requiresSourceConfirmation && !$0.duplicate }.count
            notice = "\(candidates.count) propositions, dont \(uncertain) incertaines à confirmer individuellement ; \(rejected) incomplètes ou illisibles écartées. L’absence de preuve OCR exacte ne masque plus les propositions. Vérifiez les valeurs avec le document original : l’IA peut se tromper. Rien n’est enregistré avant votre validation."
        } catch is CancellationError { notice = "Analyse annulée. Aucun résultat partiel enregistré." }
        catch { notice = "Analyse interrompue : \(error.localizedDescription) Aucun résultat partiel ajouté. Les règles et la saisie manuelle restent disponibles." }
    }

    func categorize(_ ledger: Ledger) async {
        guard !busy else { return }
        busy = true; reviewed = false; defer { busy = false }
        for i in candidates.indices { candidates[i].sourceConfirmed = false; candidates[i].imageConfirmed = false }
        do {
            guard LocalAI.available else { throw AppError.invalid(AppleIntelligenceState.current().description) }
            let ids = candidates.filter { !$0.duplicate }.map(\.id)
            for id in ids {
                guard let candidate = candidates.first(where: { $0.id == id }) else { continue }
                if let remembered = MerchantMemory.category(for: candidate.entry.merchant, in: ledger), let i = candidates.firstIndex(where: { $0.id == id }) {
                    candidates[i].entry.category = remembered; continue
                }
                let suggestion = try await LocalAI.category(merchant: candidate.entry.merchant, categories: ledger.categories.map(\.name))
                try Task.checkCancellation()
                guard let i = candidates.firstIndex(where: { $0.id == id }) else { continue }
                if ledger.categories.contains(where: { $0.name == suggestion.category }) { candidates[i].entry.category = suggestion.category }
                candidates[i].needsReview = suggestion.uncertain
            }
        } catch { notice = "Catégorisation interrompue : \(error.localizedDescription) Vérifiez les catégories manuellement." }
    }
}
