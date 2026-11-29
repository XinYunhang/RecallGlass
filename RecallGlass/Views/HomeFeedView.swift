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
                        if filteredItems.isEmpty {
                            emptyStateView
                                .padding(.top, 70)
                                .padding(.horizontal, 28)
                        } else {
                            MasonryGrid(items: filteredItems, spacing: 10, heightEstimate: { item in
                                let cardWidth: CGFloat = 175
                                let imageH = cardWidth / item.coverAspectRatio
                                return imageH + 78
                            }) { item in
                                NavigationLink(value: item.id) {
                                    CollectionCardView(item: item)
                                }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    Button {
                                        item.isPinned.toggle()
                                        try? modelContext.save()
                                    } label: {
                                        Label(item.isPinned ? "取消置顶" : "置顶卡片", systemImage: item.isPinned ? "pin.slash" : "pin")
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
                            .padding(.bottom, 116)
                        }
                    }
                    .scrollDismissesKeyboard(.interactively)
                }
            }
            .overlay(alignment: .bottomTrailing) {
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
                            .font(.system(size: 23, weight: .medium))
                            .foregroundStyle(.primary)
                            .frame(width: 56, height: 56)
                            .contentShape(Circle())
                            .glassEffect(.regular.interactive(), in: Circle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.trailing, 14)
                .padding(.bottom, 14)
                .zIndex(100)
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
            .sheet(isPresented: $showDrawer) {
                CollectionsDrawerView(activeFilter: $activeFilter, allItems: allItems)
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
        GlassEffectContainer(spacing: 24) {
            HStack {
                Button {
                    showDrawer = true
                } label: {
                    Image(systemName: "sidebar.left")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(.primary)
                        .frame(width: 40, height: 40)
                        .contentShape(Circle())
                        .glassEffect(.regular.interactive(), in: Circle())
                }
                .buttonStyle(.plain)

                Spacer()

                Text("recall")
                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                    .foregroundStyle(.primary)
                    .tracking(0.4)

                Spacer()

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
                        Label("局域网资源互传", systemImage: "wifi.circle")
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

    private var filterCapsuleBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            GlassEffectContainer(spacing: 12) {
                HStack(spacing: 8) {
                    Button {
                        withAnimation(.spring(response: 0.28)) {
                            isSearchExpanded.toggle()
                            if !isSearchExpanded { searchQuery = "" }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 12, weight: .medium))
                            Text("搜索")
                                .font(.system(size: 13, weight: .medium))
                        }
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .glassEffect(
                            isSearchExpanded ? .regular.tint(.cyan.opacity(0.35)).interactive() : .regular.interactive(),
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.plain)

                    filterCapsule(title: "全部", isActive: activeFilter == .all) {
                        activeFilter = .all
                    }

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

                    ForEach(folders) { folder in
                        filterCapsule(
                            title: folder.name,
                            icon: folder.iconName,
                            isActive: activeFilter == .folder(folder.id)
                        ) {
                            activeFilter = (activeFilter == .folder(folder.id)) ? .all : .folder(folder.id)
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
                            .tint(.cyan)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            }
        }
    }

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
            HStack(spacing: 4) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 11, weight: .medium))
                }
                Text(title)
                    .font(.system(size: 13, weight: isActive ? .semibold : .medium))
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 13)
            .padding(.vertical, 7)
            .glassEffect(
                isActive ? .regular.tint(.cyan.opacity(0.32)).interactive() : .regular.interactive(),
                in: Capsule()
            )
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

    private var filteredItems: [CollectedItem] {
        let filtered = allItems.filter { item in
            let matchesFilter: Bool
            switch activeFilter {
            case .all:
                matchesFilter = true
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
}
