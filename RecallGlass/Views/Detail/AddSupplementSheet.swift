import SwiftUI
import PhotosUI

struct AddSupplementSheet: View {
    let itemID: UUID
    let onSave: (PostSupplement) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var kind: SupplementKind = .note
    @State private var text = ""
    @State private var linkText = ""
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var attachments: [DraftMediaAttachment] = []
    @State private var isLoadingMedia = false
    @State private var isSaving = false

    private var canSave: Bool {
        !isSaving && !isLoadingMedia && (
            !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
            !linkText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
            !attachments.isEmpty
        )
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    Picker("类型", selection: $kind) {
                        ForEach(SupplementKind.allCases) { option in
                            Text(option.displayName).tag(option)
                        }
                    }
                    .pickerStyle(.segmented)

                    textInputCard
                    mediaPickerCard
                    linkInputCard
                }
                .padding(16)
            }
            .background(DotGridBackground())
            .navigationTitle("添加补充")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        MediaStorageManager.shared.cleanupDraftVideos(attachments)
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        saveSupplement()
                    }
                    .disabled(!canSave)
                }
            }
            .onChange(of: pickerItems) { _, newItems in
                guard !newItems.isEmpty else { return }
                Task { await loadPickedItems(newItems) }
            }
        }
    }

    private var textInputCard: some View {
        cardContainer {
            Text(kind == .note ? "个人笔记" : "摘录评论")
                .font(.subheadline.weight(.medium))

            TextField(
                kind == .note ? "记录想法、要点或后续批注..." : "粘贴或输入评论内容...",
                text: $text,
                axis: .vertical
            )
            .lineLimit(4...8)
            .padding(12)
            .background(
                AppPalette.subtleSurface,
                in: RoundedRectangle(cornerRadius: AppMetrics.cardInnerRadius, style: .continuous)
            )
        }
    }

    private var mediaPickerCard: some View {
        cardContainer {
            HStack {
                Text("图片 / 视频")
                    .font(.subheadline.weight(.medium))
                Spacer()
                if isLoadingMedia {
                    ProgressView().controlSize(.small)
                }
                PhotosPicker(
                    selection: $pickerItems,
                    maxSelectionCount: 9,
                    matching: .any(of: [.images, .videos])
                ) {
                    Label("选取媒体", systemImage: "photo.on.rectangle.angled")
                        .font(.footnote.weight(.medium))
                }
            }

            if !attachments.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(attachments) { att in
                            attachmentPreview(att)
                        }
                    }
                }
            }
        }
    }

    private var linkInputCard: some View {
        cardContainer {
            HStack {
                Text("延伸链接")
                    .font(.subheadline.weight(.medium))
                Spacer()
                PasteButton(payloadType: String.self) { strings in
                    if let first = strings.first {
                        linkText = first
                    }
                }
                .buttonBorderShape(.capsule)
                .controlSize(.small)
            }

            TextField("https://...", text: $linkText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .padding(12)
                .background(
                    AppPalette.subtleSurface,
                    in: RoundedRectangle(cornerRadius: AppMetrics.cardInnerRadius, style: .continuous)
                )
        }
    }

    private func cardContainer<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10, content: content)
            .padding(14)
            .background(
                AppPalette.cardSurface,
                in: RoundedRectangle(cornerRadius: AppMetrics.cardOuterRadius, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: AppMetrics.cardOuterRadius, style: .continuous)
                    .stroke(AppPalette.hairline, lineWidth: 1)
            )
    }

    private func attachmentPreview(_ att: DraftMediaAttachment) -> some View {
        ZStack(alignment: .topTrailing) {
            Group {
                if let img = att.previewImage {
                    Image(uiImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    Rectangle().fill(AppPalette.subtleSurface)
                }
            }
            .frame(width: 78, height: 78)
            .clipped()
            .overlay {
                if att.isVideo {
                    Image(systemName: "play.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(6)
                        .background(.black.opacity(0.55), in: Circle())
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: AppMetrics.cardInnerRadius, style: .continuous))

            Button {
                if let url = att.videoTempURL {
                    try? FileManager.default.removeItem(at: url)
                }
                attachments.removeAll { $0.id == att.id }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(.white, .black.opacity(0.65))
            }
            .buttonStyle(.plain)
            .padding(4)
        }
    }

    private func loadPickedItems(_ items: [PhotosPickerItem]) async {
        isLoadingMedia = true
        defer {
            isLoadingMedia = false
            pickerItems = []
        }
        let loaded = await MediaStorageManager.shared.loadSupplementDrafts(from: items)
        attachments.append(contentsOf: loaded)
    }

    private func saveSupplement() {
        guard canSave else { return }
        isSaving = true
        let supplementID = UUID()
        let drafts = attachments
        let cleanText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanLink = normalizedLink(from: linkText)
        let selectedKind = kind

        Task {
            let savedAssets = await MediaStorageManager.shared.persistSupplementDrafts(
                drafts,
                itemID: itemID,
                supplementID: supplementID
            )
            let supplement = PostSupplement(
                id: supplementID,
                kind: selectedKind,
                text: cleanText,
                linkURL: cleanLink,
                mediaAssets: savedAssets,
                createdAt: Date()
            )
            onSave(supplement)
            dismiss()
        }
    }

    private func normalizedLink(from raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let extracted = LinkSanitizer.extractURL(from: trimmed) {
            return extracted.absoluteString
        }
        return trimmed
    }
}
