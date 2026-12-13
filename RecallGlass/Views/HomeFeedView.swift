import SwiftUI
import SwiftData
import UIKit

struct ItemDetailRoute: Hashable {
    let itemID: UUID
    let zoomSourceID: String
}

struct HomeFeedView: View {
    enum AppTab: Hashable {
        case feed
        case transfer
        case folders
        case add
    }

    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Query(sort: \CollectedItem.createdAt, order: .reverse) private var allItems: [CollectedItem]
    @Query(sort: \CollectionFolder.sortOrder) private var folders: [CollectionFolder]

    @State private var selectedTab: AppTab = .feed
    @State private var lastContentTab: AppTab = .feed
    @State private var activeFilter: FeedFilter = .all
    @State private var isSearchExpanded = false
    @State private var searchQuery = ""

    @State private var showDrawer = false
    @State private var showAddSheet = false
    @State private var addSheetPrefill = ""
    @State private var showDouyinSession = false
    @State private var showSettings = false

    @State private var detectedClipboardText: String?
    @State private var dismissedClipboardText: String?
    @State private var navigationPath = NavigationPath()
    @State private var bannerMessage: String?

    @Namespace private var cardZoomNamespace
    @State private var openedFolder: OpenedFolderSession?
    @State private var isFolderStageReady = false
    @State private var showNewFolderSheet = false
    @State private var pendingMoveItemForNewFolder: CollectedItem?

    private var importManager: ContentImportManager { ContentImportManager.shared }

