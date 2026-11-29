import Foundation
import Security
import UserNotifications
import CloudKit

enum Keychain {
    static func read(_ name: String) -> String {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "fr.capitalflow", kSecAttrAccount as String: name, kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }
    static func write(_ value: String, name: String) throws {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "fr.capitalflow", kSecAttrAccount as String: name]
        let deleted = SecItemDelete(query as CFDictionary)
        guard deleted == errSecSuccess || deleted == errSecItemNotFound else { throw AppError.invalid("Accès au trousseau refusé.") }
        if !value.isEmpty {
            var item = query; item[kSecValueData as String] = Data(value.utf8); item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw AppError.invalid("Impossible de stocker la clé dans le trousseau.") }
        }
    }
}
enum Notifications {
    static func authorize() async throws {
        guard try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) else { throw AppError.invalid("Notifications refusées. Autorisez-les dans Réglages iOS.") }
    }
    static func reminder(day: Int, hour: Int, enabled: Bool) async throws {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["monthly-balances"])
        guard enabled else { return }
        guard try await center.requestAuthorization(options: [.alert, .sound, .badge]) else { throw AppError.invalid("Notifications refusées. Autorisez-les dans Réglages iOS.") }
        let content = UNMutableNotificationContent(); content.title = "Votre rendez-vous CapitalFlow"; content.body = "Pensez à actualiser les soldes de vos comptes."; content.sound = .default
        var components = DateComponents(); components.day = day; components.hour = hour
        try await center.add(UNNotificationRequest(identifier: "monthly-balances", content: content, trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: true)))
    }
    static func checkBudgets(_ ledger: Ledger) async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
        for b in ledger.budgets {
            let spent = ledger.transactions(month: Date(), space: b.spaceID).filter { b.category == "Global" || $0.category == b.category }.reduce(Int64(0)) { $0 + ($1.kind == .expense ? $1.cents : $1.kind == .refund ? -$1.cents : 0) }
            let key = "budget-\(b.id)-\(Date().month.timeIntervalSince1970)-\(spent >= b.cents ? "over" : "near")"
            guard b.cents > 0, spent >= b.cents * 8 / 10, !UserDefaults.standard.bool(forKey: key) else { continue }
            let content = UNMutableNotificationContent(); content.title = spent >= b.cents ? "Budget dépassé" : "Budget proche de sa limite"; content.body = "Consultez vos budgets dans CapitalFlow."; content.sound = .default
            do { try await center.add(UNNotificationRequest(identifier: key, content: content, trigger: nil)); UserDefaults.standard.set(true, forKey: key) } catch { /* Rechecked on next foreground mutation. */ }
        }
    }
}
enum Engine: String, CaseIterable, Identifiable, Sendable {
    case apple = "Apple Intelligence", rules = "Sans IA", gemini = "Google Gemini", groq = "Groq", deepseek = "DeepSeek", custom = "API personnalisée"
    var id: String { rawValue }
    var external: Bool { self != .apple && self != .rules }
    var endpoint: String {
        switch self {
        case .gemini: "https://generativelanguage.googleapis.com/v1beta/openai/chat/completions"
        case .groq: "https://api.groq.com/openai/v1/chat/completions"
        case .deepseek: "https://api.deepseek.com/chat/completions"
        default: ""
        }
    }
    var model: String {
        switch self { case .gemini: "gemini-2.5-flash"; case .groq: "llama-3.3-70b-versatile"; case .deepseek: "deepseek-flash"; default: "" }
    }
    var configuredModel: String {
        let saved = UserDefaults.standard.string(forKey: "model-\(rawValue)")?.trimmingCharacters(in: .whitespacesAndNewlines)
        if self == .deepseek && saved == "deepseek-chat" { return model }
        return saved ?? model
    }
}
final class NoRedirect: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) { completionHandler(nil) }
}
