import CoreTransferable
import Foundation
import ImageIO
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct ChatAttachmentPicker: View {
    @Binding var attachments: [ModelAttachment]
    @Binding var loading: Bool
    @Binding var notice: String?
    let willPresent: () -> Void
    @State private var photos = [PhotosPickerItem]()
    @State private var showingPhotos = false
    @State private var fileSelection: FileSelection?
    @State private var job: Task<Void, Never>?

    private enum FileSelection: String, Identifiable {
        case single, multiple
        var id: Self { self }
    }

    private var slots: Int { max(0, ChatAttachmentImport.countLimit - attachments.count) }

    var body: some View {
        ZStack {
            Menu {
                Button("从文件添加（最多 12 MiB）", systemImage: "doc") {
                    willPresent()
                    fileSelection = .single
                }
                if slots > 1 {
                    Button("从文件多选…", systemImage: "folder") {
                        willPresent()
                        fileSelection = .multiple
                    }
                }
                Button("照片图库", systemImage: "photo.on.rectangle") {
                    willPresent()
                    showingPhotos = true
                }
            } label: {
                Image(systemName: "paperclip")
                    .font(.title3.weight(.semibold))
                    .frame(width: 44, height: 44)
                    .background(Color(uiColor: .secondarySystemBackground), in: Circle())
            }
            .accessibilityLabel("添加附件")
            .disabled(loading || slots == 0)
        }
        .sheet(item: $fileSelection) { selection in
            ChatFilesPicker(multiple: selection == .multiple) { urls in
                fileSelection = nil
                guard let urls else { return }  // User cancelled.
                guard !urls.isEmpty else {
                    notice = "文件选择器未返回所选文件。请尝试单选，或先将文件下载到本机。"
                    return
                }
                load(urls, filename: { ChatAttachmentImport.filename($0.lastPathComponent) }) {
                    try await ChatAttachmentImport.file($0)
                }
            }
        }
        .photosPicker(isPresented: $showingPhotos, selection: $photos,
                      maxSelectionCount: max(1, slots), selectionBehavior: .ordered,
                      matching: .images, preferredItemEncoding: .current)
        .onChange(of: photos) { _, selected in
            guard !selected.isEmpty else { return }
            photos = []
            load(selected) { item in
                guard let photo = try await item.loadTransferable(type: ChatAttachmentImport.Photo.self) else {
                    throw ChatAttachmentImport.Issue.image
                }
                return photo.payload
            }
        }
        .onDisappear { job?.cancel(); job = nil; loading = false }
    }

    private func load<Item>(_ items: [Item], filename: @escaping (Item) -> String? = { _ in nil },
                            using importItem: @escaping (Item) async throws -> ChatAttachmentImport.Payload) {
        guard !items.isEmpty, job == nil else { return }
        let capacity = slots
        loading = true
        notice = nil
        job = Task { @MainActor in
            var issues: [String] = []
            for item in items.prefix(capacity) {
                guard !Task.isCancelled else { return }
                do {
                    let payload = try await importItem(item)
                    guard !Task.isCancelled else { return }
                    let textBytes = attachments.reduce(0) { $0 + ($1.extractedText?.utf8.count ?? 0) }
                    guard textBytes + (payload.text?.utf8.count ?? 0) <= ChatAttachmentImport.documentBatchLimit else {
                        let limit = "本条消息的附件文字总量超过 100 KB，未添加超限文件。"
                        if !issues.contains(limit) { issues.append(limit) }
                        continue
                    }
                    attachments.append(payload.attachment)
                } catch {
                    guard !Task.isCancelled else { return }
                    let description = (error as? ChatAttachmentImport.Issue)?.errorDescription
                        ?? ChatAttachmentImport.Issue.unreadable.errorDescription
                        ?? "无法导入所选附件。"
                    let message = filename(item).map { "\($0)：\(description)" } ?? description
                    if !issues.contains(message) { issues.append(message) }
                }
            }
            if items.count > capacity { issues.append("每条消息最多添加 \(ChatAttachmentImport.countLimit) 个附件，已跳过多选的文件。") }
            notice = issues.isEmpty ? nil : issues.joined(separator: "\n")
            loading = false
            job = nil
        }
    }
}

/// Use the native picker in open-in-place mode so we can enforce import limits before copying bytes.
private struct ChatFilesPicker: UIViewControllerRepresentable {
    let multiple: Bool
    let complete: ([URL]?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(complete: complete) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: ChatAttachmentImport.fileTypes, asCopy: false)
        picker.allowsMultipleSelection = multiple
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        private var complete: (([URL]?) -> Void)?

        init(complete: @escaping ([URL]?) -> Void) { self.complete = complete }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            finish(urls)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { finish(nil) }

