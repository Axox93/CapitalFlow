import SwiftUI
import UniformTypeIdentifiers
import LocalAuthentication
import UserNotifications

struct SettingsView: View {
    var initialEngine: Engine? = nil
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var appleStatus = AppleIntelligenceState.current()
    @State private var appliedInitialEngine = false
    @AppStorage("appearance") private var appearance = "auto"
    @AppStorage("faceID") private var faceID = false
    @AppStorage("engine") private var engine = Engine.apple.rawValue
    @AppStorage("customEndpoint") private var endpoint = ""
    @AppStorage("reminderDay") private var day = 1
    @AppStorage("reminderHour") private var hour = 19
    @AppStorage("reminderEnabled") private var reminder = false
    @AppStorage("widgetEnabled") private var widgetEnabled = false
    @State private var key = ""
    @State private var model = ""
    @State private var document: DataDocument?
    @State private var exporting = false
    @State private var restoring = false
    @State private var restoreData: Data?
    @State private var confirmRestore = false
    @State private var deleting = false
    @State private var notice = ""
    @State private var exportType = UTType.json
    @State private var cloudBusy = false
    @State private var cloudUpload = false
    @State private var cloudDelete = false
    private var selected: Engine { Engine(rawValue: engine) ?? .apple }
    var body: some View {
        @Bindable var store = store
        Form {
            Section("Apparence et confidentialité") {
                Picker("Mode", selection: $appearance) { Text("Automatique").tag("auto"); Text("Clair").tag("light"); Text("Sombre").tag("dark") }
                Toggle("Masquer les montants", isOn: $store.hidden)
                Toggle("Verrouillage Face ID / code appareil", isOn: $faceID).onChange(of: faceID) { _, value in if value { var error: NSError?; if !LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) { faceID = false; notice = error?.localizedDescription ?? "Configurez un code de verrouillage sur l’iPhone." } } }
                Toggle("Mode démonstration (données isolées)", isOn: Binding(get: { store.demo }, set: { store.setDemo($0) }))
            }
            Section("Intelligence artificielle") {
                Picker("Moteur", selection: $engine) { ForEach(Engine.allCases) { Text($0.rawValue).tag($0.rawValue) } }.onChange(of: engine) { _, _ in loadEngine() }
                Text(appleStatus.description).font(.caption)
                NavigationLink("Activer ou configurer Apple Intelligence") { AppleIntelligenceSetupView() }.accessibilityIdentifier("settings.appleIntelligence")
                if selected.external {
                    SecureField("Clé API (Keychain)", text: $key).textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("Identifiant du modèle", text: $model).textInputAutocapitalization(.never).autocorrectionDisabled()
                    if selected == .custom { TextField("URL HTTPS compatible OpenAI", text: $endpoint).textInputAutocapitalization(.never).autocorrectionDisabled() }
                    Button("Enregistrer les accès") { do { try Keychain.write(key, name: engine); UserDefaults.standard.set(model, forKey: "model-\(engine)"); notice = "Clé conservée dans le trousseau local." } catch { notice = error.localizedDescription } }
                    Text("Cette clé permet la conversation et l’extraction des dépenses. Chaque envoi exige votre autorisation dans l’assistant ou l’écran d’import. Les fournisseurs externes peuvent être payants.").font(.caption)
                }
            }
            Section("Organisation") { NavigationLink("Catégories et sous-catégories") { CategoriesView() }; NavigationLink("Commerçants mémorisés") { MerchantRulesView() }; NavigationLink("Espaces financiers") { SpacesView() } }
            Section("Rappel mensuel") {
                Toggle("Activer le rappel", isOn: $reminder); Stepper("Jour du mois : \(day)", value: $day, in: 1...28); Stepper("Heure : \(hour) h", value: $hour, in: 0...23)
                Button("Appliquer le rappel") { Task { do { try await Notifications.reminder(day: day, hour: hour, enabled: reminder); notice = "Rappel mis à jour." } catch { notice = error.localizedDescription } } }
            }
            Section("Données locales") {
                Button("Sauvegarder toutes les données (JSON)") { do { document = DataDocument(data: try store.backup()); exportType = .json; exporting = true } catch { notice = error.localizedDescription } }
                Button("Restaurer une sauvegarde JSON") { restoring = true }
                Button("Exporter les transactions (CSV)") { document = DataDocument(data: ExportService.csv(store.ledger)); exportType = .commaSeparatedText; exporting = true }
                Text("Les exports contiennent des données financières en clair : choisissez un emplacement privé. Aucune clé API n’est exportée. Le stockage SwiftData reste sur cet iPhone, protégé par iOS.").font(.caption)
                Button("Supprimer toutes mes données", role: .destructive) { deleting = true }
            }
            Section("Widget facultatif") {
                Toggle("Autoriser l’affichage du patrimoine sur le widget", isOn: $widgetEnabled).onChange(of: widgetEnabled) { _, value in WidgetSnapshot.publish(store.ledger, enabled: value && !store.demo, hidden: store.hidden) }
                Text("Le widget affiche le patrimoine global. Le masquage des montants efface son aperçu partagé. L’App Group doit être activé dans le projet signé.").font(.caption)
            }
            Section("iCloud facultatif · transfert manuel") {
                Text("Envoyez ou récupérez un instantané complet dans votre base CloudKit privée. Il remplace les données de destination, sans fusion automatique. Nécessite le conteneur iCloud et la signature Apple configurés dans Xcode.").font(.caption)
                Button("Envoyer une sauvegarde vers iCloud") { cloudUpload = true }.disabled(cloudBusy || store.demo)
                Button("Récupérer la sauvegarde iCloud") { Task { cloudBusy = true; defer { cloudBusy = false }; do { restoreData = try await CloudBackup.download(); confirmRestore = true } catch { notice = "iCloud : \(error.localizedDescription)" } } }.disabled(cloudBusy || store.demo)
                Button("Supprimer la sauvegarde iCloud", role: .destructive) { cloudDelete = true }.disabled(cloudBusy)
                if cloudBusy { ProgressView() }
            }
            if !notice.isEmpty { Section { Text(notice).font(.caption) } }
            Section { Text("CapitalFlow · iOS 26\nAucun serveur obligatoire. Les suggestions de l’assistant ne sont pas des garanties de résultat.").font(.caption).foregroundStyle(.secondary) }
        }.navigationTitle("Réglages").presentationDragIndicator(.visible).scrollDismissesKeyboard(.interactively).toolbar { ToolbarItem(placement: .confirmationAction) { Button("Terminer") { dismiss() } } }.onAppear {
            if !appliedInitialEngine { if let initialEngine { engine = initialEngine.rawValue }; appliedInitialEngine = true }
            loadEngine(); appleStatus = .current()
        }.onChange(of: scenePhase) { _, phase in if phase == .active { appleStatus = .current() } }
            .confirmationDialog("Envoyer toutes les données financières et conversations vers votre iCloud privé et remplacer la sauvegarde distante ?", isPresented: $cloudUpload, titleVisibility: .visible) { Button("Autoriser cet envoi vers iCloud") { Task { cloudBusy = true; defer { cloudBusy = false }; do { try await CloudBackup.upload(store.backup()); notice = "Sauvegarde envoyée dans votre iCloud privé." } catch { notice = "iCloud : \(error.localizedDescription)" } } } }
            .confirmationDialog("Supprimer définitivement la sauvegarde CapitalFlow de votre iCloud privé ?", isPresented: $cloudDelete, titleVisibility: .visible) { Button("Supprimer de iCloud", role: .destructive) { Task { cloudBusy = true; defer { cloudBusy = false }; do { try await CloudBackup.remove(); notice = "Sauvegarde iCloud supprimée." } catch { notice = error.localizedDescription } } } }
            .fileExporter(isPresented: $exporting, document: document, contentType: exportType, defaultFilename: exportType == .json ? "CapitalFlow-sauvegarde" : "CapitalFlow-transactions") { result in if case .failure(let e) = result { notice = e.localizedDescription } }
            .fileImporter(isPresented: $restoring, allowedContentTypes: [.json]) { result in do { let url = try result.get(); let access = url.startAccessingSecurityScopedResource(); defer { if access { url.stopAccessingSecurityScopedResource() } }; guard (try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) <= 50_000_000 else { throw AppError.invalid("Sauvegarde limitée à 50 Mo.") }; restoreData = try Data(contentsOf: url); confirmRestore = true } catch { notice = error.localizedDescription } }
            .confirmationDialog("Remplacer les données actuelles par cette sauvegarde ?", isPresented: $confirmRestore, titleVisibility: .visible) { Button("Restaurer et remplacer", role: .destructive) { do { if let restoreData { try store.restore(restoreData); notice = "Sauvegarde restaurée." } } catch { notice = error.localizedDescription }; restoreData = nil } }
            .confirmationDialog("Effacer comptes, transactions, historiques et conversations sur cet appareil ?", isPresented: $deleting, titleVisibility: .visible) { Button("Tout effacer", role: .destructive) {
                store.setDemo(false)
                if store.update({ $0 = Ledger() }) {
                    for e in Engine.allCases { try? Keychain.write("", name: e.rawValue) }
                    for bank in ["boursorama", "fortuneo", "hellobank"] {
                        try? Keychain.write("", name: SavedBankLogin.key(bank))
                        if BankRuntime.available {
                            Task { _ = try? await BankRuntime.shared.request(BankRequest(action: "reset", bank: bank)) }
                        }
                    }
                    UNUserNotificationCenter.current().removeAllPendingNotificationRequests(); UNUserNotificationCenter.current().removeAllDeliveredNotifications()
                    store.spaceID = nil; notice = "Données locales effacées. Supprimez séparément vos exports et sauvegardes éventuels."
                }
            } }
    }
    private func loadEngine() { key = Keychain.read(engine); model = selected.configuredModel }
}

