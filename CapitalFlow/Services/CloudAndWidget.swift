import Foundation
import CloudKit
import WidgetKit

enum WidgetSnapshot {
    static let group = "group.fr.capitalflow.shared"
    static func publish(_ ledger: Ledger, enabled: Bool, hidden: Bool) {
        let previouslyPublished = UserDefaults.standard.bool(forKey: "widgetSnapshotPublished")
        guard enabled || previouslyPublished else { return }
        guard FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) != nil else { return }
        guard let defaults = UserDefaults(suiteName: group) else { return }
        if enabled && !hidden {
            defaults.set(ledger.assets(), forKey: "gross")
            defaults.set(Date(), forKey: "updated")
            defaults.set(true, forKey: "available")
        } else { defaults.removeObject(forKey: "gross"); defaults.removeObject(forKey: "updated"); defaults.set(false, forKey: "available") }
        UserDefaults.standard.set(enabled && !hidden, forKey: "widgetSnapshotPublished")
        WidgetCenter.shared.reloadAllTimelines()
    }
}
enum CloudBackup {
    static let containerID = "iCloud.fr.capitalflow.app"
    private static var database: CKDatabase { CKContainer(identifier: containerID).privateCloudDatabase }
    private static var recordID: CKRecord.ID { CKRecord.ID(recordName: "capitalflow-ledger-v1") }
    static func upload(_ data: Data) async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: file) }
        try data.write(to: file, options: [.atomic, .completeFileProtection])
        let record: CKRecord
        do { record = try await database.record(for: recordID) }
        catch let error as CKError where error.code == .unknownItem { record = CKRecord(recordType: "CapitalFlowBackup", recordID: recordID) }
        record["payload"] = CKAsset(fileURL: file)
        record["updated"] = Date() as CKRecordValue
        _ = try await database.save(record)
    }
    static func download() async throws -> Data {
        let record = try await database.record(for: recordID)
        guard let asset = record["payload"] as? CKAsset, let url = asset.fileURL else { throw AppError.invalid("Sauvegarde iCloud vide.") }
        return try Data(contentsOf: url)
    }
    static func remove() async throws { _ = try await database.deleteRecord(withID: recordID) }
}
