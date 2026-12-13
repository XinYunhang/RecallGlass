import SwiftUI
import SwiftData
import Observation
import UIKit

// MARK: - Unified Smart + Source + Custom Folder Identity & Navigation Route

enum FolderRouteTarget: Hashable {
    case uncategorized
    case starred
    case source(SourcePlatform)
    case custom(UUID)
}

struct FolderDetailRoute: Hashable {
    let target: FolderRouteTarget
    let fallbackTitle: String
    let zoomSourceID: String
}

enum FolderDirectoryItem: Identifiable, Hashable {
    case uncategorized
    case starred
    case source(SourcePlatform)
    case custom(CollectionFolder)

    var id: String {
        switch self {
        case .uncategorized: return "smart:uncategorized"
        case .starred: return "smart:starred"
        case .source(let p): return "platform:\(p.rawValue)"
        case .custom(let f): return "custom:\(f.id.uuidString)"
        }
    }

    var routeTarget: FolderRouteTarget {
        switch self {
        case .uncategorized: return .uncategorized
        case .starred: return .starred
        case .source(let p): return .source(p)
        case .custom(let f): return .custom(f.id)
        }
    }

    var displayTitle: String {
        switch self {
        case .uncategorized: return "未分类"
        case .starred: return "星标"
        case .source(let p): return p.displayName
        case .custom(let f): return f.name
        }
    }

    var isSmart: Bool {
        switch self {
        case .uncategorized, .starred: return true
        default: return false
        }
    }

    var isCustom: Bool {
        if case .custom = self { return true }
        return false
    }

    var customFolder: CollectionFolder? {
        if case .custom(let f) = self { return f }
        return nil
    }

    var sourcePlatform: SourcePlatform? {
        if case .source(let p) = self { return p }
        return nil
    }

    func items(from allItems: [CollectedItem]) -> [CollectedItem] {
        switch self {
        case .uncategorized:
            return allItems.filter { $0.folderID == nil }
        case .starred:
            return allItems.filter { $0.isPinned }
        case .source(let p):
            return allItems.filter { $0.platform == p }
        case .custom(let f):
            return allItems.filter { $0.folderID == f.id }
        }
    }

    static func == (lhs: FolderDirectoryItem, rhs: FolderDirectoryItem) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

@MainActor
@Observable
final class FolderOrderStore {
    static let shared = FolderOrderStore()

    private let orderDefaultsKey = "recall.folders.pinnedOrder"
    private let sourceColorsKey = "recall.folders.sourceColors"

    var orderedKeys: [String]
    var sourceColorMap: [String: String]

    private init() {
        self.orderedKeys = UserDefaults.standard.stringArray(forKey: orderDefaultsKey) ?? []
        self.sourceColorMap = (UserDefaults.standard.dictionary(forKey: sourceColorsKey) as? [String: String]) ?? [:]
    }

    func resolvedEntries(customFolders: [CollectionFolder], allItems: [CollectedItem]) -> [FolderDirectoryItem] {
        var raw: [FolderDirectoryItem] = []

        let activePlatforms = Set(allItems.map(\.platform))
        for platform in SourcePlatform.allCases where activePlatforms.contains(platform) {
            raw.append(.source(platform))
        }
        for folder in customFolders {
            raw.append(.custom(folder))
        }

        let orderIndex = Dictionary(uniqueKeysWithValues: orderedKeys.enumerated().map { ($1, $0) })
        return raw.sorted { lhs, rhs in
            let li = orderIndex[lhs.id] ?? Int.max
            let ri = orderIndex[rhs.id] ?? Int.max
            if li != ri { return li < ri }
            if lhs.isCustom != rhs.isCustom { return !lhs.isCustom && rhs.isCustom }
            return false
        }
    }

