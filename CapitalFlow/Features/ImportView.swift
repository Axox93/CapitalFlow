import SwiftUI

struct ImportView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var model = ImportViewModel()
    @State private var filePicker = false
    @State private var addingAccount = false
    @State private var approval: ImportPlan?
    @State private var operation: Task<Void, Never>?
    @State private var appleReady = LocalAI.available

    var body: some View {
        @Bindable var model = model
        Form {
            documentSection
            extractionSection
            previewSection
            if !model.candidates.isEmpty { validationSection }
        }.navigationTitle("Importer et vérifier").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { operation?.cancel(); dismiss() } } }
            .presentationDragIndicator(.visible).interactiveDismissDisabled(model.busy)
            .onAppear { if model.accountID == nil { model.accountID = store.accounts.first?.id }; appleReady = LocalAI.available }
            .onChange(of: store.accounts.count) { _, _ in if model.accountID == nil { model.accountID = store.accounts.first?.id } }
            .onChange(of: model.accountID) { _, _ in model.candidates = []; model.reviewed = false }
            .onChange(of: scenePhase) { _, phase in if phase == .active { appleReady = LocalAI.available } }
            .onDisappear { operation?.cancel() }
            .sheet(isPresented: $filePicker) {
                DocumentPicker { result in
                    filePicker = false
                    switch result {
                    case .success(let url): operation = Task { await model.load(url, ledger: store.ledger) }
                    case .failure(let error): if !(error is CancellationError) { model.notice = error.localizedDescription }
                    }
                }.ignoresSafeArea()
            }
            .sheet(isPresented: $addingAccount) { NavigationStack { AccountEditor() }.presentationDragIndicator(.visible) }
            .sheet(item: $approval) { plan in
                NavigationStack {
                    ExternalImportApprovalView(plan: plan) {
                        approval = nil
                        operation = Task { await model.extract(plan, ledger: store.ledger) }
                    }
                }.presentationDragIndicator(.visible)
            }
    }

    private var documentSection: some View {
        @Bindable var model = model
        return Section("Document") {
            if store.accounts.isEmpty {
                Text("Créez d’abord le compte bancaire auquel rattacher les transactions.")
                Button("Ajouter un compte", systemImage: "plus.circle") { addingAccount = true }.accessibilityIdentifier("import.addAccount")
            } else {
                Picker("Compte concerné", selection: $model.accountID) { ForEach(store.accounts) { Text($0.name).tag(Optional($0.id)) } }.disabled(model.busy)
            }
            Button("Choisir dans Fichiers ou Drive", systemImage: "paperclip") { filePicker = true }
                .disabled(model.busy || model.accountID == nil).accessibilityIdentifier("import.chooseFile")
            Text("PDF, photo, capture d’écran, CSV, TSV ou texte. Les fichiers Drive et iCloud sont copiés localement avant lecture. Si le fournisseur ne répond pas, téléchargez d’abord le fichier dans l’app Fichiers.").font(.caption).foregroundStyle(.secondary)
            if !model.filename.isEmpty { Label(model.filename, systemImage: "doc.text").font(.caption) }
            if model.busy { ProgressView(); Button("Annuler le traitement", role: .cancel) { operation?.cancel() } }
            if !model.notice.isEmpty { Text(model.notice).font(.caption).accessibilityIdentifier("import.notice") }
        }
    }

    private var extractionSection: some View {
        @Bindable var model = model
        return Section("Extraire les dépenses") {
            TextEditor(text: $model.source).frame(minHeight: 150).disabled(model.busy).accessibilityIdentifier("import.source")
            Toggle("Texte au format CSV / TSV", isOn: $model.isCSV).disabled(model.busy)
            Picker("Moteur d’extraction", selection: $model.engine) { ForEach(Engine.allCases) { Text($0.rawValue).tag($0) } }.disabled(model.busy).accessibilityIdentifier("import.engine")
            if model.engine == .apple {
                NavigationLink(appleReady ? "Apple Intelligence : disponible" : "Activer ou configurer Apple Intelligence") { AppleIntelligenceSetupView() }
                Text(AppleIntelligenceState.current().description).font(.caption).foregroundStyle(.secondary)
            }
            if model.engine.external {
                NavigationLink("Configurer la clé API et le modèle") { SettingsView(initialEngine: model.engine) }
                Text("L’extraction externe est facultative. Le texte du document sera présenté avant tout envoi. Le PDF et l’image restent sur l’iPhone.").font(.caption).foregroundStyle(.secondary)
            }
            Button(model.engine.external ? "Préparer l’envoi à \(model.engine.rawValue)…" : model.engine == .rules ? "Extraire avec les règles" : "Extraire avec Apple Intelligence") { startExtraction() }
                .disabled(model.busy || model.source.isEmpty || model.accountID == nil).accessibilityIdentifier("import.extract")
            Button("Utiliser seulement les règles locales") { model.prepare(store.ledger) }.disabled(model.busy || model.source.isEmpty || model.accountID == nil)
        }
    }

    private var previewSection: some View {
        @Bindable var model = model
        return Section("Aperçu (\(model.candidates.count))") {
            ForEach($model.candidates) { $candidate in
                VStack(alignment: .leading, spacing: 8) {
                    Toggle(isOn: $candidate.selected) { Text(candidate.entry.merchant).bold() }.disabled(candidate.duplicate || model.busy)
                    HStack { Text(candidate.entry.date.formatted(date: .numeric, time: .omitted)); Spacer(); Text(store.money(candidate.entry.cents)) }.font(.caption)
                    Picker("Type", selection: $candidate.entry.kind) { ForEach(TransactionKind.allCases) { Text($0.rawValue).tag($0) } }.disabled(model.busy)
                    Picker("Catégorie", selection: $candidate.entry.category) { ForEach(store.ledger.categories) { Text($0.name).tag($0.name) } }.disabled(model.busy)
                    if candidate.duplicate { Label("Doublon exclu", systemImage: "doc.on.doc").foregroundStyle(.orange) }
                    else { Label("Vérifiez date, montant, signe et catégorie", systemImage: "checklist").font(.caption).foregroundStyle(.secondary) }
                    DisclosureGroup("Texte source") { Text(candidate.entry.label).font(.caption).textSelection(.enabled) }
                }
            }
        }
    }

    private var validationSection: some View {
        @Bindable var model = model
        return Section {
            Button("Suggérer les catégories avec Apple Intelligence") { operation = Task { await model.categorize(store.ledger) } }.disabled(model.busy || !appleReady)
            Toggle("J’ai vérifié dates, montants, types et catégories", isOn: $model.reviewed).disabled(model.busy)
            Button("Valider \(model.candidates.filter { $0.selected && !$0.duplicate }.count) transactions") {
                let selected = model.candidates.filter { $0.selected && !$0.duplicate }.map(\.entry)
                guard selected.allSatisfy({ entry in store.ledger.accounts.contains { $0.id == entry.accountID } }) else { model.notice = "Le compte n’existe plus. Sélectionnez un compte et recommencez."; return }
                let count = store.addEntries(selected)
                if store.error == nil {
                    for entry in selected { store.learn(merchant: entry.merchant, category: entry.category) }
                    model.notice = "\(count) transactions enregistrées."; model.candidates = []; model.reviewed = false
                }
            }.disabled(!model.reviewed || model.busy).accessibilityIdentifier("import.validate")
        }
    }

    private func startExtraction() {
        do {
            if model.engine == .rules { model.prepare(store.ledger); return }
            let plan = try model.plan()
            if plan.engine.external { approval = plan }
            else { operation = Task { await model.extract(plan, ledger: store.ledger) } }
        } catch { model.notice = error.localizedDescription }
    }
}

