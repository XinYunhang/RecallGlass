import SwiftUI
import SwiftData

struct HomeFeedView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Query(sort: \CollectedItem.createdAt, order: .reverse) private var allItems: [CollectedItem]
    @Query(sort: \CollectionFolder.sortOrder) private var folders: [CollectionFolder]

    @State private var activeFilter: FeedFilter = .all
    @State private var isSearchExpanded = false
    @State private var searchQuery = ""

    @State private var showDrawer = false
    @State private var showAddSheet = false
    @State private var addSheetPrefill = ""
    @State private var showDouyinSession = false
    @State private var showSettings = false
    @State private var showLANTransfer = false

    @State private var detectedClipboardText: String?
    @State private var dismissedClipboardText: String?
    @State private var navigationPath = NavigationPath()
    @State private var bannerMessage: String?

    @AppStorage("recall.home.foldersCollapsed") private var isFoldersCollapsed = false
    @State private var folderFrames: [UUID: CGRect] = [:]
    @State private var openedFolder: OpenedFolderSession?
    @State private var pressedFolderID: UUID?
    @State private var dropTargetFolderID: UUID?
    @State private var showNewFolderSheet = false
    @State private var pendingMoveItemForNewFolder: CollectedItem?
    @State private var editingFolder: CollectionFolder?
    @State private var addToFolderTarget: CollectionFolder?

    private var importManager: ContentImportManager { ContentImportManager.shared }

    var body: some View {
        NavigationStack(path: $navigationPath) {
            ZStack {
                LiquidHeaderBackdrop()

                VStack(spacing: 0) {
                    topLiquidBar
                        .padding(.horizontal, 16)
                        .padding(.top, 6)

                    filterCapsuleBar
                        .padding(.top, 10)
                        .padding(.bottom, 8)

                    if isSearchExpanded {
                        inlineSearchBar
                            .padding(.horizontal, 16)
                            .padding(.bottom, 8)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }

                    if !importManager.activeTasks.isEmpty {
                        silentImportProgressStack
                            .padding(.horizontal, 16)
                            .padding(.bottom, 8)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }

                    if let clip = detectedClipboardText {
                        clipboardBanner(rawText: clip)
                            .padding(.horizontal, 16)
                            .padding(.bottom, 8)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }

                    if let bannerMessage {
                        Text(bannerMessage)
                            .font(.system(size: 12.5, weight: .medium))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .glassEffect(.regular, in: Capsule())
                            .padding(.bottom, 6)
                    }

                    ScrollView {
                        if activeFilter == .all && !isSearchExpanded {
                            homeFoldersShelfSection
                                .padding(.bottom, 6)
                        }

                        if filteredItems.isEmpty {
                            if !allItems.isEmpty && activeFilter == .all && searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                allFiledSummaryCard
                                    .padding(.top, 18)
                                    .padding(.horizontal, 20)
                                    .padding(.bottom, 116)
                            } else {
                                emptyStateView
                                    .padding(.top, activeFilter == .all && !isSearchExpanded ? 24 : 70)
                                    .padding(.horizontal, 28)
                            }
                        } else {
                            if activeFilter == .all && !isSearchExpanded {
                                HStack {
                                    Text("未归类收藏")
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Text("\(filteredItems.count)")
                                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.horizontal, 16)
                                .padding(.top, 2)
                                .padding(.bottom, 6)
                            }

                            MasonryGrid(items: filteredItems, spacing: 10, heightEstimate: { item in
                                let cardWidth: CGFloat = 175
                                let imageH = cardWidth / item.coverAspectRatio
                                return imageH + 78
                            }) { item in
                                NavigationLink(value: item.id) {
                                    CollectionCardView(item: item)
                                }
                                .buttonStyle(.plain)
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
                            .padding(.top, 4)
                            .padding(.bottom, 124)
                        }
                    }
                    .scrollDismissesKeyboard(.interactively)
                }

                if let session = openedFolder {
                    FolderSpillOverlayView(
                        folderID: session.folderID,
                        originRect: session.originRect,
                        onClose: { openedFolder = nil },
                        onSelectTag: { selectedTag in
                            openedFolder = nil
                            withAnimation(.spring(response: 0.3)) {
                                activeFilter = .tag(selectedTag)
                            }
                        }
                    )
                    .zIndex(200)
                }
            }
            .overlay(alignment: .bottom) {
                if openedFolder == nil {
                    floatingBottomDock
                        .padding(.horizontal, 16)
                        .padding(.bottom, 12)
                        .zIndex(100)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: UUID.self) { itemID in
                if let item = allItems.first(where: { $0.id == itemID }) {
                    ItemDetailView(item: item) { selectedTag in
                        withAnimation(.spring(response: 0.3)) {
                            activeFilter = .tag(selectedTag)
                        }
                    }
                }
            }
            .navigationDestination(for: HomeRoute.self) { route in
                switch route {
                case .folderGallery:
                    FolderGalleryView { selectedTag in
                        navigationPath = NavigationPath()
                        withAnimation(.spring(response: 0.3)) {
                            activeFilter = .tag(selectedTag)
                        }
                    }
                }
            }
            .sheet(isPresented: $showDrawer) {
                CollectionsDrawerView(activeFilter: $activeFilter, allItems: allItems) { folderID in
                    let rect = folderFrames[folderID] ?? CGRect(x: 24, y: 180, width: 244, height: 168)
                    openedFolder = OpenedFolderSession(folderID: folderID, originRect: rect)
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
                        showBanner("已新建包豪斯收藏夹「\(name)」")
                    }
                    try? modelContext.save()
                }
            }
            .sheet(item: $editingFolder) { folder in
                let idx = folders.firstIndex(where: { $0.id == folder.id }) ?? 0
                FolderEditorSheet(
                    mode: .edit,
                    initialName: folder.name,
                    initialTheme: BauhausPocketTheme.resolve(colorHex: folder.colorHex, fallbackIndex: idx)
                ) { name, theme in
                    folder.name = name
                    folder.colorHex = theme.storageHex
                    try? modelContext.save()
                }
            }
            .sheet(item: $addToFolderTarget) { folder in
                AddLinkSheet(inputText: "", selectedFolderID: folder.id)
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
            .sheet(isPresented: $showLANTransfer) {
                LANTransferView()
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

    private func openAddSheet() {
        addSheetPrefill = ""
        showAddSheet = true
    }

    private var topLiquidBar: some View {
        GlassEffectContainer(spacing: 12) {
            HStack(spacing: 10) {
                // Concept A Dual-Island Pill: Editorial wordmark + quick search trigger
                Button {
                    withAnimation(.spring(response: 0.28)) {
                        isSearchExpanded.toggle()
                        if !isSearchExpanded { searchQuery = "" }
                    }
                } label: {
                    HStack(spacing: 8) {
                        Text("recall")
                            .font(.system(size: 19, weight: .bold, design: .rounded))
                            .tracking(-0.3)
                            .foregroundStyle(.primary)

                        Spacer(minLength: 4)

                        Text(isSearchExpanded ? "收起搜索" : "搜索收藏")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 16)
                    .frame(height: 44)
                    .frame(maxWidth: .infinity)
                    .contentShape(Capsule())
                    .glassEffect(.regular.interactive(), in: Capsule())
                }
                .buttonStyle(.plain)

                Button {
                    withAnimation(.spring(response: 0.28)) {
                        isSearchExpanded.toggle()
                        if !isSearchExpanded { searchQuery = "" }
                    }
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(isSearchExpanded ? SwissEditorialPalette.persimmon : .primary)
                        .frame(width: 44, height: 44)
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
                        showDouyinSession = true
                    } label: {
                        Label("平台网页会话（登录/过验证）", systemImage: "person.badge.key")
                    }

                    Button {
                        showLANTransfer = true
                    } label: {
                        Label("有线与局域网互传", systemImage: "cable.connector")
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
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                        .glassEffect(.regular.interactive(), in: Circle())
                }
            }
        }
    }

    private var floatingBottomDock: some View {
        GlassEffectContainer(spacing: 14) {
            HStack(spacing: 12) {
                HStack(spacing: 6) {
                    dockIconButton(
                        icon: "square.grid.2x2",
                        isActive: activeFilter == .all && !isSearchExpanded
                    ) {
                        withAnimation(.spring(response: 0.28)) {
                            activeFilter = .all
                            isSearchExpanded = false
                            searchQuery = ""
                        }
                    }

                    NavigationLink(value: HomeRoute.folderGallery) {
                        Image(systemName: "folder")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(.primary)
                            .frame(width: 44, height: 38)
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)

                    dockIconButton(icon: "sidebar.left", isActive: showDrawer) {
                        showDrawer = true
                    }

                    dockIconButton(icon: "arrow.left.arrow.right", isActive: showLANTransfer) {
                        showLANTransfer = true
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .glassEffect(.regular, in: Capsule())

                Spacer(minLength: 4)

                // Dedicated non-passthrough touch shield so tapping '+' never hits cards underneath
                ZStack {
                    Color.black.opacity(0.001)
                        .frame(width: 72, height: 72)
                        .contentShape(Circle())
                        .onTapGesture {
                            openAddSheet()
                        }

                    Button {
                        openAddSheet()
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(.primary)
                            .frame(width: 54, height: 54)
                            .contentShape(Circle())
                            .glassEffect(.regular.interactive(), in: Circle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func dockIconButton(icon: String, isActive: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: isActive ? .semibold : .medium))
                .foregroundStyle(isActive ? SwissEditorialPalette.inkCapsuleText : .primary)
                .frame(width: 44, height: 38)
                .background {
                    if isActive {
                        Capsule().fill(SwissEditorialPalette.inkCapsule)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var filterCapsuleBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 8) {
                    filterCapsule(title: "全部", isActive: activeFilter == .all) {
                        activeFilter = .all
                    }

                    NavigationLink(value: HomeRoute.folderGallery) {
                        HStack(spacing: 4) {
                            Image(systemName: "folder.fill")
                                .font(.system(size: 11, weight: .medium))
                            Text(folders.isEmpty ? "文件夹" : "文件夹 \(folders.count)")
                                .font(.system(size: 13, weight: .medium))
                        }
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 7)
                        .glassEffect(.regular.interactive(), in: Capsule())
                    }
                    .buttonStyle(.plain)

                    if uniqueTagCount > 0 {
                        filterCapsule(
                            title: "标签 \(uniqueTagCount)",
                            icon: "tag",
                            isActive: {
                                if case .tag = activeFilter { return true }
                                return false
                            }()
                        ) {
                            showDrawer = true
                        }
                    }

                    ForEach(SourcePlatform.allCases, id: \.self) { p in
                        filterCapsule(
                            title: p.displayName,
                            isActive: activeFilter == .platform(p)
                        ) {
                            activeFilter = (activeFilter == .platform(p)) ? .all : .platform(p)
                        }
                    }

                    if case .folder(let fid) = activeFilter,
                       let folder = folders.first(where: { $0.id == fid }) {
                        filterCapsule(title: folder.name, icon: folder.iconName, isActive: true) {
                            activeFilter = .all
                        }
                    }

                    if case .tag(let tagName) = activeFilter {
                        filterCapsule(title: "#\(tagName)", isActive: true) {
                            activeFilter = .all
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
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

    @ViewBuilder
    private func filterCapsule(
        title: String,
        icon: String? = nil,
        isActive: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            withAnimation(.spring(response: 0.25)) {
                action()
            }
        } label: {
            HStack(spacing: 5) {
                if isActive {
                    Circle()
                        .fill(SwissEditorialPalette.persimmon)
                        .frame(width: 5, height: 5)
                } else if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 11, weight: .medium))
                }
                Text(title)
                    .font(.system(size: 13, weight: isActive ? .semibold : .medium))
            }
            .foregroundStyle(isActive ? SwissEditorialPalette.inkCapsuleText : .primary)
            .padding(.horizontal, 13)
            .padding(.vertical, 7)
            .background {
                if isActive {
                    Capsule().fill(SwissEditorialPalette.inkCapsule)
                } else {
                    Capsule()
                        .fill(.clear)
                        .glassEffect(.regular.interactive(), in: Capsule())
                }
            }
        }
        .buttonStyle(.plain)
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
        HStack(spacing: 12) {
            Image(systemName: "checkmark.seal.fill")
                .font(.title3)
                .foregroundStyle(.cyan)
            VStack(alignment: .leading, spacing: 2) {
                Text("全部 \(allItems.count) 条收藏已归入上方文件夹")
                    .font(.system(size: 14, weight: .semibold))
                Text("点击任意包豪斯档案袋即可展开查看，或搜索定位全部内容")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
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

    private var uniqueTagCount: Int {
        Set(allItems.flatMap { $0.hashtags.map { $0.lowercased() } }).count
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

    // MARK: - Home Bauhaus Folder Shelf

    private var homeFoldersShelfSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Button {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
                        isFoldersCollapsed.toggle()
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: isFoldersCollapsed ? "chevron.right" : "chevron.down")
                            .font(.system(size: 11, weight: .bold))
                        Text("收藏夹")
                            .font(.system(size: 14, weight: .semibold))
                        if !folders.isEmpty {
                            Text("\(folders.count)")
                                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .foregroundStyle(.primary)
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    pendingMoveItemForNewFolder = nil
                    showNewFolderSheet = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 26, height: 26)
                        .glassEffect(.regular.interactive(), in: Circle())
                }
                .buttonStyle(.plain)

                if !folders.isEmpty {
                    NavigationLink(value: HomeRoute.folderGallery) {
                        HStack(spacing: 3) {
                            Text("全部")
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .semibold))
                        }
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .glassEffect(.regular.interactive(), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 2)

            if !isFoldersCollapsed {
                if folders.isEmpty {
                    Button {
                        pendingMoveItemForNewFolder = nil
                        showNewFolderSheet = true
                    } label: {
                        BauhausNewFolderCard(compact: false)
                            .frame(maxWidth: 340)
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 6)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .bottom, spacing: 14) {
                            ForEach(Array(folders.enumerated()), id: \.element.id) { index, folder in
                                let folderItems = allItems.filter { $0.folderID == folder.id }

                                Button {
                                    let rect = folderFrames[folder.id] ?? CGRect(x: 24, y: 180, width: 244, height: 168)
                                    openedFolder = OpenedFolderSession(folderID: folder.id, originRect: rect)
                                } label: {
                                    BauhausFolderCard(
                                        index: index,
                                        folder: folder,
                                        items: folderItems,
                                        style: .shelf,
                                        isDropTargeted: dropTargetFolderID == folder.id,
                                        isPressed: pressedFolderID == folder.id
                                    )
                                }
                                .frame(width: 244)
                                .buttonStyle(BauhausPocketButtonStyle { pressed in
                                    withAnimation(.spring(response: 0.28, dampingFraction: 0.72)) {
                                        pressedFolderID = pressed ? folder.id : (pressedFolderID == folder.id ? nil : pressedFolderID)
                                    }
                                })
                                .onGeometryChange(for: CGRect.self) { proxy in
                                    proxy.frame(in: .global)
                                } action: { newFrame in
                                    folderFrames[folder.id] = newFrame
                                }
                                .dropDestination(for: String.self) { droppedIDs, _ in
                                    moveDroppedItems(droppedIDs, into: folder)
                                } isTargeted: { targeted in
                                    withAnimation(.spring(response: 0.30, dampingFraction: 0.72)) {
                                        if targeted {
                                            dropTargetFolderID = folder.id
                                        } else if dropTargetFolderID == folder.id {
                                            dropTargetFolderID = nil
                                        }
                                    }
                                }
                                .contextMenu {
                                    shelfFolderContextMenu(for: folder, index: index)
                                }
                            }

                            Button {
                                pendingMoveItemForNewFolder = nil
                                showNewFolderSheet = true
                            } label: {
                                BauhausNewFolderCard(compact: true)
                                    .frame(width: 176)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 10)
                    }
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
        }
    }

    @ViewBuilder
    private func shelfFolderContextMenu(for folder: CollectionFolder, index: Int) -> some View {
        let currentTheme = BauhausPocketTheme.resolve(colorHex: folder.colorHex, fallbackIndex: index)
        Button {
            addToFolderTarget = folder
        } label: {
            Label("添加链接到此文件夹", systemImage: "plus.circle")
        }

        Button {
            editingFolder = folder
        } label: {
            Label("重命名与配色", systemImage: "pencil")
        }

        Menu("切换包豪斯配色") {
            ForEach(BauhausPocketTheme.allCases) { theme in
                Button {
                    folder.colorHex = theme.storageHex
                    try? modelContext.save()
                } label: {
                    if theme == currentTheme {
                        Label(theme.displayName, systemImage: "checkmark")
                    } else {
                        Text(theme.displayName)
                    }
                }
            }
        }

        Divider()

        Button(role: .destructive) {
            for item in allItems where item.folderID == folder.id {
                item.folderID = nil
            }
            modelContext.delete(folder)
            try? modelContext.save()
        } label: {
            Label("删除文件夹", systemImage: "trash")
        }
    }

    private func moveDroppedItems(_ droppedIDs: [String], into folder: CollectionFolder) -> Bool {
        var moved = false
        for raw in droppedIDs {
            guard let uuid = UUID(uuidString: raw),
                  let item = allItems.first(where: { $0.id == uuid }) else { continue }
            item.folderID = folder.id
            moved = true
        }
        if moved {
            try? modelContext.save()
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            showBanner("已归档到「\(folder.name)」")
        }
        return moved
    }
}
