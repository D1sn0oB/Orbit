import CoreGraphics
import CoreTransferable
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers

// Read while the picker owns access; only normalized bytes or extracted text leave this loader.
enum ChatAttachmentImport {
    static let countLimit = 4
    static let documentBatchLimit = 100_000
    static let fileTypes: [UTType] = [.item]
    static let maxOriginalData = 12 * 1_048_576
    private static let inputLimit = maxOriginalData
    private static let txtLimit = 1_048_576
    private static let jpegLimit = 1_000_000
    private static let textLimit = 12_000
    private static let pdfPageLimit = 100

    struct Payload: Sendable {
        let name: String
        let mime: String
        var image: Data? = nil
        var text: String? = nil
        var originalData: Data? = nil

        var attachment: ModelAttachment {
            ModelAttachment(name: name, mime: mime, imageData: image, extractedText: text, originalData: originalData)
        }
    }

    struct Photo: Transferable {
        let payload: Payload

        static var transferRepresentation: some TransferRepresentation {
            FileRepresentation(importedContentType: .image) { received in
                let data = try read(received.file, limit: inputLimit)
                return Photo(payload: try normalizedImage(data, name: "照片.jpg", allowingHEIF: true))
            }
        }
    }

    enum Issue: LocalizedError {
        case unsupported, tooLarge, image, pdf, noText, textEncoding, tooMuchText, tooManyPages, unreadable

        var errorDescription: String? {
            switch self {
            case .unsupported: return "无法识别此附件类型。支持图片、PDF、文本、CSV/Markdown、DOCX/XLSX，并保留其他文件的原始内容。"
            case .tooLarge: return "附件超过 12 MiB 上限。"
            case .image: return "无法导入此图片。请使用可正常打开的静态照片或 JPG、PNG 文件。"
            case .pdf: return "无法读取此 PDF，文件可能已加密或损坏。"
            case .noText: return "找不到可提取的文字。扫描版 PDF 不做 OCR。"
            case .textEncoding: return "无法读取 TXT，请使用 UTF-8 或带 BOM 的 UTF-16 编码。"
            case .tooMuchText: return "附件文字超过 12,000 字符，请拆分后再导入。"
            case .tooManyPages: return "PDF 超过 100 页，请拆分后再导入。"
            case .unreadable: return "无法读取所选附件。"
            }
        }
    }

    static func file(_ url: URL) async throws -> Payload {
        let worker = Task.detached(priority: .userInitiated) { try loadFile(url) }
        return try await withTaskCancellationHandler {
            try await worker.value
        } onCancel: {
            worker.cancel()
        }
    }