private struct ExternalImportApprovalView: View {
    @Environment(\.dismiss) private var dismiss
    let plan: ImportPlan
    var approve: () -> Void
    var body: some View {
        Form {
            Section("Destinataire") {
                LabeledContent("Moteur", value: plan.engine.rawValue)
                LabeledContent("Serveur", value: plan.configuration?.endpoint.host ?? "")
                LabeledContent("Modèle", value: plan.configuration?.model ?? "")
                LabeledContent("Lots", value: "\(plan.batches.count)")
            }
            Section("Texte qui sera envoyé") {
                Text("\(plan.text.count) caractères. Le texte peut contenir votre identité, des numéros de compte et des montants. Vous pouvez annuler pour le modifier ou le masquer dans l’écran précédent.").font(.caption)
                ScrollView { Text(plan.text).font(.caption.monospaced()).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }.frame(height: 220)
            }
            Section {
                Text("Aucun envoi n’a encore eu lieu. Autoriser lance l’analyse de ces lots chez ce fournisseur. Ses conditions et frais éventuels s’appliquent. Aucune transaction ne sera enregistrée sans une seconde validation de l’aperçu.").font(.subheadline)
                Button("Autoriser cet envoi et extraire") { approve() }.accessibilityIdentifier("import.authorizeExternal")
                Button("Annuler", role: .cancel) { dismiss() }
            }
        }.navigationTitle("Autoriser l’envoi ?").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } } }
    }
}
