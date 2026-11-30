import Foundation
import UniformTypeIdentifiers
import UIKit
import PDFKit
import ImageIO

struct ImportedDocument: Sendable {
    var text: String
    var isCSV: Bool
    var filename: String
    var photo: PreparedPhoto? = nil
}

enum DocumentReader {
    static let maximumBytes = 30_000_000

    static func read(_ url: URL) async throws -> ImportedDocument {
        let worker = Task.detached(priority: .userInitiated) { try readSynchronously(url) }
        return try await withTaskCancellationHandler(operation: { try await worker.value }, onCancel: { worker.cancel() })
    }

    static func readSynchronously(_ url: URL) throws -> ImportedDocument {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        var result: Result<Data, Error>?
        var coordinationError: NSError?
        NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: [], error: &coordinationError) { readableURL in
            result = Result { try boundedData(readableURL) }
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw AppError.invalid("Le fournisseur de fichiers n’a pas fourni le document. Téléchargez-le dans Fichiers puis réessayez.") }
        let data = try result.get()
        return try decode(data, filename: url.lastPathComponent)
    }

    private static func boundedData(_ url: URL) throws -> Data {
        let values = try url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
        guard values.isDirectory != true else { throw AppError.invalid("Sélectionnez un fichier, pas un dossier.") }
        guard (values.fileSize ?? 0) <= maximumBytes else { throw AppError.invalid("Document limité à 30 Mo. Divisez-le avant l’import.") }
        guard let input = InputStream(url: url) else { throw AppError.invalid("Impossible d’ouvrir le fichier choisi.") }
        input.open(); defer { input.close() }
        var result = Data(), buffer = [UInt8](repeating: 0, count: 65536)
        while true {
            try Task.checkCancellation()
            let count = input.read(&buffer, maxLength: buffer.count)
            guard count >= 0 else { throw input.streamError ?? AppError.invalid("Lecture interrompue. Vérifiez que le fichier est téléchargé dans Drive ou iCloud.") }
            if count == 0 { break }
            guard result.count + count <= maximumBytes else { throw AppError.invalid("Document limité à 30 Mo.") }
            result.append(contentsOf: buffer.prefix(count))
        }
        guard !result.isEmpty else { throw AppError.invalid("Le fichier sélectionné est vide.") }
        return result
    }

    static func decode(_ data: Data, filename: String) throws -> ImportedDocument {
        guard !data.isEmpty, data.count <= maximumBytes else { throw AppError.invalid("Fichier vide ou supérieur à 30 Mo.") }
        if data.prefix(1024).range(of: Data("%PDF-".utf8)) != nil {
            guard let pdf = PDFDocument(data: data), !pdf.isLocked else { throw AppError.invalid("PDF illisible ou protégé par un mot de passe.") }
            guard pdf.pageCount > 0, pdf.pageCount <= 100 else { throw AppError.invalid("Import limité à 100 pages par fichier.") }
            var pages: [String] = []
            for i in 0..<pdf.pageCount {
                try Task.checkCancellation()
                guard let page = pdf.page(at: i) else { continue }
                if let text = page.string, text.trimmingCharacters(in: .whitespacesAndNewlines).count > 20 { pages.append(text) }
                else if let image = page.thumbnail(of: CGSize(width: 1800, height: 2400), for: .mediaBox).cgImage { pages.append(try ImportService.recognize(image)) }
            }
            let text = pages.joined(separator: "\n\n")
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw AppError.invalid("Aucun texte reconnu dans ce PDF. Essayez une image plus nette ou un autre relevé.") }
            return ImportedDocument(text: text, isCSV: false, filename: filename)
        }
        if UIImage(data: data) != nil {
            let photo = try PreparedPhoto.prepare(data)
            guard let image = UIImage(data: photo.jpegData), let cg = image.cgImage else { throw AppError.invalid("Image illisible.") }
            let orientation: CGImagePropertyOrientation
            switch image.imageOrientation {
            case .up: orientation = .up
            case .down: orientation = .down
            case .left: orientation = .left
            case .right: orientation = .right
            case .upMirrored: orientation = .upMirrored
            case .downMirrored: orientation = .downMirrored
            case .leftMirrored: orientation = .leftMirrored
            case .rightMirrored: orientation = .rightMirrored
            @unknown default: orientation = .up
            }
            let text = (try? ImportService.recognize(cg, orientation: orientation)) ?? ""
            return ImportedDocument(text: text, isCSV: false, filename: filename, photo: photo)
        }
        let ext = (filename as NSString).pathExtension.lowercased()
        guard let text = String(data: data, encoding: .utf8) ?? (["csv", "tsv", "txt"].contains(ext) ? String(data: data, encoding: .windowsCP1252) : nil), !text.contains("\u{0000}") else { throw AppError.invalid("Format non pris en charge. Choisissez un PDF, une image, un CSV, un TSV ou un fichier texte.") }
        let first = text.components(separatedBy: .newlines).first?.normalized ?? ""
        let csv = ["csv", "tsv"].contains(ext) || (first.contains("date") && (first.contains("montant") || first.contains("amount")) && (first.contains(";") || first.contains(",") || first.contains("\t")))
        return ImportedDocument(text: text, isCSV: csv, filename: filename)
    }
}
