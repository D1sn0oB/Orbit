import ImageIO
import PhotosUI
import SwiftUI
import UIKit

struct ChatAttachmentPicker: View {
    @Binding var attachments: [ModelAttachment]
    @Binding var loading: Bool
    @Binding var notice: String?
    let willPresent: () -> Void
    @State private var photos = [PhotosPickerItem]()
    @State private var showingPhotos = false
    @State private var showingFiles = false
    @State private var job: Task<Void, Never>?

    private var slots: Int { max(0, ChatAttachmentImport.countLimit - attachments.count) }

    var body: some View {
        Menu {
            Button("照片图库", systemImage: "photo.on.rectangle") {
                willPresent()
                showingPhotos = true
            }
            Button("文件（最多 12 MiB，支持文档与任意文件）", systemImage: "folder") {
                willPresent()
                showingFiles = true
            }
        } label: {
            Image(systemName: "paperclip")
                .font(.title3.weight(.semibold))
                .frame(width: 44, height: 44)
                .background(Color(uiColor: .secondarySystemBackground), in: Circle())
        }
        .accessibilityLabel("添加附件")
        .disabled(loading || slots == 0)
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
        .fileImporter(isPresented: $showingFiles, allowedContentTypes: ChatAttachmentImport.fileTypes,
                      allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls): load(urls) { try await ChatAttachmentImport.file($0) }
            case .failure(let error):
                if (error as NSError).code != NSUserCancelledError {
                    notice = ChatAttachmentImport.Issue.unreadable.errorDescription
                }
            }
        }
        .onDisappear { job?.cancel(); job = nil; loading = false }
    }

    private func load<Item>(_ items: [Item], using importItem: @escaping (Item) async throws -> ChatAttachmentImport.Payload) {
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
                        ?? "无法导入所选附件。请确认文件可打开且未超过大小限制。"
                    if !issues.contains(description) { issues.append(description) }
                }
            }
            if items.count > capacity { issues.append("每条消息最多添加 \(ChatAttachmentImport.countLimit) 个附件，已跳过多选的文件。") }
            notice = issues.isEmpty ? nil : issues.joined(separator: "\n")
            loading = false
            job = nil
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
                    } else if let text = attachment.extractedText {
                        if attachment.mime == "application/pdf" {
                            Text("仅显示 PDF 提取的文字，不含页面图像，不做 OCR。")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        Text(verbatim: text).textSelection(.enabled)
                    } else if let data = attachment.originalData {
                        VStack(alignment: .leading, spacing: 8) {
                            Label("原始文件已安全保留（\(ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file))）", systemImage: "doc.richtext")
                            Text("此格式不在本地解析；可使用右上角导出或系统“快速查看”打开。")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    } else {
                        Text("此附件没有可显示的内容。可在发送后由目标应用处理。").foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
            .navigationTitle("附件预览").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let data = attachment.originalData {
                    ShareLink(item: data, preview: SharePreview(attachment.name)) { Image(systemName: "square.and.arrow.up") }
                        .accessibilityLabel("导出附件")
                }
                Button("完成") { dismiss() }
            }
        }
    }
}

private extension ModelAttachment {
    var kindLabel: String {
        switch mime {
        case "image/jpeg": "JPEG 图片"
        case "application/pdf": "PDF · 本地提取文字"
        case "text/plain": "文本 · 本地预览"
        case "text/csv": "CSV · 本地预览"
        case "text/markdown": "Markdown · 本地预览"
        case "application/vnd.openxmlformats-officedocument.wordprocessingml.document": "DOCX · 本地提取文字"
        case "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet": "XLSX · 本地提取单元格"
        case "audio/mpeg", "audio/mp4", "video/mp4", "video/quicktime": "媒体文件 · 原始内容"
        default: "附件"
        }
    }
}