    func move(draggedKey: String, targetKey: String, currentEntries: [FolderDirectoryItem]) {
        guard draggedKey != targetKey else { return }
        var keys = currentEntries.map(\.id)
        guard let fromIdx = keys.firstIndex(of: draggedKey),
              let toIdx = keys.firstIndex(of: targetKey) else { return }
        let moved = keys.remove(at: fromIdx)
        keys.insert(moved, at: toIdx)
        orderedKeys = keys
        UserDefaults.standard.set(keys, forKey: orderDefaultsKey)
    }

    func pinToTop(_ key: String, currentEntries: [FolderDirectoryItem]) {
        var keys = currentEntries.map(\.id)
        keys.removeAll { $0 == key }
        keys.insert(key, at: 0)
        orderedKeys = keys
        UserDefaults.standard.set(keys, forKey: orderDefaultsKey)
    }

    func resetOrder() {
        orderedKeys = []
        UserDefaults.standard.removeObject(forKey: orderDefaultsKey)
    }

    func theme(for entry: FolderDirectoryItem, fallbackIndex: Int) -> BauhausPocketTheme {
        switch entry {
        case .uncategorized:
            return .slate
        case .starred:
            return .ochre
        case .custom(let folder):
            return BauhausPocketTheme.resolve(colorHex: folder.colorHex, fallbackIndex: fallbackIndex)
        case .source(let platform):
            let saved = sourceColorMap[platform.rawValue] ?? ""
            return BauhausPocketTheme.resolve(colorHex: saved, fallbackIndex: fallbackIndex)
        }
    }
}

@MainActor
private func currentWindowWidth() -> CGFloat {
    UIApplication.shared.connectedScenes
        .compactMap { $0 as? UIWindowScene }
        .first?.screen.bounds.width ?? 393
}

// MARK: - Folders Tab (Native 2-Column Bento Grid + iOS 26 Zoom Navigation)

struct FoldersTabView: View {
    let folderZoomNamespace: Namespace.ID

    @Environment(\.modelContext) private var modelContext
    @Query(sort: \CollectionFolder.sortOrder) private var customFolders: [CollectionFolder]
    @Query(sort: \CollectedItem.createdAt, order: .reverse) private var allItems: [CollectedItem]

    @State private var orderStore = FolderOrderStore.shared
    @State private var dropTargetEntryID: String?
    @State private var isSearchVisible = false
    @State private var searchText = ""
    @State private var showNewFolderSheet = false
    @State private var editingFolder: CollectionFolder?
    @State private var addToFolderTarget: CollectionFolder?

    private let gridColumns = [
        GridItem(.flexible(), spacing: BentoGridMetrics.gridSpacing),
        GridItem(.flexible(), spacing: BentoGridMetrics.gridSpacing)
    ]

    private var entries: [FolderDirectoryItem] {
        let base = orderStore.resolvedEntries(customFolders: customFolders, allItems: allItems)
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return base }
        return base.filter { $0.displayTitle.lowercased().contains(q) }
    }

    private var uncategorizedCount: Int {
        allItems.filter { $0.folderID == nil }.count
    }

    private var starredCount: Int {
        allItems.filter { $0.isPinned }.count
    }

