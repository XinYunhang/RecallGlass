import SwiftUI
import SwiftData

enum AppTab: Hashable {
    case feed
    case sources
}

struct RootTabView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase

    @Query(sort: \CollectedItem.createdAt, order: .reverse)
    private var items: [CollectedItem]

    @State private var selectedTab: AppTab = .feed
    @State private var showingAddSheet = false

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab("瀑布流", systemImage: "square.grid.2x2", value: AppTab.feed) {
                NavigationStack {
                    feedSkeletonContent
                        .navigationTitle("Recall")
                        .toolbar { addLinkToolbar }
                }
            }

            Tab("分类", systemImage: "square.stack.3d.up", value: AppTab.sources) {
                NavigationStack {
                    sourcesSkeletonContent
                        .navigationTitle("分类")
                        .toolbar { addLinkToolbar }
                }
            }
        }
        .sheet(isPresented: $showingAddSheet) {
            AddLinkSheet()
        }
        .task {
            _ = await ContentImportManager.shared.processPendingShareQueue(modelContext: modelContext)
        }
        .onChange(of: scenePhase) { _, newPhase in
            guard newPhase == .active else { return }
            Task {
                _ = await ContentImportManager.shared.processPendingShareQueue(modelContext: modelContext)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .recallProcessPendingQueue)) { _ in
            Task {
                _ = await ContentImportManager.shared.processPendingShareQueue(modelContext: modelContext)
            }
        }
    }

    @ToolbarContentBuilder
    private var addLinkToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                showingAddSheet = true
            } label: {
                Image(systemName: "plus")
            }
            .accessibilityLabel("新建收藏")
        }
    }

    private var feedSkeletonContent: some View {
        ScrollView {
            VStack(spacing: 12) {
                ImportProgressBanner()

                if items.isEmpty {
                    ContentUnavailableView {
                        Label("还没有收藏内容", systemImage: "tray")
                    } description: {
                        Text("点击右上角 + 粘贴链接，或通过系统分享菜单存入 Recall。")
                    } actions: {
                        Button {
                            showingAddSheet = true
                        } label: {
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
                } else {
                    LazyVStack(spacing: 10) {
                        ForEach(items) { item in
                            itemVerificationRow(item)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                }
            }
        }
        .background(DotGridBackground())
    }

    private var sourcesSkeletonContent: some View {
        let grouped = Dictionary(grouping: items, by: \.platform)
        let activePlatforms = SourcePlatform.allCases.filter { !(grouped[$0]?.isEmpty ?? true) }

        return ScrollView {
            VStack(spacing: 12) {
                ImportProgressBanner()

                if activePlatforms.isEmpty {
                    ContentUnavailableView(
                        "暂无来源分组",
                        systemImage: "square.stack.3d.up",
                        description: Text("导入内容后会自动按抖音、X、小红书、B站、网页等来源聚合。")
                    )
                    .padding(.top, 64)
                } else {
                    LazyVStack(spacing: 10) {
                        ForEach(activePlatforms, id: \.self) { platform in
                            let count = grouped[platform]?.count ?? 0
                            HStack(spacing: 12) {
                                PlatformBadge(platform: platform)
                                Text(platform.displayName)
                                    .font(.headline)
                                Spacer()
                                Text("\(count) 条")
                                    .font(.subheadline.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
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
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                }
            }
        }
        .background(DotGridBackground())
    }

    private func itemVerificationRow(_ item: CollectedItem) -> some View {
        HStack(spacing: 12) {
            CachedLocalImage(
                localPath: item.coverLocalPath,
                remoteURL: item.coverRemoteURL,
                contentMode: .fill,
                maxPixelSize: 240
            )
            .frame(width: 56, height: 56)
            .clipShape(RoundedRectangle(cornerRadius: AppMetrics.cardInnerRadius, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text(item.displayExcerpt)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(2)

                HStack(spacing: 6) {
                    PlatformBadge(platform: item.platform)
                    Text("\(item.mediaItems.count) 媒体")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 4)
        }
        .padding(AppMetrics.cardPadding)
        .background(
            AppPalette.cardSurface,
            in: RoundedRectangle(cornerRadius: AppMetrics.cardOuterRadius, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: AppMetrics.cardOuterRadius, style: .continuous)
                .stroke(AppPalette.hairline, lineWidth: 1)
        )
        .contextMenu {
            Button(role: .destructive) {
                deleteItem(item)
            } label: {
                Label("删除", systemImage: "trash")
            }
        }
    }

    private func deleteItem(_ item: CollectedItem) {
        MediaStorageManager.shared.deleteMedia(for: item.id)
        modelContext.delete(item)
        try? modelContext.save()
    }
}