    private static func loadFile(_ url: URL) throws -> Payload {
        try Task.checkCancellation()
        let ext = url.pathExtension.lowercased()
        let knownText = ["txt", "csv", "tsv", "md", "markdown", "json", "xml", "html", "htm", "swift", "m", "mm", "h", "hpp", "c", "cc", "cpp", "py", "js", "ts", "tsx", "jsx", "java", "kt", "rs", "go", "rb", "sh", "yaml", "yml", "toml", "ini", "log", "rtf"]
        guard !ext.isEmpty else { throw Issue.unsupported }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        var error: NSError?
        var result: Result<Data, Error>?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &error) { file in
            result = Result { try read(file, limit: knownText.contains(ext) ? txtLimit : inputLimit) }
        }
        guard let result else { throw Issue.unreadable }
        let data = try result.get()
        try Task.checkCancellation()
        switch ext {
        case "jpg", "jpeg", "png", "heic", "heif":
            let name = safeName(url.lastPathComponent, fallback: "image.\(ext == "png" ? "png" : "jpg")")
            return try normalizedImage(data, name: name, allowingHEIF: true)
        case "pdf":
            let extracted = try? extractPDF(data)
            return Payload(name: safeName(url.lastPathComponent, fallback: "document.pdf"), mime: "application/pdf", text: extracted, originalData: data)
        default:
            let name = safeName(url.lastPathComponent, fallback: "attachment.\(ext)")
            let mime = UTType(filenameExtension: ext)?.preferredMIMEType ?? "application/octet-stream"
            let extracted = OrbitDocumentExtract.text(data: data, ext: ext)
            return Payload(name: name, mime: mime, text: extracted, originalData: data)
        }
    }

    private static func safeName(_ raw: String, fallback: String) -> String {
        let cleaned = raw.precomposedStringWithCanonicalMapping
            .replacingOccurrences(of: "\0", with: "")
            .components(separatedBy: CharacterSet(charactersIn: "/\\\\:\r\n"))
            .joined(separator: "_")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let value = cleaned.isEmpty || cleaned == "." || cleaned == ".." ? fallback : cleaned
        return String(value.prefix(180))
    }

    private static func read(_ url: URL, limit: Int) throws -> Data {
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard info.isRegularFile == true else { throw Issue.unreadable }
        if let size = info.fileSize, size > limit { throw Issue.tooLarge }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var data = Data()
        while data.count <= limit {
            try Task.checkCancellation()
            guard let chunk = try file.read(upToCount: min(65_536, limit - data.count + 1)),
                  !chunk.isEmpty else { return data }
            data.append(chunk)
        }
        throw Issue.tooLarge
    }

    private static func exceedsTextLimit(_ text: String, remaining: Int) -> Bool {
        text.unicodeScalars.prefix(remaining + 1).count > remaining
    }

    private static func extractPDF(_ data: Data) throws -> String {
        guard let document = PDFDocument(data: data), !document.isLocked else { throw Issue.pdf }
        guard document.pageCount <= pdfPageLimit else { throw Issue.tooManyPages }
        var pages: [String] = []
        var remaining = textLimit
        for index in 0..<document.pageCount {
            try Task.checkCancellation()
            let text = autoreleasepool {
                document.page(at: index)?.string?.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            guard let text, !text.isEmpty else { continue }
            let separator = pages.isEmpty ? 0 : 2
            guard remaining >= separator, !exceedsTextLimit(text, remaining: remaining - separator)
            else { throw Issue.tooMuchText }
            remaining -= text.unicodeScalars.count + separator
            pages.append(text)
        }
        guard !pages.isEmpty else { throw Issue.noText }
        return pages.joined(separator: "\n\n")
    }

    private static func normalizedImage(_ data: Data, name: String, allowingHEIF: Bool) throws -> Payload {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache as String: false] as CFDictionary),
              let type = CGImageSourceGetType(source), CGImageSourceGetCount(source) == 1 else { throw Issue.image }
        let identifier = type as String
        let allowed = [UTType.jpeg.identifier, UTType.png.identifier] + (allowingHEIF ? [UTType.heic.identifier, UTType.heif.identifier] : [])
        guard allowed.contains(identifier),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
              let width = properties[kCGImagePropertyPixelWidth as String] as? Int,
              let height = properties[kCGImagePropertyPixelHeight as String] as? Int,
              width > 0, height > 0, width <= 64_000_000 / height,
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else { throw Issue.image }
        for (edge, quality) in [(1_600, 0.82), (1_200, 0.72), (900, 0.60)] {
            try Task.checkCancellation()
            guard let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways as String: true,
                kCGImageSourceCreateThumbnailWithTransform as String: true,
                kCGImageSourceShouldCacheImmediately as String: true,
                kCGImageSourceThumbnailMaxPixelSize as String: edge
            ] as CFDictionary),
                  let canvas = CGContext(data: nil, width: thumb.width, height: thumb.height,
                    bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw Issue.image }
            let rect = CGRect(x: 0, y: 0, width: CGFloat(thumb.width), height: CGFloat(thumb.height))
            canvas.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
            canvas.fill(rect)
            canvas.draw(thumb, in: rect)
            let output = NSMutableData()
            guard let flattened = canvas.makeImage(),
                  let destination = CGImageDestinationCreateWithData(output as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil)
            else { throw Issue.image }
            // Encode the rendered pixels, not the source or its EXIF/GPS metadata.
            CGImageDestinationAddImage(destination, flattened, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
            guard CGImageDestinationFinalize(destination) else { throw Issue.image }
            if output.length <= jpegLimit { return Payload(name: name, mime: "image/jpeg", image: output as Data) }
        }
        throw Issue.tooLarge
    }
}
