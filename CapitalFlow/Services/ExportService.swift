import Foundation
import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct DataDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json, .commaSeparatedText, .pdf] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}
enum ExportService {
    static func csv(_ ledger: Ledger) -> Data {
        func quote(_ value: String) -> String {
            // Prevent spreadsheet formula execution when opening exported merchant labels.
            let safe = ["=", "+", "-", "@", "\t", "\r"].contains(where: { value.hasPrefix($0) }) ? "'" + value : value
            return "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX")
        let rows = ledger.entries.sorted { $0.date < $1.date }.map { e in
            [f.string(from: e.date), quote(e.merchant), Money.input(e.kind == .expense ? -e.cents : e.cents), quote(e.kind.rawValue), quote(e.category), quote(ledger.accounts.first { $0.id == e.accountID }?.name ?? "")].joined(separator: ";")
        }
        return Data(("\u{feff}date;libelle;montant;type;categorie;compte\n" + rows.joined(separator: "\n")).utf8)
    }
    @MainActor static func pdf(text: String) -> Data {
        let bounds = CGRect(x: 0, y: 0, width: 595, height: 842)
        let renderer = UIGraphicsPDFRenderer(bounds: bounds)
        return renderer.pdfData { context in
            let style = NSMutableParagraphStyle(); style.lineSpacing = 5
            let attributes: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 12), .foregroundColor: UIColor.black, .paragraphStyle: style]
            let lines = text.components(separatedBy: "\n")
            var y: CGFloat = 70
            func page() {
                context.beginPage()
                ("CapitalFlow · Bilan privé" as NSString).draw(at: CGPoint(x: 40, y: 28), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 19), .foregroundColor: UIColor(red: 0.02, green: 0.12, blue: 0.25, alpha: 1)])
                y = 70
            }
            page()
            for line in lines {
                let ns = line as NSString
                let rect = ns.boundingRect(with: CGSize(width: 515, height: CGFloat.greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: attributes, context: nil)
                if y + rect.height > 790 { page() }
                ns.draw(in: CGRect(x: 40, y: y, width: 515, height: max(20, rect.height)), withAttributes: attributes)
                y += max(20, rect.height) + 5
            }
        }
    }
}