    var body: some View {
        NavigationStack(path: $navigationPath) {
            ZStack {
                TabView(selection: $selectedTab) {
                    Tab("瀑布流", systemImage: "square.grid.2x2", value: AppTab.feed) {
                        ZStack {
                            LiquidHeaderBackdrop()
                            feedTabContent
                        }
                        .opacity(selectedTab == .feed ? 1.0 : 0.92)
                        .scaleEffect(selectedTab == .feed ? 1.0 : 0.985)
                        .animation(.smooth(duration: 0.24), value: selectedTab)
                    }

                    Tab("分享导入", systemImage: "arrow.up.arrow.down", value: AppTab.transfer) {
                        ZStack {
                            LiquidHeaderBackdrop()
                            LANTransferView(embeddedInTab: true)
                        }
                        .opacity(selectedTab == .transfer ? 1.0 : 0.92)
                        .scaleEffect(selectedTab == .transfer ? 1.0 : 0.985)
                        .animation(.smooth(duration: 0.24), value: selectedTab)
                    }

                    Tab("文件夹", systemImage: "folder", value: AppTab.folders) {
                        ZStack {
                            LiquidHeaderBackdrop()
                            FoldersTabView(isOverlayActive: isFolderStageReady) { session in
                                isFolderStageReady = false
                                openedFolder = session
                            }
                        }
                        .opacity(selectedTab == .folders ? 1.0 : 0.92)
                        .scaleEffect(selectedTab == .folders ? 1.0 : 0.985)
                        .animation(.smooth(duration: 0.24), value: selectedTab)
                    }

                    Tab("添加", systemImage: "plus", value: AppTab.add, role: .search) {
                        Color.clear
                    }
                }
                .tint(SwissEditorialPalette.inkCapsule)
                .tabBarMinimizeBehavior(.onScrollDown)
                .onChange(of: selectedTab) { oldValue, newValue in
                    if newValue == .add {
                        selectedTab = (oldValue == .add) ? lastContentTab : oldValue
                        openAddSheet()
                    } else {
                        lastContentTab = newValue
                    }
                }

                if let session = openedFolder {
                    FolderUnfoldOverlayView(
                        session: session,
                        cardZoomNamespace: cardZoomNamespace,
                        onStageReady: {
                            isFolderStageReady = true
                        },
                        onClose: {
                            isFolderStageReady = false
                            openedFolder = nil
                        },
                        onSelectTag: { selectedTag in
                            isFolderStageReady = false
                            openedFolder = nil
                            withAnimation(.spring(response: 0.3)) {
                                selectedTab = .feed
                                activeFilter = .tag(selectedTag)
                            }
                        }
                    )
                    .zIndex(200)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: ItemDetailRoute.self) { route in
                if let item = allItems.first(where: { $0.id == route.itemID }) {
                    ItemDetailView(item: item) { selectedTag in
                        navigationPath = NavigationPath()
                        isFolderStageReady = false
                        openedFolder = nil
                        withAnimation(.spring(response: 0.3)) {
                            selectedTab = .feed
                            activeFilter = .tag(selectedTag)
                        }
                    }
                    .navigationTransition(.zoom(sourceID: route.zoomSourceID, in: cardZoomNamespace))
                }
            }
            .navigationDestination(for: UUID.self) { itemID in
                if let item = allItems.first(where: { $0.id == itemID }) {
                    ItemDetailView(item: item) { selectedTag in
                        navigationPath = NavigationPath()
                        isFolderStageReady = false
                        openedFolder = nil
                        withAnimation(.spring(response: 0.3)) {
                            selectedTab = .feed
                            activeFilter = .tag(selectedTag)
                        }
                    }
                }
            }
            .onChange(of: activeFilter) { _, newValue in
                if newValue != .all {
                    selectedTab = .feed
                }
            }
            .sheet(isPresented: $showDrawer) {
                CollectionsDrawerView(activeFilter: $activeFilter, allItems: allItems) { folderID in
                    if let folder = folders.first(where: { $0.id == folderID }) {
                        let idx = folders.firstIndex(where: { $0.id == folderID }) ?? 0
                        openedFolder = OpenedFolderSession(
                            entry: .custom(folder),
                            themeIndex: idx,
                            originRect: CGRect(x: 16, y: 180, width: 340, height: 132)
                        )
                    }
                }
            }
            .sheet(isPresented: $showNewFolderSheet) {
                FolderEditorSheet(
                    mode: .create(defaultIndex: folders.count),
                    initialName: "",
                    initialTheme: BauhausPocketTheme.allCases[folders.count % BauhausPocketTheme.allCases.count]
                ) { name, theme in
                    let folder = CollectionFolder(
                        name: name,
                        iconName: "folder.fill",
                        colorHex: theme.storageHex,
                        sortOrder: folders.count
                    )
                    modelContext.insert(folder)
                    if let targetItem = pendingMoveItemForNewFolder {
                        targetItem.folderID = folder.id
                        showBanner("已创建「\(name)」并移入收藏")
                        pendingMoveItemForNewFolder = nil
                    } else {
                        showBanner("已新建收藏夹「\(name)」")
                    }
                    try? modelContext.save()
                }
            }
            .sheet(isPresented: $showAddSheet) {
                AddLinkSheet(
                    inputText: addSheetPrefill,
                    selectedFolderID: currentFolderIDForAdd
                )
            }
            .sheet(isPresented: $showDouyinSession) {
                DouyinSessionSheet()
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
            }
            .task {
                await syncPendingAndClipboard()
            }
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .active {
                    Task { await syncPendingAndClipboard() }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .recallProcessPendingQueue)) { _ in
                Task { await syncPendingAndClipboard() }
            }
        }
    }

    // MARK: - Tab 0: Home Masonry Feed (Progressive Gaussian Blur Header + Full-Bleed Scroll)

    private var feedHeaderTopPadding: CGFloat {
        var top: CGFloat = 62
        if isSearchExpanded { top += 50 }
        if activeFilter != .all, activeFilterLabel != nil { top += 38 }
        return top
    }