struct CategoriesView: View {
    @Environment(Store.self) private var store
    @State private var name = ""
    @State private var parent = "Aucune"
    @State private var editing: UUID?
    var body: some View {
        List {
            ForEach(store.ledger.categories) { c in
                HStack { VStack(alignment: .leading) { Text(c.name); if let parent = c.parent { Text(parent).font(.caption).foregroundStyle(.secondary) } }; Spacer(); Button("Modifier", systemImage: "pencil") { editing = c.id; name = c.name; parent = c.parent ?? "Aucune" }.labelStyle(.iconOnly) }.swipeActions {
                    if c.name != "Autres" { Button("Supprimer", role: .destructive) { remove(c) } }
                }
            }
            Section(editing == nil ? "Nouvelle catégorie" : "Modifier") {
                TextField("Nom", text: $name)
                Picker("Catégorie parente", selection: $parent) { Text("Aucune").tag("Aucune"); ForEach(store.ledger.categories.filter { $0.parent == nil && $0.id != editing }) { Text($0.name).tag($0.name) } }
                Button("Enregistrer") {
                    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !store.ledger.categories.contains(where: { $0.name.normalized == trimmed.normalized && $0.id != editing }) else { return }
                    store.update { data in
                        if let i = data.categories.firstIndex(where: { $0.id == editing }) {
                            let old = data.categories[i].name
                            if old == "Autres" { return }
                            data.categories[i].name = trimmed; data.categories[i].parent = parent == "Aucune" ? nil : parent
                            for j in data.entries.indices where data.entries[j].category == old { data.entries[j].category = trimmed }
                            for j in data.rules.indices where data.rules[j].category == old { data.rules[j].category = trimmed }
                            for j in data.budgets.indices where data.budgets[j].category == old { data.budgets[j].category = trimmed }
                            for j in data.categories.indices where data.categories[j].parent == old { data.categories[j].parent = trimmed }
                        } else { data.categories.append(Category(name: trimmed, parent: parent == "Aucune" ? nil : parent)) }
                    }; name = ""; editing = nil; parent = "Aucune"
                }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }.navigationTitle("Catégories").iPhoneBackNavigation()
    }
    private func remove(_ c: Category) {
        store.update { data in
            data.categories.removeAll { $0.id == c.id }
            for i in data.entries.indices where data.entries[i].category == c.name { data.entries[i].category = "Autres" }
            data.rules.removeAll { $0.category == c.name }; data.budgets.removeAll { $0.category == c.name }
            for i in data.categories.indices where data.categories[i].parent == c.name { data.categories[i].parent = nil }
        }
    }
}
struct SpacesView: View {
    @Environment(Store.self) private var store
    @State private var name = ""
    var body: some View {
        List {
            ForEach(store.ledger.spaces) { s in
                Text(s.name).swipeActions { if store.ledger.spaces.count > 1 && !store.ledger.accounts.contains(where: { $0.spaceID == s.id }) && !store.ledger.debts.contains(where: { $0.spaceID == s.id }) { Button("Supprimer", role: .destructive) { store.update { $0.spaces.removeAll { $0.id == s.id }; $0.budgets.removeAll { $0.spaceID == s.id }; $0.subscriptions.removeAll { $0.spaceID == s.id } }; if store.spaceID == s.id { store.spaceID = nil } } } }
            }
            TextField("Nouvel espace financier", text: $name)
            Button("Créer l’espace") { if store.update({ $0.spaces.append(Space(name: name)) }) { name = "" } }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Text("Sélectionnez l’espace actif depuis l’accueil. Pour supprimer un espace, déplacez ou supprimez d’abord ses comptes et ses crédits.").font(.caption)
        }.navigationTitle("Espaces financiers").iPhoneBackNavigation()
    }
}
struct ReportView: View {
    @Environment(Store.self) private var store
    @State private var month = Date().month
    @State private var exporting = false
    @State private var document: DataDocument?
    @State private var analysis = ""
    @State private var busy = false
    private var report: String { FinancialFacts.report(store.ledger, month: month, space: store.spaceID) }
    var body: some View {
        Canvas {
            MonthPicker(month: $month)
            Card { Text(store.hidden ? "Affichez les montants pour consulter le bilan détaillé." : report).font(.subheadline).textSelection(.enabled) }
            if !analysis.isEmpty { Card { Text(store.hidden ? "Analyse masquée." : analysis) } }
            Button("Analyse Apple Intelligence") { Task { busy = true; defer { busy = false }; do { analysis = try await LocalAI.explain(question: "Analyse ce bilan mensuel et propose des pistes d’économie sans inventer de chiffres.", facts: report) } catch { analysis = error.localizedDescription } } }.disabled(!LocalAI.available || busy)
            if busy { ProgressView() }
            Button("Exporter le bilan en PDF", systemImage: "square.and.arrow.up") { document = DataDocument(data: ExportService.pdf(text: report + "\n\n" + analysis)); exporting = true }.buttonStyle(.borderedProminent)
        }.navigationTitle("Bilan mensuel").iPhoneBackNavigation().onChange(of: month) { _, _ in analysis = "" }.fileExporter(isPresented: $exporting, document: document, contentType: .pdf, defaultFilename: "CapitalFlow-bilan") { if case .failure(let error) = $0 { store.error = error.localizedDescription } }
    }
}
