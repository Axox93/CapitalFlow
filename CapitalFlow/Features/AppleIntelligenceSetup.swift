import SwiftUI
import FoundationModels

enum AppleIntelligenceState: Equatable {
    case ready, disabled, downloading, unsupported, other
    static func current() -> Self {
        switch SystemLanguageModel.default.availability {
        case .available: .ready
        case .unavailable(.appleIntelligenceNotEnabled): .disabled
        case .unavailable(.modelNotReady): .downloading
        case .unavailable(.deviceNotEligible): .unsupported
        case .unavailable: .other
        @unknown default: .other
        }
    }
    var description: String {
        switch self {
        case .ready: "Apple Intelligence est prêt. L’analyse peut fonctionner sur cet iPhone, sans clé API."
        case .disabled: "Apple Intelligence est désactivé dans les réglages de l’iPhone."
        case .downloading: "Le modèle Apple n’est pas encore prêt. Son téléchargement ou sa préparation doit se terminer."
        case .unsupported: "Cet appareil ne prend pas en charge le modèle Apple Intelligence local. Utilisez les règles sans IA ou un moteur externe facultatif."
        case .other: "Le modèle local n’est pas disponible actuellement. Vérifiez la langue, la région et les réglages Apple Intelligence."
        }
    }
}

struct AppleIntelligenceSetupView: View {
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("engine") private var engine = Engine.apple.rawValue
    @State private var status = AppleIntelligenceState.current()
    @State private var notice = ""
    var body: some View {
        Form {
            Section("État de cet iPhone") {
                Label(status == .ready ? "Disponible" : "Configuration nécessaire", systemImage: status == .ready ? "checkmark.circle.fill" : "info.circle")
                Text(status.description)
                Button("Vérifier à nouveau") { refresh() }.accessibilityIdentifier("ai.refresh")
            }
            if status != .ready {
                Section("Activer dans iOS") {
                    Text("1. Ouvrez Réglages sur l’iPhone.\n2. Choisissez Apple Intelligence et Siri, puis activez Apple Intelligence.\n3. Connectez l’iPhone au Wi-Fi et à une source d’alimentation pendant la préparation du modèle.\n4. Vérifiez que les langues de l’iPhone et de Siri sont prises en charge, puis revenez ici.")
                    Text("CapitalFlow ne peut pas modifier ce réglage système ni rendre compatible un appareil qui ne l’est pas.").font(.caption).foregroundStyle(.secondary)
                    Link("Guide officiel Apple", destination: URL(string: "https://support.apple.com/fr-fr/121115")!)
                }
            }
            Section {
                Button("Utiliser Apple Intelligence dans CapitalFlow") {
                    refresh(); engine = Engine.apple.rawValue
                    notice = status == .ready ? "Apple Intelligence est sélectionné pour l’assistant et les prochains imports." : "Apple Intelligence est sélectionné. Terminez la configuration iOS avant de lancer l’extraction locale."
                }.accessibilityIdentifier("ai.selectApple")
                Text("Les imports et conversations restent disponibles sans IA grâce aux règles et à la saisie manuelle.").font(.caption)
            }
            if !notice.isEmpty { Text(notice) }
        }.navigationTitle("Apple Intelligence").navigationBarTitleDisplayMode(.inline).iPhoneBackNavigation()
            .onAppear { refresh() }.onChange(of: scenePhase) { _, phase in if phase == .active { refresh() } }
    }
    private func refresh() { status = .current() }
}
