import SwiftUI
import SwiftData
import Observation
import UIKit

// MARK: - Unified Source + Custom Folder Identity & Pinned Order Store

enum FolderDirectoryItem: Identifiable, Hashable {
    case source(SourcePlatform)
    case custom(CollectionFolder)

    var id: String {
        switch self {
        case .source(let p): return "platform:\(p.rawValue)"
        case .custom(let f): return "custom:\(f.id.uuidString)"
        }
    }

    var displayTitle: String {
        switch self {
        case .source(let p): return p.displayName
        case .custom(let f): return f.name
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

        // Default source folders for every platform that has collected content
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

    func theme(for entry: FolderDirectoryItem, fallbackIndex: Int) -> BauhausPocketTheme {
        switch entry {
        case .custom(let folder):
            return BauhausPocketTheme.resolve(colorHex: folder.colorHex, fallbackIndex: fallbackIndex)
        case .source(let platform):
            let saved = sourceColorMap[platform.rawValue] ?? ""
            return BauhausPocketTheme.resolve(colorHex: saved, fallbackIndex: fallbackIndex)
        }
    }

    func setTheme(_ theme: BauhausPocketTheme, for entry: FolderDirectoryItem, modelContext: ModelContext) {
        switch entry {
        case .custom(let folder):
            folder.colorHex = theme.storageHex
            try? modelContext.save()
        case .source(let platform):
            sourceColorMap[platform.rawValue] = theme.storageHex
            UserDefaults.standard.set(sourceColorMap, forKey: sourceColorsKey)
        }
    }
}

struct OpenedFolderSession: Identifiable, Equatable {
    let id = UUID()
    let entry: FolderDirectoryItem
    let themeIndex: Int
    let originRect: CGRect
}

// MARK: - Image 2 Tab 2: Source + Custom Bauhaus Side-Pull Folders View

struct FoldersTabView: View {
    var onOpenFolder: (FolderDirectoryItem, Int, CGRect) -> Void

    @Environment(\.modelContext) private var modelContext
    @Query(sort: \CollectionFolder.sortOrder) private var customFolders: [CollectionFolder]
    @Query(sort: \CollectedItem.createdAt, order: .reverse) private var allItems: [CollectedItem]

    @State private var orderStore = FolderOrderStore.shared
    @State private var folderFrames: [String: CGRect] = [:]
    @State private var pressedEntryID: String?
    @State private var dropTargetEntryID: String?
    @State private var isSearchVisible = false
    @State private var searchText = ""
    @State private var showNewFolderSheet = false
    @State private var editingFolder: CollectionFolder?
    @State private var addToFolderTarget: CollectionFolder?

    private var entries: [FolderDirectoryItem] {
        let base = orderStore.resolvedEntries(customFolders: customFolders, allItems: allItems)
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return base }
        return base.filter { $0.displayTitle.lowercased().contains(q) }
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 16) {
                if entries.isEmpty {
                    emptyHintCard
                        .padding(.top, 24)
                } else {
                    ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                        let entryItems = entry.items(from: allItems)
                        let theme = orderStore.theme(for: entry, fallbackIndex: index)
                        let isDropHit = dropTargetEntryID == entry.id

                        Button {
                            let rect = folderFrames[entry.id] ?? CGRect(x: 16, y: 180, width: 340, height: 132)
                            onOpenFolder(entry, index, rect)
                        } label: {
                            BauhausSidePullFolderCard(
                                index: index,
                                title: entry.displayTitle,
                                subtitle: entryItems.isEmpty ? "空收藏夹" : "\(entryItems.count) 条",
                                badgeText: entry.isCustom ? "自定义" : nil,
                                theme: theme,
                                items: entryItems,
                                isPressed: pressedEntryID == entry.id || isDropHit
                            )
                        }
                        .buttonStyle(BauhausPocketButtonStyle { pressed in
                            withAnimation(.spring(response: 0.24, dampingFraction: 0.78)) {
                                pressedEntryID = pressed ? entry.id : (pressedEntryID == entry.id ? nil : pressedEntryID)
                            }
                        })
                        .onGeometryChange(for: CGRect.self) { proxy in
                            proxy.frame(in: .global)
                        } action: { newFrame in
                            folderFrames[entry.id] = newFrame
                        }
                        .draggable(entry.id)
                        .dropDestination(for: String.self) { droppedIDs, _ in
                            handleDrop(droppedIDs, onto: entry)
                        } isTargeted: { targeted in
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                                if targeted {
                                    dropTargetEntryID = entry.id
                                } else if dropTargetEntryID == entry.id {
                                    dropTargetEntryID = nil
                                }
                            }
                        }
                        .contextMenu {
                            folderContextMenu(for: entry, index: index)
                        }
                    }
                }

