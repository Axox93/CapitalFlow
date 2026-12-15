import SwiftUI
import PhotosUI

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
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var photoReview = false
    @State private var savedConfirmation = false
    @FocusState private var sourceFocused: Bool
    private let bankCSV: String?
    private let bankImportName: String?

    init(bankCSV: String? = nil, bankAccountID: UUID? = nil, bankImportName: String? = nil) {
        self.bankCSV = bankCSV
        self.bankImportName = bankImportName
        let initial = ImportViewModel()
        initial.accountID = bankAccountID
        _model = State(initialValue: initial)
    }

    var body: some View {
        @Bindable var model = model
        Form {
            documentSection
            extractionSection
            previewSection
            if !model.candidates.isEmpty { validationSection }
        }.navigationTitle("Importer et vérifier").navigationBarTitleDisplayMode(.inline).scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Fermer") { operation?.cancel(); dismiss() } }
                ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("Terminer la saisie") { sourceFocused = false }.accessibilityIdentifier("import.finishEditing") }
            }
            .presentationDragIndicator(.visible).interactiveDismissDisabled(model.busy)
            .onAppear {
                if model.accountID == nil { model.accountID = store.accounts.first?.id }
                if let bankCSV, model.filename.isEmpty {
                    model.filename = bankImportName ?? "Import bancaire"
                    model.source = bankCSV
                    model.isCSV = true
                    model.prepare(store.ledger)
                }
                appleReady = LocalAI.available
            }
            .onChange(of: store.accounts.count) { _, _ in if model.accountID == nil { model.accountID = store.accounts.first?.id } }
            .onChange(of: model.accountID) { _, _ in model.candidates = []; model.reviewed = false }
            .onChange(of: scenePhase) { _, phase in if phase == .active { appleReady = LocalAI.available } }
            .onDisappear { operation?.cancel() }
            .onChange(of: selectedPhoto) { _, item in
                guard let item else { return }
                model.busy = true
                operation = Task {
                    defer { model.busy = false; selectedPhoto = nil }
                    do { if let data = try await item.loadTransferable(type: Data.self) { await model.loadPhoto(data, ledger: store.ledger) } }
                    catch { model.notice = "Photo inaccessible : \(error.localizedDescription)" }
                }
            }
            .alert("Dépenses enregistrées", isPresented: $savedConfirmation) { Button("Continuer", role: .cancel) {} } message: { Text(model.notice) }
            .sheet(isPresented: $photoReview) { if let photo = model.photo { NavigationStack { PhotoReviewView(photo: photo) } } }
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
            if bankImportName == "Revolut" {
                Text("Dans Revolut, générez le relevé PDF pour la devise et la période souhaitées, puis choisissez-le ici.").font(.caption)
            }
            if store.accounts.isEmpty {
                Text("Créez d’abord le compte bancaire auquel rattacher les transactions.")
                Button("Ajouter un compte", systemImage: "plus.circle") { addingAccount = true }.accessibilityIdentifier("import.addAccount")
            } else {
                Picker("Compte concerné", selection: $model.accountID) { ForEach(store.accounts) { Text($0.name).tag(Optional($0.id)) } }.disabled(model.busy)
            }
            Button("Choisir dans Fichiers ou Drive", systemImage: "paperclip") { filePicker = true }
                .disabled(model.busy || model.accountID == nil).accessibilityIdentifier("import.chooseFile")
            PhotosPicker(selection: $selectedPhoto, matching: .images) { Label("Choisir une photo ou une capture", systemImage: "photo") }.disabled(model.busy || model.accountID == nil).accessibilityIdentifier("import.choosePhoto")
            Text("PDF, photo, capture d’écran, CSV, TSV ou texte. Les fichiers Drive et iCloud sont copiés localement avant lecture. Si le fournisseur ne répond pas, téléchargez d’abord le fichier dans l’app Fichiers.").font(.caption).foregroundStyle(.secondary)
            if !model.filename.isEmpty { Label(model.filename, systemImage: "doc.text").font(.caption) }
            if model.photo != nil {
                Button("Revoir ou agrandir la photo") { photoReview = true }
                Button("Retirer la photo et garder le texte", role: .destructive) { model.photo = nil; model.candidates = []; model.reviewed = false }.disabled(model.busy)
            }
            if model.busy { ProgressView(); Button("Annuler le traitement", role: .cancel) { operation?.cancel() } }
            if !model.notice.isEmpty { Text(model.notice).font(.caption).accessibilityIdentifier("import.notice") }
        }
    }

    private var extractionSection: some View {
        @Bindable var model = model
        return Section("Extraire les dépenses") {
            TextEditor(text: $model.source).focused($sourceFocused).autocorrectionDisabled().textInputAutocapitalization(.never).frame(minHeight: 150).disabled(model.busy).accessibilityIdentifier("import.source")
            Toggle("Texte au format CSV / TSV", isOn: $model.isCSV).disabled(model.busy).accessibilityIdentifier("import.csv")
            Picker("Moteur d’extraction", selection: $model.engine) { ForEach(Engine.allCases) { Text($0.rawValue).tag($0) } }.disabled(model.busy).accessibilityIdentifier("import.engine")
            if model.engine == .apple {
                NavigationLink(appleReady ? "Apple Intelligence : disponible" : "Activer ou configurer Apple Intelligence") { AppleIntelligenceSetupView() }
                Text(AppleIntelligenceState.current().description).font(.caption).foregroundStyle(.secondary)
            }
            if model.engine.external {
                NavigationLink("Configurer la clé API et le modèle") { SettingsView(initialEngine: model.engine) }
                Text(model.engine == .deepseek && model.photo != nil && model.usePhotoForDeepSeek ? "DeepSeek peut recevoir cette image après votre autorisation explicite. Vérifiez-la avant l’envoi : modifier le texte OCR ne masque pas les informations visibles sur la photo." : "Seul le texte approuvé sera envoyé ; aucune image ni aucun PDF n’est transmis dans ce mode.").font(.caption).foregroundStyle(.secondary)
            }
            if model.photo != nil && model.engine == .deepseek {
                Toggle("Analyser directement l’image avec DeepSeek", isOn: $model.usePhotoForDeepSeek).disabled(model.busy)
                Toggle("Choisir une date pour les opérations sans date complète", isOn: $model.useFallbackDate).disabled(model.busy)
                if model.useFallbackDate { DatePicker("Date choisie", selection: $model.fallbackDate, displayedComponents: .date).disabled(model.busy) }
            }
            Button(model.engine.external ? "Préparer l’envoi à \(model.engine.rawValue)…" : model.engine == .rules ? "Extraire avec les règles" : "Extraire avec Apple Intelligence") { startExtraction() }
                .disabled(model.busy || !model.canExtract).accessibilityIdentifier("import.extract")
            Button("Utiliser seulement les règles locales") { sourceFocused = false; model.prepare(store.ledger) }.disabled(model.busy || model.source.isEmpty || model.accountID == nil)
        }
    }

    private var previewSection: some View {
        @Bindable var model = model
        return Section("Aperçu (\(model.candidates.count))") {
            ForEach(model.candidates) { candidate in
                VStack(alignment: .leading, spacing: 8) {
                    Toggle(isOn: candidateBinding(candidate.id, \.selected, fallback: candidate.selected)) { Text(candidate.entry.merchant).bold() }.disabled(candidate.duplicate || model.busy)
                    HStack { Text(candidate.entry.date.formatted(date: .numeric, time: .omitted)); Spacer(); Text(store.money(candidate.entry.cents)) }.font(.caption)
                    Picker("Type", selection: candidateBinding(candidate.id, \.entry.kind, fallback: candidate.entry.kind)) { ForEach(TransactionKind.allCases) { Text($0.rawValue).tag($0) } }.disabled(model.busy)
                    Picker("Catégorie", selection: candidateBinding(candidate.id, \.entry.category, fallback: candidate.entry.category)) { ForEach(store.ledger.categories) { Text($0.name).tag($0.name) } }.disabled(model.busy).accessibilityIdentifier("import.category.\(candidate.id)")
                    if let remembered = MerchantMemory.category(for: candidate.entry.merchant, in: store.ledger) { Label("Catégorie mémorisée : \(remembered)", systemImage: "brain.head.profile").font(.caption).foregroundStyle(Theme.green) }
                    if candidate.requiresImageConfirmation && !candidate.duplicate {
                        DatePicker("Date de l’opération", selection: candidateBinding(candidate.id, \.entry.date, fallback: candidate.entry.date), displayedComponents: .date).disabled(model.busy)
                        Toggle("J’ai vérifié cette opération sur l’image", isOn: candidateBinding(candidate.id, \.imageConfirmed, fallback: candidate.imageConfirmed)).disabled(model.busy)
                    }
                    if candidate.requiresSourceConfirmation && !candidate.duplicate {
                        Label("Proposition incertaine : preuve textuelle exacte absente", systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
                        Text("L’IA a proposé ces valeurs sans pouvoir les retrouver exactement dans le texte OCR. Comparez-les à la photo ou au document, corrigez-les ou désélectionnez cette opération.").font(.caption)
                        TextField("Commerçant à vérifier", text: candidateBinding(candidate.id, \.entry.merchant, fallback: candidate.entry.merchant)).disabled(model.busy)
                        DatePicker("Date à vérifier", selection: candidateBinding(candidate.id, \.entry.date, fallback: candidate.entry.date), displayedComponents: .date).disabled(model.busy)
                        NavigationLink("Corriger le montant") {
                            ImportAmountEditor(cents: candidateBinding(candidate.id, \.entry.cents, fallback: candidate.entry.cents))
                        }.disabled(model.busy)
                        Toggle("J’ai vérifié cette proposition sur le document original", isOn: candidateBinding(candidate.id, \.sourceConfirmed, fallback: candidate.sourceConfirmed)).disabled(model.busy).accessibilityIdentifier("import.confirmUncertain")
                    }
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
            Toggle("Mémoriser mes catégories pour les prochains imports", isOn: $model.rememberCategories).disabled(model.busy)
            Toggle("J’ai vérifié dates, montants, types et catégories", isOn: $model.reviewed).disabled(model.busy).accessibilityIdentifier("import.reviewed")
            Button("Valider \(model.candidates.filter { $0.selected && !$0.duplicate }.count) transactions") { saveImport() }.disabled(!model.canValidate).accessibilityIdentifier("import.validate")
        }
    }
    private func candidateBinding<Value>(_ id: UUID, _ keyPath: WritableKeyPath<ImportCandidate, Value>, fallback: Value) -> Binding<Value> {
        Binding(get: { model.candidateValue(id, keyPath, fallback: fallback) }, set: { value in model.setCandidateValue(id, keyPath, value: value) })
    }
    private func saveImport() {
        guard model.canValidate else { return }
        model.busy = true; defer { model.busy = false }
        let selected = model.candidates.filter { $0.selected && !$0.duplicate }.map(\.entry)
        let count = store.commitImport(selected, rememberCategories: model.rememberCategories)
        if store.error == nil {
            model.candidates = []; model.reviewed = false
            model.notice = "\(count) transactions enregistrées. Vous pouvez importer un autre document ou fermer cet écran."
            savedConfirmation = true
        }
    }

    private func startExtraction() {
        sourceFocused = false
        do {
            if model.engine == .rules { model.prepare(store.ledger); return }
            let plan = try model.plan()
            if plan.engine.external { approval = plan }
            else { operation = Task { await model.extract(plan, ledger: store.ledger) } }
        } catch { model.notice = error.localizedDescription }
    }
}

private struct ImportAmountEditor: View {
    @Binding var cents: Int64
    @State private var amount = ""
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        Form {
            AmountField(title: "Montant positif (€)", text: $amount)
            Button("Appliquer le montant") {
                if let value = Money.parse(amount), value > 0 { cents = value; dismiss() }
            }.disabled((Money.parse(amount) ?? 0) <= 0)
        }.navigationTitle("Vérifier le montant")
            .onAppear { amount = NSDecimalNumber(decimal: Decimal(cents) / 100).stringValue }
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
                LabeledContent("Lots", value: "\(plan.photo == nil ? plan.batches.count : 1)")
            }
            if let photo = plan.photo {
                Section("Image qui sera envoyée à DeepSeek") {
                    if let image = UIImage(data: photo.jpegData) { Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 260) }
                    NavigationLink("Agrandir et vérifier l’image") { PhotoReviewView(photo: photo) }
                    Text("Cette image entière sera transmise, y compris les noms, soldes et numéros visibles. Modifier le texte ci-dessous ne masque pas l’image. Annulez pour retoucher votre capture, ou choisissez le mode texte uniquement.").font(.caption)
                }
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

struct PhotoReviewView: View {
    @Environment(\.dismiss) private var dismiss
    let photo: PreparedPhoto
    @State private var zoom = 1.0
    var body: some View {
        VStack {
            GeometryReader { geometry in
                ScrollView([.horizontal, .vertical]) {
                    if let image = UIImage(data: photo.jpegData) {
                        Image(uiImage: image).resizable().frame(width: geometry.size.width * CGFloat(zoom), height: geometry.size.width * CGFloat(zoom) * CGFloat(photo.height) / CGFloat(max(1, photo.width)))
                    }
                }
            }
            HStack { Image(systemName: "minus.magnifyingglass"); Slider(value: $zoom, in: 1...5); Image(systemName: "plus.magnifyingglass") }.padding()
        }.navigationTitle("Vérifier l’image").navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fermer") { dismiss() } } }
    }
}
