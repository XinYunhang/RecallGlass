import SwiftUI
import SwiftData
import UIKit

struct SourceFeedView: View {
    let platform: SourcePlatform
    let items: [CollectedItem]

    @Environment(\.modelContext) private var modelContext
    @Environment(\.openURL) private var openURL

    @Namespace private var sourceItemZoomNamespace
    @State private var searchText = ""
    @State private var refreshErrorMessage: String?

    private var filteredItems: [CollectedItem] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return items }
        return items.filter { $0.matchesSearch(query) }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                if items.isEmpty {
                    ContentUnavailableView(
                        "暂无\(platform.displayName)收藏",
                        systemImage: platform.systemIcon,
                        description: Text("该来源下的收藏已清空。")
                    )
                    .padding(.top, 64)
                } else if filteredItems.isEmpty {
                    ContentUnavailableView.search(text: searchText)
                        .padding(.top, 48)
                } else {
                    MasonryGrid(
                        items: filteredItems,
                        spacing: 12,
                        heightEstimate: FeedCardView.estimatedHeight
                    ) { item in
                        sourceCardLink(for: item)
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 4)
                    .padding(.bottom, 24)
                }
            }
        }
        .background(DotGridBackground())
        .navigationTitle(platform.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(
            text: $searchText,
            placement: .navigationBarDrawer(displayMode: .automatic),
            prompt: "在\(platform.displayName)中搜索"
        )
        .navigationDestination(for: UUID.self) { itemID in
            Group {
                if let item = items.first(where: { $0.id == itemID }) {
                    ItemDetailView(item: item)
                } else {
                    ContentUnavailableView("内容已删除", systemImage: "trash")
                }
            }
            .navigationTransition(.zoom(sourceID: itemID, in: sourceItemZoomNamespace))
        }
        .alert("刷新媒体失败", isPresented: Binding(
            get: { refreshErrorMessage != nil },
            set: { if !$0 { refreshErrorMessage = nil } }
        )) {
            Button("好的", role: .cancel) { refreshErrorMessage = nil }
        } message: {
            Text(refreshErrorMessage ?? "")
        }
    }

    private func sourceCardLink(for item: CollectedItem) -> some View {
        NavigationLink(value: item.id) {
            FeedCardView(item: item)
                .matchedTransitionSource(id: item.id, in: sourceItemZoomNamespace) { source in
                    source.clipShape(RoundedRectangle(cornerRadius: AppMetrics.cardOuterRadius, style: .continuous))
                }
        }
        .buttonStyle(.plain)
        .contextMenu {
            cardContextMenu(for: item)
        }
    }

    @ViewBuilder
    private func cardContextMenu(for item: CollectedItem) -> some View {
        let link = item.canonicalURL.isEmpty ? item.sourceURL : item.canonicalURL

        if !link.isEmpty {
            Button {
                UIPasteboard.general.string = link
            } label: {
                Label("复制链接", systemImage: "doc.on.doc")
            }

            if let url = URL(string: link) {
                Button {
                    openURL(url)
                } label: {
                    Label("在浏览器中打开", systemImage: "safari")
                }
            }
        }

        Button {
            refreshItem(item)
        } label: {
            Label("重新提取媒体", systemImage: "arrow.clockwise")
        }

        Divider()

        Button(role: .destructive) {
            deleteItem(item)
        } label: {
            Label("删除收藏", systemImage: "trash")
        }
    }

    private func refreshItem(_ item: CollectedItem) {
        Task {
            do {
                try await ContentImportManager.shared.refreshMedia(for: item, modelContext: modelContext)
            } catch {
                refreshErrorMessage = error.localizedDescription
            }
        }
    }

    private func deleteItem(_ item: CollectedItem) {
        MediaStorageManager.shared.deleteMedia(for: item.id)
        modelContext.delete(item)
        try? modelContext.save()
    }
}