        private func finish(_ urls: [URL]?) {
            let callback = complete
            complete = nil
            callback?(urls)
        }
    }
}

struct ChatAttachmentTile: View {
    let attachment: ModelAttachment
    let open: () -> Void
    var remove: (() -> Void)? = nil

    private var thumbnail: UIImage? {
        guard let data = attachment.imageData,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways as String: true,
                kCGImageSourceThumbnailMaxPixelSize as String: 108
              ] as CFDictionary) else { return nil }
        return UIImage(cgImage: image)
    }

    var body: some View {
        HStack(spacing: 0) {
            Button(action: open) {
                HStack(spacing: 8) {
                    Group {
                        if let image = thumbnail {
                            Image(uiImage: image).resizable().scaledToFill()
                        } else {
                            Image(systemName: attachment.mime == "image/jpeg" ? "photo" : "doc.text")
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                    .frame(width: 36, height: 36)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: attachment.name).font(.footnote.weight(.semibold)).lineLimit(1).truncationMode(.middle)
                        Text(attachment.kindLabel).font(.caption2).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: 144, alignment: .leading)
                }
                .padding(6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("预览附件：\(attachment.name)，\(attachment.kindLabel)"))
            if let remove {
                Button(action: remove) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("移除附件：\(attachment.name)"))
            }
        }
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
    }
}

struct ChatAttachmentPreview: View {
    let attachment: ModelAttachment
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(verbatim: attachment.name).font(.headline).textSelection(.enabled)
                    if let data = attachment.imageData, let image = UIImage(data: data) {
                        Image(uiImage: image).resizable().scaledToFit()
                            .accessibilityLabel(Text(verbatim: attachment.name))
                        Text("图片已转换为 JPEG 并移除源文件元数据。")
                            .font(.footnote).foregroundStyle(.secondary)
                    } else if let text = attachment.extractedText {
                        if attachment.mime == "application/pdf" {
                            Text("仅显示 PDF 提取的文字，不含页面图像，不做 OCR。")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        Text(verbatim: text).textSelection(.enabled)
                    } else if let data = attachment.originalData {
                        VStack(alignment: .leading, spacing: 8) {
                            Label("原始文件已保留在 Orbit（\(ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file))）", systemImage: "doc")
                            Text("没有可供模型读取的内容，原始文件不会发送给模型。可通过右上角的分享按钮保存原件或交给其他应用。")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    } else {
                        Text("此附件没有可显示的内容。").foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
            .navigationTitle("附件预览").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let data = attachment.originalData, data.count <= ChatAttachmentImport.maxOriginalData {
                    ShareLink(item: ChatAttachmentShare(name: ChatAttachmentImport.filename(attachment.name), data: data),
                              preview: SharePreview(attachment.name)) { Image(systemName: "square.and.arrow.up") }
                        .accessibilityLabel("分享原始文件")
                }
                Button("完成") { dismiss() }
            }
        }
    }
}

private struct ChatAttachmentShare: Transferable {
    let name: String
    let data: Data

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .data) { item in
            // Do not pass a live picker URL or persisted workspace file to another app.
            // Create a protected temporary copy only when a share target requests it.
            let manager = FileManager.default
            let root = manager.temporaryDirectory.appendingPathComponent("OrbitAttachmentShares", isDirectory: true)
            try manager.createDirectory(at: root, withIntermediateDirectories: true)
            let now = Date()
            if let previous = try? manager.contentsOfDirectory(at: root, includingPropertiesForKeys: [.contentModificationDateKey]) {
                for folder in previous where UUID(uuidString: folder.lastPathComponent) != nil {
                    if let modified = try? folder.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                       now.timeIntervalSince(modified) > 86_400 {
                        try? manager.removeItem(at: folder)
                    }
                }
            }
            let folder = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try manager.createDirectory(at: folder, withIntermediateDirectories: false)
            let file = folder.appendingPathComponent(item.name, isDirectory: false)
            do {
                try item.data.write(to: file, options: [.atomic, .completeFileProtection])
                return SentTransferredFile(file)
            } catch {
                try? manager.removeItem(at: folder)
                throw error
            }
        }
        .suggestedFileName { $0.name }
    }
}

private extension ModelAttachment {
    var kindLabel: String {
        if imageData != nil { return "JPEG 图片" }
        if extractedText == nil, originalData != nil { return "原始文件 · 模型不可读" }
        return switch mime {
        case "application/pdf": "PDF · 本地提取文字"
        case "text/plain": "文本 · 本地预览"
        case "text/csv": "CSV · 本地预览"
        case "text/markdown": "Markdown · 本地预览"
        case "application/vnd.openxmlformats-officedocument.wordprocessingml.document": "DOCX · 本地提取文字"
        case "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet": "XLSX · 本地提取单元格"
        default: "附件"
        }
    }
}