    var body: some View {
        let cardWidth = BentoGridMetrics.cardWidth(for: currentWindowWidth())

        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                // Row 1: Smart Pills (未分类 + 星标)
                HStack(spacing: BentoGridMetrics.gridSpacing) {
                    let uncatZoomID = "folder-source-\(FolderDirectoryItem.uncategorized.id)"
                    NavigationLink(
                        value: FolderDetailRoute(
                            target: .uncategorized,
                            fallbackTitle: "未分类",
                            zoomSourceID: uncatZoomID
                        )
                    ) {
                        BentoSmartPillView(
                            iconName: "tray",
                            title: "未分类",
                            count: uncategorizedCount,
                            isDropTargeted: dropTargetEntryID == FolderDirectoryItem.uncategorized.id
                        )
                    }
                    .buttonStyle(.plain)
                    .matchedTransitionSource(id: uncatZoomID, in: folderZoomNamespace) { source in
                        source.clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .dropDestination(for: String.self) { droppedIDs, _ in
                        handleDropToUncategorized(droppedIDs)
                    } isTargeted: { targeted in
                        updateDropTarget(FolderDirectoryItem.uncategorized.id, targeted: targeted)
                    }

                    let starZoomID = "folder-source-\(FolderDirectoryItem.starred.id)"
                    NavigationLink(
                        value: FolderDetailRoute(
                            target: .starred,
                            fallbackTitle: "星标",
                            zoomSourceID: starZoomID
                        )
                    ) {
                        BentoSmartPillView(
                            iconName: "star",
                            title: "星标",
                            count: starredCount,
                            isDropTargeted: dropTargetEntryID == FolderDirectoryItem.starred.id
                        )
                    }
                    .buttonStyle(.plain)
                    .matchedTransitionSource(id: starZoomID, in: folderZoomNamespace) { source in
                        source.clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .dropDestination(for: String.self) { droppedIDs, _ in
                        handleDropToStarred(droppedIDs)
                    } isTargeted: { targeted in
                        updateDropTarget(FolderDirectoryItem.starred.id, targeted: targeted)
                    }
                }

                // Section Header
                Text("文件夹")
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 2)
                    .padding(.top, 2)

                // 2-Column Adaptive Bento Collage Grid
                if entries.isEmpty && !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    emptyHintCard
                        .frame(maxWidth: .infinity)
                        .padding(.top, 16)
                } else {
                    LazyVGrid(columns: gridColumns, spacing: BentoGridMetrics.gridSpacing) {
                        ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                            let entryItems = entry.items(from: allItems)
                            let isDropHit = dropTargetEntryID == entry.id
                            let zoomID = "folder-source-\(entry.id)"

                            NavigationLink(
                                value: FolderDetailRoute(
                                    target: entry.routeTarget,
                                    fallbackTitle: entry.displayTitle,
                                    zoomSourceID: zoomID
                                )
                            ) {
                                BentoCollectionCardView(
                                    title: entry.displayTitle,
                                    items: entryItems,
                                    cardWidth: cardWidth,
                                    isDropTargeted: isDropHit
                                )
                                .scaleEffect(isDropHit ? 1.02 : 1.0)
                            }
                            .buttonStyle(.plain)
                            .matchedTransitionSource(id: zoomID, in: folderZoomNamespace) { source in
                                source.clipShape(
                                    RoundedRectangle(cornerRadius: BentoGridMetrics.cardCornerRadius, style: .continuous)
                                )
                            }
                            .draggable(entry.id)
                            .dropDestination(for: String.self) { droppedIDs, _ in
                                handleDrop(droppedIDs, onto: entry)
                            } isTargeted: { targeted in
                                updateDropTarget(entry.id, targeted: targeted)
                            }
                            .contextMenu {
                                folderContextMenu(for: entry, index: index)
                            }
                        }

                        Button {
                            showNewFolderSheet = true
                        } label: {
                            BentoNewFolderCardView(cardWidth: cardWidth)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, BentoGridMetrics.horizontalPadding)
            .padding(.top, isSearchVisible ? 112 : 62)
            .padding(.bottom, 110)
        }
        .scrollClipDisabled()
        .scrollDismissesKeyboard(.interactively)
        .overlay(alignment: .top) {
            ProgressiveBlurTopHeader {
                VStack(spacing: 8) {
                    foldersTopBar

                    if isSearchVisible {
                        HStack(spacing: 8) {
                            Image(systemName: "magnifyingglass")
                                .foregroundStyle(.secondary)
                            TextField("筛选来源或自定义文件夹...", text: $searchText)
                                .font(.system(size: 14))
                            if !searchText.isEmpty {
                                Button {
                                    searchText = ""
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .glassEffect(.regular, in: Capsule())
                        .transition(.move(edge: .top).combined(with: .opacity))
                    }
                }
            }
        }
        .sheet(isPresented: $showNewFolderSheet) {
            FolderEditorSheet(
                mode: .create(defaultIndex: entries.count),
                initialName: "",
                initialTheme: BauhausPocketTheme.allCases[entries.count % BauhausPocketTheme.allCases.count]
            ) { name, theme in
                let folder = CollectionFolder(
                    name: name,
                    iconName: "folder.fill",
                    colorHex: theme.storageHex,
                    sortOrder: customFolders.count
                )
                modelContext.insert(folder)
                try? modelContext.save()
            }
        }
        .sheet(item: $editingFolder) { folder in
            let idx = entries.firstIndex(where: { $0.id == "custom:\(folder.id.uuidString)" }) ?? 0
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
    }

    private func updateDropTarget(_ id: String, targeted: Bool) {
        withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
            if targeted {
                dropTargetEntryID = id
            } else if dropTargetEntryID == id {
                dropTargetEntryID = nil
            }
        }
    }

    private var foldersTopBar: some View {
        GlassEffectContainer(spacing: 12) {
            HStack(spacing: 10) {
                Text("文件夹")
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .tracking(-0.3)
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 18)
                    .frame(height: 40)
                    .glassEffect(.regular, in: Capsule())

                Spacer()

                Button {
                    withAnimation(.spring(response: 0.28)) {
                        isSearchVisible.toggle()
                        if !isSearchVisible { searchText = "" }
                    }
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(isSearchVisible ? SwissEditorialPalette.persimmon : Color.primary)
                        .frame(width: 40, height: 40)
                        .contentShape(Circle())
                        .glassEffect(.regular.interactive(), in: Circle())
                }
                .buttonStyle(.plain)

                Menu {
                    Button {
                        showNewFolderSheet = true
                    } label: {
                        Label("新建文件夹", systemImage: "folder.badge.plus")
                    }

                    if !orderStore.orderedKeys.isEmpty {
                        Button {
                            withAnimation(.spring(response: 0.32, dampingFraction: 0.84)) {
                                orderStore.resetOrder()
                            }
                        } label: {
                            Label("恢复默认排序", systemImage: "arrow.counterclockwise")
                        }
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

    private var emptyHintCard: some View {
        VStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 32))
                .foregroundStyle(.secondary)
            Text("没有匹配的文件夹")
                .font(.headline)
            Text("试试其他关键词，或点右上角「...」新建文件夹。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.vertical, 24)
        .padding(.horizontal, 16)
    }

    @ViewBuilder
    private func folderContextMenu(for entry: FolderDirectoryItem, index: Int) -> some View {
        if let folder = entry.customFolder {
            Button {
                addToFolderTarget = folder
            } label: {
                Label("添加链接到此文件夹", systemImage: "plus.circle")
            }

            Button {
                editingFolder = folder
            } label: {
                Label("重命名", systemImage: "pencil")
            }
        }

        Button {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
                orderStore.pinToTop(entry.id, currentEntries: entries)
            }
        } label: {
            Label("置顶此文件夹", systemImage: "arrow.up.to.line")
        }

        if let folder = entry.customFolder {
            Divider()
            Button(role: .destructive) {
                deleteFolder(folder)
            } label: {
                Label("删除自定义文件夹", systemImage: "trash")
            }
        }
    }

    private func handleDrop(_ droppedIDs: [String], onto target: FolderDirectoryItem) -> Bool {
        var handled = false
        for raw in droppedIDs {
            if raw.hasPrefix("platform:") || raw.hasPrefix("custom:") {
                withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
                    orderStore.move(draggedKey: raw, targetKey: target.id, currentEntries: entries)
                }
                handled = true
            } else if let targetFolder = target.customFolder,
                      let itemUUID = UUID(uuidString: raw),
                      let item = allItems.first(where: { $0.id == itemUUID }) {
                item.folderID = targetFolder.id
                try? modelContext.save()
                handled = true
            }
        }
        if handled {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        }
        return handled
    }

    private func handleDropToUncategorized(_ droppedIDs: [String]) -> Bool {
        var handled = false
        for raw in droppedIDs {
            if let itemUUID = UUID(uuidString: raw),
               let item = allItems.first(where: { $0.id == itemUUID }) {
                item.folderID = nil
                try? modelContext.save()
                handled = true
            }
        }
        if handled { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
        return handled
    }

    private func handleDropToStarred(_ droppedIDs: [String]) -> Bool {
        var handled = false
        for raw in droppedIDs {
            if let itemUUID = UUID(uuidString: raw),
               let item = allItems.first(where: { $0.id == itemUUID }) {
                item.isPinned = true
                try? modelContext.save()
                handled = true
            }
        }
        if handled { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
        return handled
    }

    private func deleteFolder(_ folder: CollectionFolder) {
        for item in allItems where item.folderID == folder.id {
            item.folderID = nil
        }
        modelContext.delete(folder)
        try? modelContext.save()
    }
}

// MARK: - Native NavigationStack Folder Detail View

struct FolderDetailView: View {
    let route: FolderDetailRoute
    let cardZoomNamespace: Namespace.ID

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \CollectionFolder.sortOrder) private var customFolders: [CollectionFolder]
    @Query(sort: \CollectedItem.createdAt, order: .reverse) private var allItems: [CollectedItem]

    @State private var searchQuery = ""
    @State private var isSearchVisible = false
    @State private var showAddSheet = false
    @State private var showEditSheet = false
    @State private var showDeleteConfirm = false

    private var currentCustomFolder: CollectionFolder? {
        guard case .custom(let folderID) = route.target else { return nil }
        return customFolders.first(where: { $0.id == folderID })
    }

    private var folderTitle: String {
        switch route.target {
        case .uncategorized:
            return "未分类"
        case .starred:
            return "星标"
        case .source(let platform):
            return platform.displayName
        case .custom:
            return currentCustomFolder?.name ?? route.fallbackTitle
        }
    }

    private var folderItems: [CollectedItem] {
        let base: [CollectedItem]
        switch route.target {
        case .uncategorized:
            base = allItems.filter { $0.folderID == nil }
        case .starred:
            base = allItems.filter { $0.isPinned }
        case .source(let platform):
            base = allItems.filter { $0.platform == platform }
        case .custom(let folderID):
            base = allItems.filter { $0.folderID == folderID }
        }
        return base
            .filter { $0.matchesSearch(searchQuery) }
            .sorted { lhs, rhs in
                if lhs.isPinned != rhs.isPinned { return lhs.isPinned && !rhs.isPinned }
                return lhs.createdAt > rhs.createdAt
            }
    }

    var body: some View {
        let colWidth = SlantedCabinetMetrics.masonryCardWidth(for: currentWindowWidth())
        let gridTopPad: CGFloat = isSearchVisible ? 112 : 62

        ZStack(alignment: .top) {
            LiquidHeaderBackdrop()

            ScrollView {
                if folderItems.isEmpty {
                    emptyFolderState
                        .padding(.top, gridTopPad + 48)
                        .padding(.horizontal, 24)
                } else {
                    MasonryGrid(
                        items: folderItems,
                        spacing: SlantedCabinetMetrics.cardSpacing,
                        heightEstimate: { SlantedCabinetMetrics.estimatedCardHeight(for: $0, colWidth: colWidth) }
                    ) { item in
                        let zoomKey = "folder-\(item.id.uuidString)"
                        NavigationLink(value: ItemDetailRoute(itemID: item.id, zoomSourceID: zoomKey)) {
                            CollectionCardView(item: item, fixedWidth: colWidth)
                        }
                        .buttonStyle(.plain)
                        .matchedTransitionSource(id: zoomKey, in: cardZoomNamespace) { source in
                            source.clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .contextMenu { cardContextMenu(for: item) }
                    }
                    .padding(.horizontal, SlantedCabinetMetrics.horizontalPadding)
                    .padding(.top, gridTopPad)
                    .padding(.bottom, 92)
                }
            }
            .scrollClipDisabled()
            .scrollDismissesKeyboard(.interactively)
            .overlay(alignment: .top) {
                ProgressiveBlurTopHeader {
                    VStack(spacing: 8) {
                        alignedTopBar

                        if isSearchVisible {
                            HStack(spacing: 8) {
                                Image(systemName: "magnifyingglass")
                                    .foregroundStyle(.secondary)
                                TextField("在此文件夹内搜索...", text: $searchQuery)
                                    .font(.system(size: 14))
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
                            .transition(.move(edge: .top).combined(with: .opacity))
                        }
                    }
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .overlay(alignment: .bottomTrailing) {
            if currentCustomFolder != nil {
                Button {
                    showAddSheet = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 23, weight: .medium))
                        .foregroundStyle(.primary)
                        .frame(width: 56, height: 56)
                        .contentShape(Circle())
                        .glassEffect(.regular.interactive(), in: Circle())
                }
                .buttonStyle(.plain)
                .padding(.trailing, 18)
                .padding(.bottom, 16)
            }
        }
        .sheet(isPresented: $showAddSheet) {
            if let folder = currentCustomFolder {
                AddLinkSheet(inputText: "", selectedFolderID: folder.id)
            }
        }
        .sheet(isPresented: $showEditSheet) {
            if let folder = currentCustomFolder {
                FolderEditorSheet(
                    mode: .edit,
                    initialName: folder.name,
                    initialTheme: BauhausPocketTheme.resolve(colorHex: folder.colorHex, fallbackIndex: 0)
                ) { newName, newTheme in
                    folder.name = newName
                    folder.colorHex = newTheme.storageHex
                    try? modelContext.save()
                }
            }
        }
        .alert("确认删除「\(folderTitle)」？", isPresented: $showDeleteConfirm) {
            Button("取消", role: .cancel) {}
            Button("仅删文件夹（保留收藏内容）", role: .destructive) {
                if let folder = currentCustomFolder {
                    for item in allItems where item.folderID == folder.id {
                        item.folderID = nil
                    }
                    modelContext.delete(folder)
                    try? modelContext.save()
                    dismiss()
                }
            }
        } message: {
            Text("删除文件夹不会删除里面的收藏条目，它们会回到「未分类」与主页列表。")
        }
    }

    private var alignedTopBar: some View {
        GlassEffectContainer(spacing: 12) {
            HStack(spacing: 10) {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 40, height: 40)
                        .contentShape(Circle())
                        .glassEffect(.regular.interactive(), in: Circle())
                }
                .buttonStyle(.plain)

                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(folderTitle)
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text("\(folderItems.count)")
                        .font(.system(size: 12.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 15)
                .frame(height: 38)
                .glassEffect(.regular, in: Capsule())

                Spacer(minLength: 4)

                Button {
                    withAnimation(.spring(response: 0.28)) {
                        isSearchVisible.toggle()
                        if !isSearchVisible { searchQuery = "" }
                    }
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(isSearchVisible ? SwissEditorialPalette.persimmon : Color.primary)
                        .frame(width: 40, height: 40)
                        .contentShape(Circle())
                        .glassEffect(.regular.interactive(), in: Circle())
                }
                .buttonStyle(.plain)

                if currentCustomFolder != nil {
                    Menu {
                        Button {
                            showEditSheet = true
                        } label: {
                            Label("重命名", systemImage: "pencil")
                        }

                        Divider()
                        Button(role: .destructive) {
                            showDeleteConfirm = true
                        } label: {
                            Label("删除文件夹", systemImage: "trash")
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
    }

    private var emptyFolderState: some View {
        VStack(spacing: 14) {
            Image(systemName: route.target == .starred ? "star" : "photo.on.rectangle.angled")
                .font(.system(size: 38, weight: .light))
                .foregroundStyle(.secondary)
            Text("「\(folderTitle)」还是空的")
                .font(.headline)
            Text(emptyHintCopy)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if currentCustomFolder != nil {
                Button {
                    showAddSheet = true
                } label: {
                    Label("收藏到当前文件夹", systemImage: "plus.circle.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.borderedProminent)
                .clipShape(Capsule())
            }
        }
        .padding(24)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private var emptyHintCopy: String {
        switch route.target {
        case .starred:
            return "长按任意卡片选择「星标置顶」后会自动汇总到这里。"
        case .uncategorized:
            return "所有内容都已经井井有条地归入文件夹啦。"
        case .custom:
            return "点右下角「+」直接采集进此文件夹，或从主页长按卡片移入。"
        case .source:
            return "采集该来源的链接后会自动出现在这里。"
        }
    }

    @ViewBuilder
    private func cardContextMenu(for item: CollectedItem) -> some View {
        Button {
            item.isPinned.toggle()
            try? modelContext.save()
        } label: {
            Label(item.isPinned ? "取消星标置顶" : "星标置顶", systemImage: item.isPinned ? "star.slash" : "star")
        }

        if let folder = currentCustomFolder, item.folderID == folder.id {
            Button {
                item.folderID = nil
                try? modelContext.save()
            } label: {
                Label("移出此文件夹（回到未分类）", systemImage: "folder.badge.minus")
            }
        }

        let otherFolders = customFolders.filter { $0.id != currentCustomFolder?.id }
        if !otherFolders.isEmpty {
            Menu("移动到自定义文件夹") {
                ForEach(otherFolders) { target in
                    Button(target.name) {
                        item.folderID = target.id
                        try? modelContext.save()
                    }
                }
            }
        }

        Button {
            UIPasteboard.general.string = item.sourceURL
        } label: {
            Label("复制原链接", systemImage: "link")
        }

        Divider()

        Button(role: .destructive) {
            MediaStorageManager.shared.deleteMedia(for: item.id)
            modelContext.delete(item)
            try? modelContext.save()
        } label: {
            Label("删除", systemImage: "trash")
        }
    }
}

// MARK: - Folder Create / Edit Sheet (Clean Bento Card Preview)

struct FolderEditorSheet: View {
    enum Mode {
        case create(defaultIndex: Int)
        case edit

        var title: String {
            switch self {
            case .create: return "新建文件夹"
            case .edit: return "编辑文件夹"
            }
        }

        var confirmTitle: String {
            switch self {
            case .create: return "创建"
            case .edit: return "保存"
            }
        }
    }

    let mode: Mode
    let initialName: String
    let initialTheme: BauhausPocketTheme
    let onConfirm: (String, BauhausPocketTheme) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var selectedTheme: BauhausPocketTheme = .persimmon

    var body: some View {
        NavigationStack {
            Form {
                Section("实时预览") {
                    HStack {
                        Spacer()
                        BentoCollectionCardView(
                            title: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "未命名文件夹" : name,
                            items: [],
                            cardWidth: 174
                        )
                        Spacer()
                    }
                    .padding(.vertical, 8)
                    .listRowBackground(Color.clear)
                }

                Section("名称") {
                    TextField("如：X 精选 / 灵感切片 / 电影截图", text: $name)
                }
            }
            .navigationTitle(mode.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(mode.confirmTitle) {
                        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty else { return }
                        onConfirm(trimmed, selectedTheme)
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear {
                name = initialName
                selectedTheme = initialTheme
            }
        }
        .presentationDetents([.medium])
    }
}
