import SwiftUI
import SwiftData

private struct LightboxRequest: Identifiable {
    let id = UUID()
    let assets: [MediaAsset]
    let index: Int
}

struct ItemDetailView: View {
    let item: CollectedItem

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var currentMediaIndex = 0
    @State private var lightboxRequest: LightboxRequest?
    @State private var showingAddSupplement = false
    @State private var showingTagEditor = false
    @State private var isBusy = false
    @State private var feedbackTitle = ""
    @State private var feedbackMessage: String?
    @State private var successTick = 0
    @State private var errorTick = 0
    @State private var isViewActive = false
    @State private var pendingDeleteOnDisappear = false

    private var displayAssets: [MediaAsset] {
        if !item.mediaItems.isEmpty { return item.mediaItems }
        guard (item.coverLocalPath?.isEmpty == false) || (item.coverRemoteURL?.isEmpty == false) else {
            return []
        }
        return [
            MediaAsset(
                kind: .staticImage,
                remoteImageURL: item.coverRemoteURL,
                localImagePath: item.coverLocalPath,
                width: Int(max(item.coverWidth, 1)),
                height: Int(max(item.coverHeight, 1))
            )
        ]
    }

    private var openableURL: URL? {
        let raw = item.canonicalURL.isEmpty ? item.sourceURL : item.canonicalURL
        return URL(string: raw)
    }

    var body: some View {
        let assets = displayAssets

        ScrollView {
            VStack(spacing: 14) {
                if !assets.isEmpty {
                    DetailMediaCarousel(
                        assets: assets,
                        currentIndex: $currentMediaIndex,
                        onSaveAsset: { saveMedia($0) },
                        onOpenLightbox: { idx in
                            guard isViewActive else { return }
                            lightboxRequest = LightboxRequest(assets: assets, index: idx)
                        }
                    )
                }

                DetailMetadataCard(
                    item: item,
                    openableURL: openableURL,
                    onOpenOriginal: { openURL($0) },
                    onEditTags: { showingTagEditor = true }
                )

                ItemSupplementsSection(
                    supplements: item.supplements,
                    onTapAdd: { showingAddSupplement = true },
                    onOpenMedia: { mediaList, idx in
                        guard isViewActive else { return }
                        lightboxRequest = LightboxRequest(assets: mediaList, index: idx)
                    },
                    onDelete: { deleteSupplement($0) }
                )
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .background(DotGridBackground())
        .allowsHitTesting(isViewActive)
        .navigationTitle(item.platform.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { detailToolbar(assets: assets) }
        .fullScreenCover(item: $lightboxRequest) { request in
            MediaLightboxView(assets: request.assets, initialIndex: request.index)
        }
        .sheet(isPresented: $showingAddSupplement) {
            AddSupplementSheet(itemID: item.id) { newSupplement in
                addSupplement(newSupplement)
            }
        }
        .sheet(isPresented: $showingTagEditor) {
            TagEditorSheet(item: item)
        }
        .sensoryFeedback(.success, trigger: successTick)
        .sensoryFeedback(.error, trigger: errorTick)
        .alert(feedbackTitle, isPresented: Binding(
            get: { feedbackMessage != nil },
            set: { if !$0 { feedbackMessage = nil } }
        )) {
            Button("好的", role: .cancel) { feedbackMessage = nil }
        } message: {
            Text(feedbackMessage ?? "")
        }
        .onAppear {
            isViewActive = true
        }
        .onDisappear {
            isViewActive = false
            lightboxRequest = nil
            performPendingDeleteIfNeeded()
        }
    }

    @ToolbarContentBuilder
    private func detailToolbar(assets: [MediaAsset]) -> some ToolbarContent {
        if let url = openableURL {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: url) {
                    Image(systemName: "square.and.arrow.up")
                }
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                if assets.indices.contains(currentMediaIndex) {
                    Button {
                        saveMedia(assets[currentMediaIndex])
                    } label: {
                        Label("保存当前媒体到相册", systemImage: "arrow.down.to.line")
                    }
                    .disabled(isBusy)
                }

                if let url = openableURL {
                    Button { openURL(url) } label: {
                        Label("在浏览器中打开", systemImage: "safari")
                    }
                }

                Button { refreshItem() } label: {
                    Label("重新抓取媒体", systemImage: "arrow.clockwise")
                }
                .disabled(isBusy)

                Divider()

                Button(role: .destructive) { deleteItem() } label: {
                    Label("删除本条收藏", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
        }
    }

    private func saveMedia(_ asset: MediaAsset) {
        guard !isBusy else { return }
        isBusy = true
        Task {
            defer { isBusy = false }
            do {
                let message = try await LivePhotoSaver.save(asset: asset)
                successTick += 1
                feedbackTitle = "已保存"
                feedbackMessage = message
            } catch {
                errorTick += 1
                feedbackTitle = "保存失败"
                feedbackMessage = error.localizedDescription
            }
        }
    }

    private func refreshItem() {
        guard !isBusy else { return }
        isBusy = true
        Task {
            defer { isBusy = false }
            do {
                try await ContentImportManager.shared.refreshMedia(for: item, modelContext: modelContext)
                successTick += 1
                feedbackTitle = "刷新完成"
                feedbackMessage = "已重新抓取最新媒体与元数据"
            } catch {
                errorTick += 1
                feedbackTitle = "刷新失败"
                feedbackMessage = error.localizedDescription
            }
        }
    }

    private func deleteItem() {
        pendingDeleteOnDisappear = true
        dismiss()
    }

    private func addSupplement(_ supplement: PostSupplement) {
        var updated = item.supplements
        updated.append(supplement)
        item.supplements = updated
        try? modelContext.save()
    }

    private func deleteSupplement(_ supplement: PostSupplement) {
        MediaStorageManager.shared.deleteSupplementMedia(supplement)
        var updated = item.supplements
        updated.removeAll { $0.id == supplement.id }
        item.supplements = updated
        try? modelContext.save()
    }

    private func performPendingDeleteIfNeeded() {
        guard pendingDeleteOnDisappear else { return }
        pendingDeleteOnDisappear = false
        let itemID = item.id
        MediaStorageManager.shared.deleteMedia(for: itemID)
        modelContext.delete(item)
        try? modelContext.save()
    }
}
