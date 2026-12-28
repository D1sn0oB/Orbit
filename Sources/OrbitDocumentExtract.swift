import Foundation
import Compression

/// Bounded, local extraction for common text and Office Open XML containers.
enum OrbitDocumentExtract {
    static let maxOutput = 12_000
    static let maxEntries = 256
    static let maxEntryBytes = 4 * 1_048_576

    static func text(data: Data, ext: String) -> String? {
        switch ext {
        case "csv", "tsv", "md", "markdown", "json", "xml", "html", "htm", "swift", "m", "mm", "h", "hpp", "c", "cc", "cpp", "py", "js", "ts", "tsx", "jsx", "java", "kt", "rs", "go", "rb", "sh", "yaml", "yml", "toml", "ini", "log", "rtf":
            return plain(data)
        case "docx": return office(data, workbook: false)
        case "xlsx": return office(data, workbook: true)
        default: return nil
        }
    }

    private static func plain(_ data: Data) -> String? {
        let encoding: String.Encoding = data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) ? .utf16 : .utf8
        guard let value = String(data: data, encoding: encoding), !value.isEmpty,
              !value.unicodeScalars.contains(where: { $0.value < 32 && ![9, 10, 12, 13].contains($0.value) }) else { return nil }
        return bounded(value)
    }

    private static func office(_ data: Data, workbook: Bool) -> String? {
        let zip = ZipReader(data: data)
        guard let names = zip.names, names.count <= maxEntries else { return nil }
        var output = ""
        if workbook {
            var shared: [String] = []
            if let d = zip.entry("xl/sharedStrings.xml"), let x = String(data: d, encoding: .utf8) {
                shared = xmlTexts(x, tag: "t")
            }
            for name in names where name.hasPrefix("xl/worksheets/sheet") && name.hasSuffix(".xml") {
                guard let d = zip.entry(name), let x = String(data: d, encoding: .utf8) else { continue }
                let rows = x.components(separatedBy: "<row").dropFirst().prefix(256)
                for row in rows {
                    let cells = row.components(separatedBy: "<c").dropFirst().prefix(128).compactMap { cell -> String? in
                        guard let v = between(cell, "<v>", "</v>") else { return nil }
                        let isShared = cell.range(of: " t=\"s\"") != nil
                        return isShared ? (Int(v).flatMap { shared.indices.contains($0) ? shared[$0] : nil } ?? v) : v
                    }
                    if !cells.isEmpty { output += cells.joined(separator: "\t") + "\n" }
                }
            }
        } else if let d = zip.entry("word/document.xml"), let x = String(data: d, encoding: .utf8) {
            output = xmlTexts(x, tag: "w:t").joined(separator: "")
            output = output.replacingOccurrences(of: "</w:p>", with: "\n")
        }
        return bounded(decodeEntities(stripTags(output)).trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private static func xmlTexts(_ xml: String, tag: String) -> [String] {
        var out: [String] = []; var rest = xml
        while out.count < 4096, let a = rest.range(of: "<\(tag)") , let start = rest.range(of: ">", range: a.upperBound..<rest.endIndex), let end = rest.range(of: "</\(tag)>", range: start.upperBound..<rest.endIndex) {
            out.append(decodeEntities(String(rest[start.upperBound..<end.lowerBound]))); rest = String(rest[end.upperBound...])
        }
        return out
    }
    private static func between(_ s: String, _ a: String, _ b: String) -> String? { guard let x = s.range(of: a), let y = s.range(of: b, range: x.upperBound..<s.endIndex) else { return nil }; return String(s[x.upperBound..<y.lowerBound]) }
    private static func stripTags(_ s: String) -> String { s.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression) }
    private static func decodeEntities(_ s: String) -> String { s.replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">").replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&#39;", with: "'") }
    private static func bounded(_ s: String) -> String? { let t = s.trimmingCharacters(in: .whitespacesAndNewlines); guard !t.isEmpty else { return nil }; return String(t.unicodeScalars.prefix(maxOutput)) }

    private struct ZipReader {
        let data: Data
        var names: [String]? {
            var result: [String] = []; var p = 0
            while p + 46 <= data.count, result.count < maxEntries {
                guard data[p] == 0x50, data[p+1] == 0x4b, data[p+2] == 3, data[p+3] == 4 else { break }
                let n = Int(u16(p+26)), extra = Int(u16(p+28)), c = Int(u32(p+18)), start = p + 30 + n + extra
                guard n <= 1024, c <= maxEntryBytes, start >= p, start <= data.count, c <= data.count - start else { return nil }
                result.append(String(decoding: data[(p+30)..<(p+30+n)], as: UTF8.self)); p = start + c
            }
            return result.isEmpty ? nil : result
        }
        func entry(_ wanted: String) -> Data? {
            var p = 0
            while p + 46 <= data.count {
                guard data[p] == 0x50, data[p+1] == 0x4b, data[p+2] == 3, data[p+3] == 4 else { return nil }
                let method = Int(u16(p+8)), c = Int(u32(p+18)), n = Int(u16(p+26)), e = Int(u16(p+28)), start = p+30+n+e
                guard c <= maxEntryBytes, start <= data.count, c <= data.count-start else { return nil }
                let name = String(decoding: data[(p+30)..<(p+30+n)], as: UTF8.self)
                if name == wanted { let raw = Data(data[start..<start+c]); return method == 0 ? raw : inflate(raw, expected: Int(u32(p+22))) }
                p = start+c
            }; return nil
        }
        private func u16(_ p: Int) -> UInt16 { UInt16(data[p]) | UInt16(data[p+1]) << 8 }
        private func u32(_ p: Int) -> UInt32 { UInt32(data[p]) | UInt32(data[p+1]) << 8 | UInt32(data[p+2]) << 16 | UInt32(data[p+3]) << 24 }
        private func inflate(_ raw: Data, expected: Int) -> Data? {
            guard expected > 0 && expected <= maxEntryBytes else { return nil }
            var out = Data(count: expected)
            let n = out.withUnsafeMutableBytes { dst in raw.withUnsafeBytes { src in compression_decode_buffer(dst.bindMemory(to: UInt8.self).baseAddress!, expected, src.bindMemory(to: UInt8.self).baseAddress!, raw.count, nil, COMPRESSION_ZLIB) } }
            return n == 0 ? nil : Data(out.prefix(n))
        }
    }
}
