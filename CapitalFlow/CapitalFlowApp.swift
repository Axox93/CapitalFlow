import SwiftUI
import SwiftData
import LocalAuthentication

@main struct CapitalFlowApp: App {
    private let container: ModelContainer?
    private let store: Store?
    private let startupError: String?
    init() {
        do {
            let directory = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.complete])
            try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: directory.path)
            var filename = "default.store"
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--ui-test-store") { filename = "UITest.store" }
            #endif
            let config = ModelConfiguration(url: directory.appendingPathComponent(filename), cloudKitDatabase: .none)
            let c = try ModelContainer(for: LedgerRecord.self, configurations: config)
            let loadedStore = try Store(context: c.mainContext)
            container = c; store = loadedStore; startupError = nil
        } catch { container = nil; store = nil; startupError = error.localizedDescription }
    }
    var body: some Scene {
        WindowGroup {
            if let store { RootView().environment(store).environment(\.locale, Locale(identifier: "fr_FR")) }
            else { ContentUnavailableView("Ouverture impossible", systemImage: "externaldrive.badge.exclamationmark", description: Text(startupError ?? "Erreur de stockage. Vos données n’ont pas été effacées.")) }
        }
    }
}

struct RootView: View {
    @Environment(Store.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("appearance") private var appearance = "auto"
    @AppStorage("faceID") private var faceID = false
    @State private var unlocked = false
    @State private var lockError = ""
    var body: some View {
        @Bindable var store = store
        ZStack {
            TabView {
                Tab("Accueil", systemImage: "house.fill") { NavigationStack { DashboardView() } }
                Tab("Comptes", systemImage: "building.columns.fill") { NavigationStack { AccountsView() } }
                Tab("Dépenses", systemImage: "chart.pie.fill") { NavigationStack { ExpensesView() } }
                Tab("Assistant IA", systemImage: "sparkles") { NavigationStack { AssistantView() } }
                Tab("Objectifs", systemImage: "target") { NavigationStack { GoalsView() } }
            }.tint(Theme.green).accessibilityHidden(faceID && !unlocked).disabled(faceID && !unlocked)
            if faceID && !unlocked {
                VStack(spacing: 24) {
                    Image(systemName: "lock.shield.fill").font(.system(size: 64)).foregroundStyle(Theme.green)
                    Text("CapitalFlow").font(.largeTitle.bold())
                    Text(lockError).foregroundStyle(.secondary)
                    Button("Déverrouiller", systemImage: "faceid") { Task { await unlock() } }.buttonStyle(.borderedProminent)
                }.frame(maxWidth: .infinity, maxHeight: .infinity).background(.background)
            }
        }
        .preferredColorScheme(appearance == "auto" ? nil : appearance == "dark" ? .dark : .light)
        .alert("Une opération a échoué", isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })) { Button("OK") { store.error = nil } } message: { Text(store.error ?? "") }
        .task {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--demo-screenshot") { store.setDemo(true) }
            if ProcessInfo.processInfo.arguments.contains("--ui-test-store") && store.ledger.accounts.isEmpty { store.update { $0 = Store.sample() } }
            #endif
            if faceID { await unlock() }
        }
        .onChange(of: scenePhase) { _, phase in if phase != .active { unlocked = false } else if faceID { Task { await unlock() } } }
        .onChange(of: faceID) { _, enabled in if enabled { unlocked = false; Task { await unlock() } } }
    }
    private func unlock() async {
        do { unlocked = try await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Accéder à votre patrimoine") }
        catch { lockError = error.localizedDescription }
    }
}
