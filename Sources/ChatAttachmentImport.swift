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
    private static let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "heic", "heif"]
    private static let imageTypes: Set<UTType> = [.jpeg, .png, .heic, .heif]
    private static let textExtensions: Set<String> = ["txt", "csv", "tsv", "md", "markdown", "json", "xml", "html", "htm", "swift", "m", "mm", "h", "hpp", "c", "cc", "cpp", "py", "js", "ts", "tsx", "jsx", "java", "kt", "rs", "go", "rb", "sh", "yaml", "yml", "toml", "ini", "log", "rtf"]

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
        case tooLarge, textFileTooLarge, imageOutputTooLarge, image, pdf, noText, tooMuchText, tooManyPages, unreadable, notRegularFile

        var errorDescription: String? {
            switch self {
            case .tooLarge: return "附件超过 12 MiB 上限。"
            case .textFileTooLarge: return "文本文件超过 1 MiB 上限，请拆分后再导入。"
            case .imageOutputTooLarge: return "压缩后的图片仍然过大，请缩小图片后重试。"
            case .image: return "无法导入此图片。请使用可正常打开的静态 JPG、PNG 或 HEIC 图片。"
            case .pdf: return "无法读取此 PDF，文件可能已加密或损坏。"
            case .noText: return "找不到可提取的文字。扫描版 PDF 不做 OCR。"
            case .tooMuchText: return "附件文字超过 12,000 字符，请拆分后再导入。"
            case .tooManyPages: return "PDF 超过 100 页，请拆分后再导入。"
            case .unreadable: return "无法读取所选附件。请确认文件已下载到本机并可打开。"
            case .notRegularFile: return "请选择文件，不支持文件夹或文件包。"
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
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        var error: NSError?
        var result: Result<(data: Data, type: UTType?), Error>?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &error) { file in
            result = Result {
                let type = try? file.resourceValues(forKeys: [.contentTypeKey]).contentType
                let textLimitApplies = textExtensions.contains(ext) ||
                    (ext.isEmpty && type?.conforms(to: .text) == true)
                let data = try read(file, limit: textLimitApplies ? txtLimit : inputLimit,
                                    sizeIssue: textLimitApplies ? .textFileTooLarge : .tooLarge)
                return (data, type)
            }
        }
        guard error == nil, let result else { throw Issue.unreadable }
        let (data, reportedType) = try result.get()
        try Task.checkCancellation()
        let name = filename(url.lastPathComponent)
        let extensionType = ext.isEmpty ? nil : UTType(filenameExtension: ext)
        let type = extensionType.flatMap { $0.isDynamic ? nil : $0 } ?? reportedType
        let maybeJPEGOrPNG = (extensionType == nil || extensionType?.isDynamic == true) &&
            (data.starts(with: [0xFF, 0xD8, 0xFF]) || data.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]))
        if imageExtensions.contains(ext) || type.map(imageTypes.contains) == true || maybeJPEGOrPNG {
            return try normalizedImage(data, name: name, allowingHEIF: true)
        }
        if ext == "pdf" || type == .pdf {
            let extracted = try? extractPDF(data)
            try Task.checkCancellation()
            return Payload(name: name, mime: "application/pdf", text: extracted, originalData: data)
        }
        let mime = type?.preferredMIMEType ?? "application/octet-stream"
        let extracted: String?
        if ext == "txt" || (ext.isEmpty && type == .plainText) {
            extracted = extractPlainText(data)
        } else {
            extracted = OrbitDocumentExtract.text(data: data, ext: ext)
        }
        try Task.checkCancellation()
        return Payload(name: name, mime: mime, text: extracted, originalData: data)
    }

    // Revalidate persisted names before using them as a path component for export as well.
    static func filename(_ raw: String) -> String {
        let unsafe = CharacterSet.controlCharacters.union(CharacterSet(charactersIn: "/\\\\:"))
        let cleaned = raw.precomposedStringWithCanonicalMapping
            .components(separatedBy: unsafe)
            .joined(separator: "_")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, cleaned != ".", cleaned != ".." else { return "附件" }
        let maxBytes = 240  // Below the filesystem's component limit, including multibyte names.
        guard cleaned.utf8.count > maxBytes else { return cleaned }
        let ext = (cleaned as NSString).pathExtension
        let suffix = !ext.isEmpty && ext.utf8.count <= 32 ? ".\(ext)" : ""
        let stem = suffix.isEmpty ? cleaned : (cleaned as NSString).deletingPathExtension
        var prefix = ""
        var remaining = maxBytes - suffix.utf8.count
        for character in stem {
            let bytes = String(character).utf8.count
            guard bytes <= remaining else { break }
            prefix.append(character)
            remaining -= bytes
        }
        return (prefix.isEmpty || prefix == "." || prefix == ".." ? "附件" : prefix) + suffix
    }

    private static func read(_ url: URL, limit: Int, sizeIssue: Issue = .tooLarge) throws -> Data {
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard info.isRegularFile == true else { throw Issue.notRegularFile }
        if let size = info.fileSize, size > limit { throw sizeIssue }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var data = Data()
        while data.count <= limit {
            try Task.checkCancellation()
            guard let chunk = try file.read(upToCount: min(65_536, limit - data.count + 1)),
                  !chunk.isEmpty else { return data }
            data.append(chunk)
        }
        throw sizeIssue
    }

    private static func extractPlainText(_ data: Data) -> String? {
        let hasUTF16BOM = data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF])
        guard let text = String(data: data, encoding: hasUTF16BOM ? .utf16 : .utf8),
              !text.unicodeScalars.contains(where: { $0.value < 32 && ![9, 10, 12, 13].contains($0.value) }) else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : String(trimmed.unicodeScalars.prefix(textLimit))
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
        throw Issue.imageOutputTooLarge
    }
}