    private var feedTabContent: some View {
        ScrollView {
            VStack(spacing: 8) {
                if !importManager.activeTasks.isEmpty {
                    silentImportProgressStack
                        .padding(.horizontal, 16)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }

                if let clip = detectedClipboardText {
                    clipboardBanner(rawText: clip)
                        .padding(.horizontal, 16)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }

                if let bannerMessage {
                    Text(bannerMessage)
                        .font(.system(size: 12.5, weight: .medium))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .glassEffect(.regular, in: Capsule())
                }

                if filteredItems.isEmpty {
                    if !allItems.isEmpty && activeFilter == .all && searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        allFiledSummaryCard
                            .padding(.top, 18)
                            .padding(.horizontal, 20)
                    } else {
                        emptyStateView
                            .padding(.top, 56)
                            .padding(.horizontal, 28)
                    }
                } else {
                    MasonryGrid(items: filteredItems, spacing: 10, heightEstimate: { item in
                        let cardWidth: CGFloat = 175
                        let imageH = cardWidth / item.coverAspectRatio
                        return imageH + 78
                    }) { item in
                        let zoomKey = "feed-\(item.id.uuidString)"
                        NavigationLink(value: ItemDetailRoute(itemID: item.id, zoomSourceID: zoomKey)) {
                            CollectionCardView(item: item)
                        }
                        .buttonStyle(.plain)
                        .matchedTransitionSource(id: zoomKey, in: cardZoomNamespace) { source in
                            source.clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .draggable(item.id.uuidString)
                        .contextMenu {
                            Button {
                                item.isPinned.toggle()
                                try? modelContext.save()
                            } label: {
                                Label(item.isPinned ? "取消置顶" : "置顶卡片", systemImage: item.isPinned ? "pin.slash" : "pin")
                            }

                            Menu("移动到文件夹") {
                                ForEach(folders) { folder in
                                    Button {
                                        item.folderID = folder.id
                                        try? modelContext.save()
                                        showBanner("已移入「\(folder.name)」")
                                    } label: {
                                        if item.folderID == folder.id {
                                            Label(folder.name, systemImage: "checkmark")
                                        } else {
                                            Text(folder.name)
                                        }
                                    }
                                }

                                if item.folderID != nil {
                                    Divider()
                                    Button("移出当前文件夹") {
                                        item.folderID = nil
                                        try? modelContext.save()
                                    }
                                }

                                Divider()
                                Button {
                                    pendingMoveItemForNewFolder = item
                                    showNewFolderSheet = true
                                } label: {
                                    Label("新建文件夹并移入", systemImage: "folder.badge.plus")
                                }
                            }

                            Button {
                                UIPasteboard.general.string = item.sourceURL
                            } label: {
                                Label("复制原链接", systemImage: "link")
                            }

                            Button(role: .destructive) {
                                MediaStorageManager.shared.deleteMedia(for: item.id)
                                modelContext.delete(item)
                                try? modelContext.save()
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                }
            }
            .padding(.top, feedHeaderTopPadding)
            .padding(.bottom, 28)
        }
        .scrollClipDisabled()
        .scrollDismissesKeyboard(.interactively)
        .overlay(alignment: .top) {
            ProgressiveBlurTopHeader {
                VStack(spacing: 8) {
                    topLiquidBar

                    if isSearchExpanded {
                        inlineSearchBar
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }

                    if activeFilter != .all, let filterLabel = activeFilterLabel {
                        HStack {
                            Button {
                                withAnimation(.spring(response: 0.25)) {
                                    activeFilter = .all
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(SwissEditorialPalette.persimmon)
                                        .frame(width: 6, height: 6)
                                    Text(filterLabel)
                                        .font(.system(size: 13, weight: .semibold))
                                    Image(systemName: "xmark")
                                        .font(.system(size: 10.5, weight: .bold))
                                        .foregroundStyle(.secondary)
                                }
                                .foregroundStyle(.primary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .glassEffect(.regular.interactive(), in: Capsule())
                            }
                            .buttonStyle(.plain)

                            Spacer()
                        }
                        .transition(.move(edge: .top).combined(with: .opacity))
                    }
                }
            }
        }
    }

    // MARK: - Top Header (Compact Short "Recall" Pill)

    private var topLiquidBar: some View {
        GlassEffectContainer(spacing: 12) {
            HStack(spacing: 10) {
                Text("Recall")
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .tracking(-0.3)
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 18)
                    .frame(height: 40)
                    .glassEffect(.regular, in: Capsule())

                Spacer()

                Button {
                    withAnimation(.spring(response: 0.28)) {
                        isSearchExpanded.toggle()
                        if !isSearchExpanded { searchQuery = "" }
                    }
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(isSearchExpanded ? SwissEditorialPalette.persimmon : Color.primary)
                        .frame(width: 40, height: 40)
                        .contentShape(Circle())
                        .glassEffect(.regular.interactive(), in: Circle())
                }
                .buttonStyle(.plain)

                Menu {
                    Button {
                        addSheetPrefill = UIPasteboard.general.string ?? ""
                        showAddSheet = true
                    } label: {
                        Label("粘贴链接并提取", systemImage: "doc.on.clipboard")
                    }

                    Button {
                        showDrawer = true
                    } label: {
                        Label("收藏夹与标签", systemImage: "tag")
                    }

                    Button {
                        showDouyinSession = true
                    } label: {
                        Label("平台网页会话（登录/过验证）", systemImage: "person.badge.key")
                    }

                    Button {
                        showSettings = true
                    } label: {
                        Label("设置与备份", systemImage: "gearshape")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(.primary)
                        .frame(width: 40, height: 40)
                        .contentShape(Circle())
                        .glassEffect(.regular.interactive(), in: Circle())
                }
            }
        }
    }

    // MARK: - Helper Views & State

    private func openAddSheet() {
        addSheetPrefill = ""
        showAddSheet = true
    }

    private var activeFilterLabel: String? {
        switch activeFilter {
        case .all:
            return nil
        case .favorites:
            return "置顶收藏"
        case .platform(let p):
            return p.displayName
        case .folder(let fid):
            return folders.first(where: { $0.id == fid })?.name ?? "文件夹"
        case .tag(let tag):
            return "#\(tag)"
        }
    }

    private var silentImportProgressStack: some View {
        VStack(spacing: 6) {
            ForEach(importManager.activeTasks) { task in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        PlatformBadge(platform: task.platform)

                        Text(task.stageText)
                            .font(.system(size: 12.5, weight: .medium))
                            .lineLimit(1)

                        Spacer()

                        switch task.state {
                        case .running:
                            Text("\(Int((task.progress * 100).rounded()))%")
                                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(.secondary)
                        case .completed:
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                        case .failed:
                            HStack(spacing: 8) {
                                Button("重试") {
                                    importManager.retryTask(id: task.id, modelContext: modelContext)
                                }
                                .font(.system(size: 12, weight: .semibold))
                                Button {
                                    importManager.dismissTask(id: task.id)
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.caption.bold())
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }

                    if case .running = task.state {
                        ProgressView(value: task.progress)
                            .progressViewStyle(.linear)
                            .tint(SwissEditorialPalette.persimmon)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            }
        }
    }

    private var inlineSearchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("搜索正文、作者、#标签或笔记...", text: $searchQuery)
                .font(.system(size: 14))
                .submitLabel(.search)
            if !searchQuery.isEmpty {
                Button {
                    searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .glassEffect(.regular, in: Capsule())
    }

    private func clipboardBanner(rawText: String) -> some View {
        let extracted = LinkSanitizer.extractURL(from: rawText)
        let platform = extracted.map { LinkSanitizer.classify($0) } ?? .web

        return HStack(spacing: 10) {
            PlatformBadge(platform: platform)
            VStack(alignment: .leading, spacing: 2) {
                Text("检测到剪贴板链接")
                    .font(.system(size: 12.5, weight: .semibold))
                Text(extracted?.absoluteString ?? rawText)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Button("收藏") {
                detectedClipboardText = nil
                dismissedClipboardText = rawText
                importManager.startSilentImport(
                    rawText: rawText,
                    folderID: currentFolderIDForAdd,
                    modelContext: modelContext
                )
            }
            .font(.system(size: 12.5, weight: .semibold))
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .clipShape(Capsule())

            Button {
                withAnimation {
                    dismissedClipboardText = rawText
                    detectedClipboardText = nil
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var emptyStateView: some View {
        VStack(spacing: 14) {
            Image(systemName: "sparkles.rectangle.stack")
                .font(.system(size: 42))
                .foregroundStyle(.cyan)
            Text("还没有收藏内容")
                .font(.headline)
            Text("支持抖音、小红书、X、B站、GitHub、酷安、小黑盒及网页：复制链接后打开 recall 或点右下角「+」即可静默提取。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button {
                if let clip = UIPasteboard.general.string, LinkSanitizer.extractURL(from: clip) != nil {
                    importManager.startSilentImport(rawText: clip, folderID: currentFolderIDForAdd, modelContext: modelContext)
                } else {
                    openAddSheet()
                }
            } label: {
                Label("导入第一条收藏", systemImage: "plus.circle.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.borderedProminent)
            .clipShape(Capsule())
        }
        .padding(24)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private var validFolderIDs: Set<UUID> {
        Set(folders.map(\.id))
    }

    private var allFiledSummaryCard: some View {
        VStack(spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.title3)
                    .foregroundStyle(SwissEditorialPalette.persimmon)
                VStack(alignment: .leading, spacing: 2) {
                    Text("全部 \(allItems.count) 条收藏已归入文件夹")
                        .font(.system(size: 14, weight: .semibold))
                    Text("前往右下角「文件夹」按来源或自定义目录查看，或点击右上角搜索")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }

            Button {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                    selectedTab = .folders
                }
            } label: {
                Label("前往文件夹", systemImage: "folder.fill")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(SwissEditorialPalette.inkCapsuleText)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(SwissEditorialPalette.inkCapsule, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 16)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var filteredItems: [CollectedItem] {
        let hasSearch = !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let folderIDs = validFolderIDs
        let filtered = allItems.filter { item in
            let matchesFilter: Bool
            switch activeFilter {
            case .all:
                if hasSearch {
                    matchesFilter = true
                } else {
                    matchesFilter = item.folderID.map { !folderIDs.contains($0) } ?? true
                }
            case .favorites:
                matchesFilter = item.isPinned
            case .platform(let p):
                matchesFilter = item.platform == p
            case .folder(let fid):
                matchesFilter = item.folderID == fid
            case .tag(let tag):
                matchesFilter = item.hashtags.contains { $0.caseInsensitiveCompare(tag) == .orderedSame }
            }
            guard matchesFilter else { return false }
            return item.matchesSearch(searchQuery)
        }
        return filtered.sorted { lhs, rhs in
            if lhs.isPinned != rhs.isPinned { return lhs.isPinned && !rhs.isPinned }
            return lhs.createdAt > rhs.createdAt
        }
    }

    private var currentFolderIDForAdd: UUID? {
        if case .folder(let id) = activeFilter { return id }
        return nil
    }

    private func syncPendingAndClipboard() async {
        let queued = await importManager.processPendingShareQueue(modelContext: modelContext)
        if queued > 0 {
            showBanner("已加入 \(queued) 条系统分享到静默提取队列")
        }
        checkClipboard()
    }

    private func checkClipboard() {
        guard let clip = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
              !clip.isEmpty,
              clip != dismissedClipboardText,
              let url = LinkSanitizer.extractURL(from: clip) else {
            return
        }
        let alreadySaved = allItems.contains { $0.sourceURL == url.absoluteString || $0.canonicalURL == url.absoluteString }
        guard !alreadySaved else { return }
        withAnimation(.spring(response: 0.3)) {
            detectedClipboardText = clip
        }
    }

    private func showBanner(_ text: String) {
        withAnimation { bannerMessage = text }
        Task {
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            withAnimation {
                if bannerMessage == text { bannerMessage = nil }
            }
        }
    }
}
