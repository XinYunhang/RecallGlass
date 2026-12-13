import SwiftUI
import SwiftData
import UIKit

struct FeedTabView: View {
    let items: [CollectedItem]
    let onTapAdd: () -> Void

    @Environment(\.modelContext) private var modelContext
    @Environment(\.openURL) private var openURL

    @State private var path = NavigationPath()
    @State private var searchText = ""
    @State private var showingSettings = false
    @State private var refreshErrorMessage: String?

    private var filteredItems: [CollectedItem] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return items }
        return items.filter { $0.matchesSearch(query) }
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: 12) {
                    ImportProgressBanner()

                    if items.isEmpty {
                        emptyFeedView
                    } else if filteredItems.isEmpty {
                        ContentUnavailableView.search(text: searchText)
                            .padding(.top, 48)
                    } else {
                        MasonryGrid(
                            items: filteredItems,
                            spacing: 12,
                            heightEstimate: FeedCardView.estimatedHeight
                        ) { item in
                            feedCardLink(for: item)
                        }
                        .padding(.horizontal, 14)
                        .padding(.top, 4)
                        .padding(.bottom, 24)
                    }
                }
            }
            .background(DotGridBackground())
            .navigationBarTitleDisplayMode(.inline)
            .searchable(
                text: $searchText,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "搜索收藏内容"
            )
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Text("Recall")
                        .font(.title2.bold())
                        .fixedSize(horizontal: true, vertical: false)
                }
                .sharedBackgroundVisibility(.hidden)

                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("设置")
                }
            }
            .toolbar(.visible, for: .tabBar)
            .navigationDestination(for: UUID.self) { itemID in
                if let item = items.first(where: { $0.id == itemID }) {
                    ItemDetailView(item: item)
                } else {
                    ContentUnavailableView("内容已删除", systemImage: "trash")
                }
            }
            .sheet(isPresented: $showingSettings) {
                SettingsSheet(items: items)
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
    }

    private func feedCardLink(for item: CollectedItem) -> some View {
        NavigationLink(value: item.id) {
            FeedCardView(item: item)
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

    private var emptyFeedView: some View {
        ContentUnavailableView {
            Label("还没有收藏内容", systemImage: "tray")
        } description: {
            Text("点击底部「添加」粘贴链接，或通过系统分享菜单存入 Recall。")
        } actions: {
            Button(action: onTapAdd) {
                Text("新建收藏")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppPalette.inkCapsuleText)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(AppPalette.inkCapsule, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.top, 64)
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