                Button {
                    showNewFolderSheet = true
                } label: {
                    BauhausNewFolderCard(compact: false)
                }
                .buttonStyle(.plain)
                .padding(.top, 4)
            }
            .padding(.horizontal, 16)
            .padding(.top, isSearchVisible ? 112 : 62)
            .padding(.bottom, 28)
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

    private var foldersTopBar: some View {
        GlassEffectContainer(spacing: 12) {
            HStack(spacing: 10) {
                Text("folders")
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .tracking(-0.3)
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 18)
                    .frame(height: 40)
                    .glassEffect(.regular, in: Capsule())

                Spacer()

                Button {
                    showNewFolderSheet = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 40, height: 40)
                        .contentShape(Circle())
                        .glassEffect(.regular.interactive(), in: Circle())
                }
                .buttonStyle(.plain)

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
            }
        }
    }

    private var emptyHintCard: some View {
        VStack(spacing: 10) {
            Image(systemName: "folder")
                .font(.system(size: 36))
                .foregroundStyle(.secondary)
            Text("暂无文件夹")
                .font(.headline)
            Text("采集链接后会自动按来源归类（抖音 / 小红书 / X / 酷安等），也可点右上角 + 新建自定义文件夹。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.vertical, 24)
        .padding(.horizontal, 16)
    }

    @ViewBuilder
    private func folderContextMenu(for entry: FolderDirectoryItem, index: Int) -> some View {
        let currentTheme = orderStore.theme(for: entry, fallbackIndex: index)

        if let folder = entry.customFolder {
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
        }

        Button {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
                orderStore.pinToTop(entry.id, currentEntries: entries)
            }
        } label: {
            Label("置顶此文件夹", systemImage: "arrow.up.to.line")
        }

        Menu("切换配色（10 色）") {
            ForEach(BauhausPocketTheme.allCases) { theme in
                Button {
                    orderStore.setTheme(theme, for: entry, modelContext: modelContext)
                } label: {
                    if theme == currentTheme {
                        Label(theme.displayName, systemImage: "checkmark")
                    } else {
                        Text(theme.displayName)
                    }
                }
            }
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

    private func deleteFolder(_ folder: CollectionFolder) {
        for item in allItems where item.folderID == folder.id {
            item.folderID = nil
        }
        modelContext.delete(folder)
        try? modelContext.save()
    }
}

// MARK: - 120fps Multi-Card Unfold & Flatten Folder Overlay (Design B + Video Rhythm)

private struct UnfoldCardSlot: Identifiable {
    let item: CollectedItem
    let globalIndex: Int
    let centerInGrid: CGPoint
    var id: UUID { item.id }
}

struct FolderUnfoldOverlayView: View {
    let session: OpenedFolderSession
    let onClose: () -> Void
    var onSelectTag: ((String) -> Void)? = nil

    @Environment(\.modelContext) private var modelContext
    @Query(sort: \CollectionFolder.sortOrder) private var customFolders: [CollectionFolder]
    @Query(sort: \CollectedItem.createdAt, order: .reverse) private var allItems: [CollectedItem]

    @State private var orderStore = FolderOrderStore.shared
    @State private var unfoldProgress: CGFloat = 0
    @State private var isClosing = false
    @State private var isInteractive = false
    @State private var hasAppeared = false
    @State private var scrollOffset: CGFloat = 0
    @State private var searchQuery = ""
    @State private var isSearchVisible = false
    @State private var showAddSheet = false
    @State private var showEditSheet = false
    @State private var showDeleteConfirm = false
    @State private var dragDismissX: CGFloat = 0

    private var currentCustomFolder: CollectionFolder? {
        guard let target = session.entry.customFolder else { return nil }
        return customFolders.first(where: { $0.id == target.id })
    }

    private var theme: BauhausPocketTheme {
        if let custom = currentCustomFolder {
            return BauhausPocketTheme.resolve(colorHex: custom.colorHex, fallbackIndex: session.themeIndex)
        }
        return orderStore.theme(for: session.entry, fallbackIndex: session.themeIndex)
    }

    private var folderTitle: String {
        currentCustomFolder?.name ?? session.entry.displayTitle
    }

    private var folderItems: [CollectedItem] {
        let base: [CollectedItem]
        switch session.entry {
        case .source(let platform):
            base = allItems.filter { $0.platform == platform }
        case .custom(let folder):
            base = allItems.filter { $0.folderID == folder.id }
        }
        return base
            .filter { $0.matchesSearch(searchQuery) }
            .sorted { lhs, rhs in
                if lhs.isPinned != rhs.isPinned { return lhs.isPinned && !rhs.isPinned }
                return lhs.createdAt > rhs.createdAt
            }
    }

    var body: some View {
        GeometryReader { geo in
            let containerFrame = geo.frame(in: .global)
            let horizontalMargin: CGFloat = 12
            let colSpacing: CGFloat = 10
            let gridWidth = max(geo.size.width - horizontalMargin * 2, 240)
            let colWidth = (gridWidth - colSpacing) * 0.5
            let gridTopPad: CGFloat = isSearchVisible ? 112 : 62

            let safeOrigin: CGRect = session.originRect.width > 20
                ? session.originRect
                : CGRect(x: 16, y: 180, width: max(geo.size.width - 32, 280), height: 132)
            let stackOrigin = CGPoint(x: safeOrigin.maxX - 72, y: safeOrigin.midY)
            let layout = computeColumns(items: folderItems, colWidth: colWidth, spacing: colSpacing)
            let gridOriginGlobal = CGPoint(
                x: containerFrame.minX + horizontalMargin,
                y: containerFrame.minY + gridTopPad - scrollOffset
            )

            ZStack {
                LiquidHeaderBackdrop()
                    .opacity(unfoldProgress > 0.01 ? 1.0 : 0.0)
                    .animation(.easeOut(duration: isClosing ? 0.22 : 0.18), value: unfoldProgress)

                ScrollView {
                    if folderItems.isEmpty {
                        emptyFolderState
                            .padding(.top, gridTopPad + 48)
                            .padding(.horizontal, 24)
                            .opacity(unfoldProgress > 0.01 ? 1.0 : 0.0)
                            .scaleEffect(unfoldProgress > 0.01 ? 1.0 : 0.92)
                            .animation(.spring(response: 0.34, dampingFraction: 0.86), value: unfoldProgress)
                    } else {
                        HStack(alignment: .top, spacing: colSpacing) {
                            VStack(spacing: colSpacing) {
                                ForEach(layout.left) { slot in
                                    animatedGridCard(
                                        slot: slot,
                                        gridOriginGlobal: gridOriginGlobal,
                                        stackOrigin: stackOrigin,
                                        viewportMidY: containerFrame.minY + geo.size.height * 0.5,
                                        viewportHalfSpan: geo.size.height * 0.72
                                    )
                                }
                            }
                            .frame(width: colWidth)

                            VStack(spacing: colSpacing) {
                                ForEach(layout.right) { slot in
                                    animatedGridCard(
                                        slot: slot,
                                        gridOriginGlobal: gridOriginGlobal,
                                        stackOrigin: stackOrigin,
                                        viewportMidY: containerFrame.minY + geo.size.height * 0.5,
                                        viewportHalfSpan: geo.size.height * 0.72
                                    )
                                }
                            }
                            .frame(width: colWidth)
                        }
                        .padding(.horizontal, horizontalMargin)
                        .padding(.top, gridTopPad)
                        .padding(.bottom, 92)
                    }
                }
                .scrollClipDisabled()
                .scrollDismissesKeyboard(.interactively)
                .onScrollGeometryChange(for: CGFloat.self) { scrollGeo in
                    scrollGeo.contentOffset.y + scrollGeo.contentInsets.top
                } action: { _, newOffset in
                    scrollOffset = newOffset
                }
                .allowsHitTesting(isInteractive && !isClosing)
            }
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
                .opacity(unfoldProgress > 0.01 ? 1.0 : 0.0)
                .animation(.easeOut(duration: 0.2), value: unfoldProgress)
            }
            .overlay(alignment: .bottomTrailing) {
                if currentCustomFolder != nil && unfoldProgress > 0.5 && !isClosing {
                    ZStack {
                        Color.black.opacity(0.001)
                            .frame(width: 72, height: 72)
                            .contentShape(Circle())
                            .onTapGesture { showAddSheet = true }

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
                    }
                    .padding(.trailing, 14)
                    .padding(.bottom, 10)
                    .transition(.scale.combined(with: .opacity))
                }
            }
            .offset(x: dragDismissX)
            .simultaneousGesture(
                DragGesture(minimumDistance: 18, coordinateSpace: .local)
                    .onChanged { val in
                        if val.startLocation.x < 34 && val.translation.width > 0 {
                            dragDismissX = val.translation.width * 0.75
                        }
                    }
                    .onEnded { val in
                        if val.startLocation.x < 34 && val.translation.width > 88 {
                            triggerClose()
                        } else {
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.82)) {
                                dragDismissX = 0
                            }
                        }
                    }
            )
        }
        .onAppear {
            guard !hasAppeared else { return }
            hasAppeared = true
            isClosing = false
            isInteractive = false
            unfoldProgress = 0
            DispatchQueue.main.async {
                withAnimation(.spring(response: 0.42, dampingFraction: 0.85)) {
                    unfoldProgress = 1
                }
            }
            Task {
                try? await Task.sleep(nanoseconds: 280_000_000)
                isInteractive = true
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
                    initialTheme: theme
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
                    onClose()
                }
            }
        } message: {
            Text("删除文件夹不会删除里面的收藏条目，它们会回到主页列表。")
        }
    }

    @ViewBuilder
    private func animatedGridCard(
        slot: UnfoldCardSlot,
        gridOriginGlobal: CGPoint,
        stackOrigin: CGPoint,
        viewportMidY: CGFloat,
        viewportHalfSpan: CGFloat
    ) -> some View {
        let cardScreenCenter = CGPoint(
            x: gridOriginGlobal.x + slot.centerInGrid.x,
            y: gridOriginGlobal.y + slot.centerInGrid.y
        )
        let isFirstWave = slot.globalIndex < 6
        let isVisibleOnScreen = abs(cardScreenCenter.y - viewportMidY) < viewportHalfSpan
        let shouldFlyToStack = isClosing ? isVisibleOnScreen : isFirstWave
        let atRest = unfoldProgress < 0.5
        let fanAngles: [Double] = [-7, 4, 10, -4, 6, -2]

        let dx = (atRest && shouldFlyToStack) ? (stackOrigin.x - cardScreenCenter.x) : 0
        let dy = (atRest && shouldFlyToStack) ? (stackOrigin.y - cardScreenCenter.y) : 0
        let angle = (atRest && shouldFlyToStack) ? fanAngles[slot.globalIndex % fanAngles.count] : 0
        let scale: CGFloat = (atRest && shouldFlyToStack) ? 0.44 : 1.0
        let alpha: Double = atRest ? (shouldFlyToStack ? (isClosing ? 0.0 : 0.94) : 0.0) : 1.0

        NavigationLink(value: slot.item.id) {
            CollectionCardView(item: slot.item)
        }
        .buttonStyle(.plain)
        .contextMenu {
            cardContextMenu(for: slot.item)
        }
        .scaleEffect(scale)
        .rotationEffect(.degrees(angle))
        .offset(x: dx, y: dy)
        .opacity(alpha)
        .animation(
            .spring(response: isClosing ? 0.30 : 0.42, dampingFraction: 0.85)
                .delay(isClosing ? 0 : Double(min(slot.globalIndex, 5)) * 0.022),
            value: unfoldProgress
        )
    }

    private func computeColumns(items: [CollectedItem], colWidth: CGFloat, spacing: CGFloat) -> (left: [UnfoldCardSlot], right: [UnfoldCardSlot]) {
        var left: [UnfoldCardSlot] = []
        var right: [UnfoldCardSlot] = []
        var leftY: CGFloat = 0
        var rightY: CGFloat = 0

        for (idx, item) in items.enumerated() {
            let hasCover = item.coverLocalPath != nil
                || item.coverRemoteURL != nil
                || item.mediaItems.first?.localImagePath != nil
                || item.mediaItems.first?.remoteImageURL != nil
            let estH: CGFloat = hasCover ? (colWidth / item.coverAspectRatio + 84) : 128

            if leftY <= rightY {
                let slot = UnfoldCardSlot(
                    item: item,
                    globalIndex: idx,
                    centerInGrid: CGPoint(x: colWidth * 0.5, y: leftY + estH * 0.5)
                )
                left.append(slot)
                leftY += estH + spacing
            } else {
                let slot = UnfoldCardSlot(
                    item: item,
                    globalIndex: idx,
                    centerInGrid: CGPoint(x: colWidth + spacing + colWidth * 0.5, y: rightY + estH * 0.5)
                )
                right.append(slot)
                rightY += estH + spacing
            }
        }
        return (left, right)
    }

    private var alignedTopBar: some View {
        GlassEffectContainer(spacing: 12) {
            HStack(spacing: 10) {
                Button {
                    triggerClose()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 40, height: 40)
                        .contentShape(Circle())
                        .glassEffect(.regular.interactive(), in: Circle())
                }
                .buttonStyle(.plain)

                HStack(spacing: 8) {
                    Text(String(format: "%02d", session.themeIndex + 1))
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(theme.primaryTextColor)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(
                            LinearGradient(
                                colors: [theme.topColor, theme.bottomColor],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                        )

                    VStack(alignment: .leading, spacing: 1) {
                        Text(folderTitle)
                            .font(.system(size: 15.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text("\(folderItems.count) 条收藏")
                            .font(.system(size: 10.5, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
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

                Menu {
                    if currentCustomFolder != nil {
                        Button {
                            showEditSheet = true
                        } label: {
                            Label("重命名与配色", systemImage: "pencil")
                        }
                    }

                    Menu("切换配色（10 色）") {
                        ForEach(BauhausPocketTheme.allCases) { option in
                            Button {
                                orderStore.setTheme(option, for: session.entry, modelContext: modelContext)
                            } label: {
                                if option == theme {
                                    Label(option.displayName, systemImage: "checkmark")
                                } else {
                                    Text(option.displayName)
                                }
                            }
                        }
                    }

                    if currentCustomFolder != nil {
                        Divider()
                        Button(role: .destructive) {
                            showDeleteConfirm = true
                        } label: {
                            Label("删除文件夹", systemImage: "trash")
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

    private func triggerClose() {
        guard !isClosing else { return }
        isClosing = true
        isInteractive = false
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation(.spring(response: 0.30, dampingFraction: 0.88)) {
            unfoldProgress = 0
            dragDismissX = 0
        }
        Task {
            try? await Task.sleep(nanoseconds: 300_000_000)
            onClose()
        }
    }

    private var emptyFolderState: some View {
        VStack(spacing: 14) {
            Image(systemName: "folder")
                .font(.system(size: 40))
                .foregroundStyle(theme.topColor)
            Text("「\(folderTitle)」还是空的")
                .font(.headline)
            Text(currentCustomFolder != nil ? "点右下角「+」直接采集进此文件夹，或从主页长按卡片移入。" : "采集该来源的链接后会自动出现在这里。")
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

    @ViewBuilder
    private func cardContextMenu(for item: CollectedItem) -> some View {
        Button {
            item.isPinned.toggle()
            try? modelContext.save()
        } label: {
            Label(item.isPinned ? "取消置顶" : "置顶卡片", systemImage: item.isPinned ? "pin.slash" : "pin")
        }

        if let folder = currentCustomFolder, item.folderID == folder.id {
            Button {
                item.folderID = nil
                try? modelContext.save()
            } label: {
                Label("移出此文件夹（回到主页）", systemImage: "folder.badge.minus")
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

// MARK: - Folder Create / Edit Sheet (10 Curated Bauhaus Colors)

struct FolderEditorSheet: View {
    enum Mode {
        case create(defaultIndex: Int)
        case edit

        var title: String {
            switch self {
            case .create: return "新建收藏夹"
            case .edit: return "编辑收藏夹"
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

    private let colorColumns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 5)

    var body: some View {
        NavigationStack {
            Form {
                Section("实时预览") {
                    BauhausSidePullFolderCard(
                        index: previewIndex,
                        title: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "未命名文件夹" : name,
                        subtitle: "0 条",
                        badgeText: "自定义",
                        theme: selectedTheme,
                        items: []
                    )
                    .padding(.vertical, 6)
                    .listRowBackground(Color.clear)
                }

                Section("名称") {
                    TextField("如：AI 灵感 / 设计参考 / 穿搭", text: $name)
                }

                Section("包豪斯 / 瑞士 10 色档案袋（\(selectedTheme.displayName)）") {
                    LazyVGrid(columns: colorColumns, spacing: 12) {
                        ForEach(BauhausPocketTheme.allCases) { theme in
                            Button {
                                selectedTheme = theme
                            } label: {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(
                                            LinearGradient(
                                                colors: [theme.topColor, theme.bottomColor],
                                                startPoint: .top,
                                                endPoint: .bottom
                                            )
                                        )
                                        .frame(height: 40)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .stroke(
                                                    selectedTheme == theme ? Color.primary : Color.primary.opacity(0.14),
                                                    lineWidth: selectedTheme == theme ? 2.2 : 0.6
                                                )
                                        )

                                    if selectedTheme == theme {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 13, weight: .bold))
                                            .foregroundStyle(theme.primaryTextColor)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 6)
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
        .presentationDetents([.medium, .large])
    }

    private var previewIndex: Int {
        switch mode {
        case .create(let idx): return idx
        case .edit: return BauhausPocketTheme.allCases.firstIndex(of: selectedTheme) ?? 0
        }
    }
}
