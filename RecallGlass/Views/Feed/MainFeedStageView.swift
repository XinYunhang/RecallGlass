import SwiftUI
import SwiftData
import UIKit

struct MainFeedStageView: View {
    let items: [CollectedItem]
    @Binding var path: NavigationPath
    @Binding var activeFilter: FeedFilter
    let onOpenDrawer: () -> Void
    let onOpenComposer: () -> Void

    @Environment(\.modelContext) private var modelContext
    @Environment(\.openURL) private var openURL

    @State private var searchText = ""
    @State private var isSearchExpanded = false
    @State private var refreshErrorMessage: String?
    @FocusState private var isSearchFocused: Bool

    private var filteredItems: [CollectedItem] {
        let byFilter = items.filter { activeFilter.matches($0) }
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return byFilter }
        return byFilter.filter { $0.matchesSearch(query) }
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: 12) {
                    if isSearchExpanded {
                        searchBarCapsule
                            .padding(.horizontal, 14)
                            .padding(.top, 4)
                    }

                    if activeFilter.isFiltered {
                        activeFilterBar
                            .padding(.horizontal, 14)
                    }

                    ImportProgressBanner()

                    if items.isEmpty {
                        emptyFeedView
                    } else if filteredItems.isEmpty {
                        ContentUnavailableView.search(text: searchText.isEmpty ? activeFilter.title : searchText)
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
                        .padding(.bottom, 100)
                    }
                }
            }
            .background(DotGridBackground())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: onOpenDrawer) {
                        HStack(spacing: 7) {
                            Image(systemName: "line.3.horizontal")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.secondary)
                            Text(activeFilter.title)
                                .font(.title2.bold())
                                .foregroundStyle(.primary)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("打开侧边栏")
                }
                .sharedBackgroundVisibility(.hidden)

                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        toggleSearch()
                    } label: {
                        Image(systemName: isSearchExpanded ? "xmark" : "magnifyingglass")
                            .font(.system(size: 15, weight: .medium))
                    }
                    .accessibilityLabel(isSearchExpanded ? "关闭搜索" : "搜索")
                }
            }
            .navigationDestination(for: UUID.self) { itemID in
                if let item = items.first(where: { $0.id == itemID }) {
                    ItemDetailView(item: item)
                } else {
                    ContentUnavailableView("内容已删除", systemImage: "trash")
                }
            }
            .alert("刷新媒体失败", isPresented: Binding(
                get: { refreshErrorMessage != nil },
                set: { if !$0 { refreshErrorMessage = nil } }
            )) {
                Button("好的", role: .cancel) { refreshErrorMessage = nil }
            } message: { Text(refreshErrorMessage ?? "") }
        }
    }

    private var searchBarCapsule: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.footnote.weight(.medium))
                .foregroundStyle(.secondary)

            TextField("搜索标题、正文、笔记或链接...", text: $searchText)
                .focused($isSearchFocused)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)

            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(AppPalette.cardSurface, in: Capsule())
        .overlay(Capsule().stroke(AppPalette.hairline, lineWidth: 0.75))
    }

    private var activeFilterBar: some View {
        HStack(spacing: 8) {
            Text("当前筛选：\(activeFilter.title)")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            Spacer()
            Button {
                activeFilter = .all
            } label: {
                Label("显示全部", systemImage: "xmark.circle.fill")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(AppPalette.subtleSurface, in: Capsule())
    }

    private func feedCardLink(for item: CollectedItem) -> some View {
        NavigationLink(value: item.id) {
            FeedCardView(item: item)
        }
        .buttonStyle(CardPressButtonStyle())
        .contextMenu {
            cardContextMenu(for: item)
        }
    }

    @ViewBuilder
    private func cardContextMenu(for item: CollectedItem) -> some View {
        let link = item.canonicalURL.isEmpty ? item.sourceURL : item.canonicalURL

        if !link.isEmpty {
            Button { UIPasteboard.general.string = link } label: {
                Label("复制链接", systemImage: "doc.on.doc")
            }
            if let url = URL(string: link) {
                Button { openURL(url) } label: {
                    Label("在浏览器中打开", systemImage: "safari")
                }
            }
        }

        Button { refreshItem(item) } label: {
            Label("重新提取媒体", systemImage: "arrow.clockwise")
        }

        Divider()

        Button(role: .destructive) { deleteItem(item) } label: {
            Label("删除收藏", systemImage: "trash")
        }
    }

    private var emptyFeedView: some View {
        ContentUnavailableView {
            Label("还没有收藏内容", systemImage: "tray")
        } description: {
            Text("点击底部 + 按钮粘贴链接，或通过系统分享菜单存入 Recall。")
        } actions: {
            Button(action: onOpenComposer) {
                Text("新建收藏")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppPalette.inkCapsuleText)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(AppPalette.inkAccent, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.top, 64)
    }

    private func toggleSearch() {
        withAnimation(.easeInOut(duration: 0.2)) {
            if isSearchExpanded {
                searchText = ""
                isSearchFocused = false
                isSearchExpanded = false
            } else {
                isSearchExpanded = true
                isSearchFocused = true
            }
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
