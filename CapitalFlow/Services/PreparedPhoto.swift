import Foundation
import ImageIO
import UIKit

struct PreparedPhoto: Sendable, Equatable {
    let jpegData: Data
    let width: Int
    let height: Int
    static func prepare(_ data: Data) throws -> Self {
        guard data.count <= 30_000_000, let source = CGImageSourceCreateWithData(data as CFData, nil) else { throw AppError.invalid("Image illisible ou supérieure à 30 Mo.") }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 4096]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { throw AppError.invalid("Impossible de préparer cette image.") }
        let image = UIImage(cgImage: cgImage)
        guard let first = image.jpegData(compressionQuality: 0.92) else { throw AppError.invalid("Conversion de l’image impossible.") }
        let jpeg = first.count <= 8_000_000 ? first : image.jpegData(compressionQuality: 0.7) ?? first
        guard jpeg.count <= 8_000_000 else { throw AppError.invalid("Image trop volumineuse. Recadrez la capture puis réessayez.") }
        // Re-encoding the oriented thumbnail omits source EXIF/GPS metadata.
        return Self(jpegData: jpeg, width: cgImage.width, height: cgImage.height)
    }
}

enum PhotoExtraction {
    static func candidates(_ items: [ExtractedTransaction], ocr: String, account: UUID, ledger: Ledger, fallbackDate: Date? = nil) -> [ImportCandidate] {
        items.compactMap { item in
            let parsedDate = ImportService.date(item.date)
            guard let date = parsedDate ?? fallbackDate, let amount = Money.parse(item.amount), !item.merchant.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  let kind = TransactionKind.allCases.first(where: { $0.rawValue == item.kind }) else { return nil }
            let localEvidence = LocalAI.verified([item], source: ocr, account: account, ledger: ledger).first != nil
            let category = MerchantMemory.category(for: item.merchant, in: ledger) ?? "Autres"
            let dateNote = parsedDate == nil ? "Date choisie par l’utilisateur. " : ""
            let evidence = localEvidence ? "Informations retrouvées dans le texte OCR local." : "Informations lues sur l’image par DeepSeek, non confirmées intégralement par l’OCR local."
            var candidate = ImportCandidate(entry: Entry(date: date, merchant: item.merchant, label: dateNote + evidence + "\n" + item.source, cents: abs(amount), accountID: account, category: category, kind: kind), needsReview: true)
            candidate.requiresImageConfirmation = true
            return candidate
        }
    }
}
