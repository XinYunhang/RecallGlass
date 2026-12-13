import SwiftUI
import SwiftData
import Observation
import UIKit
import QuartzCore

// MARK: - Unified Smart + Source + Custom Folder Identity & Pinned Order Store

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

    var accentColor: Color {
        switch self {
        case .uncategorized: return SwissEditorialPalette.inkCapsule
        case .starred: return Color(red: 0.94, green: 0.68, blue: 0.14)
        case .source, .custom: return SwissEditorialPalette.persimmon
        }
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

    func setTheme(_ theme: BauhausPocketTheme, for entry: FolderDirectoryItem, modelContext: ModelContext) {
        switch entry {
        case .uncategorized, .starred:
            break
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
    var entries: [FolderDirectoryItem] = []
    var activeIndex: Int = 0
    var cardRects: [String: CGRect] = [:]
    var smartPillRects: [String: CGRect] = [:]
    var sectionHeaderRect: CGRect? = nil
    var newFolderRect: CGRect? = nil
    var isSearchVisible: Bool = false
    var searchText: String = ""
}

// MARK: - v2.6.0 Bento Collage Collections View (2-Column Grid + Smart Pills)

struct FoldersTabView: View {
    var isOverlayActive: Bool = false
    var onOpenFolder: (OpenedFolderSession) -> Void

    @Environment(\.modelContext) private var modelContext
    @Query(sort: \CollectionFolder.sortOrder) private var customFolders: [CollectionFolder]
    @Query(sort: \CollectedItem.createdAt, order: .reverse) private var allItems: [CollectedItem]

    @State private var orderStore = FolderOrderStore.shared
    @State private var cardFrames: [String: CGRect] = [:]
    @State private var smartPillFrames: [String: CGRect] = [:]
    @State private var sectionHeaderFrame: CGRect? = nil
    @State private var newFolderFrame: CGRect? = nil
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

    private var uncategorizedCount: Int {
        allItems.filter { $0.folderID == nil }.count
    }

    private var starredCount: Int {
        allItems.filter { $0.isPinned }.count
    }

    var body: some View {
        GeometryReader { geo in
            let cardWidth = BentoGridMetrics.cardWidth(for: geo.size.width)
            let columns = [
                GridItem(.fixed(cardWidth), spacing: BentoGridMetrics.gridSpacing),
                GridItem(.fixed(cardWidth), spacing: BentoGridMetrics.gridSpacing)
            ]

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // Row 1: Smart Pills (未分类 + 星标)
                    HStack(spacing: BentoGridMetrics.gridSpacing) {
                        Button {
                            openSmartEntry(.uncategorized, fallbackRect: CGRect(x: 16, y: 120, width: cardWidth, height: 48))
                        } label: {
                            BentoSmartPillView(
                                iconName: "tray",
                                title: "未分类",
                                count: uncategorizedCount,
                                isDropTargeted: dropTargetEntryID == FolderDirectoryItem.uncategorized.id
                            )
                        }
                        .buttonStyle(.plain)
                        .onGeometryChange(for: CGRect.self) { proxy in
                            proxy.frame(in: .global)
                        } action: { rect in
                            smartPillFrames[FolderDirectoryItem.uncategorized.id] = rect
                        }
                        .dropDestination(for: String.self) { droppedIDs, _ in
                            handleDropToUncategorized(droppedIDs)
                        } isTargeted: { targeted in
                            updateDropTarget(FolderDirectoryItem.uncategorized.id, targeted: targeted)
                        }

                        Button {
                            openSmartEntry(.starred, fallbackRect: CGRect(x: 16 + cardWidth + BentoGridMetrics.gridSpacing, y: 120, width: cardWidth, height: 48))
                        } label: {
                            BentoSmartPillView(
                                iconName: "star",
                                title: "星标",
                                count: starredCount,
                                isDropTargeted: dropTargetEntryID == FolderDirectoryItem.starred.id
                            )
                        }
                        .buttonStyle(.plain)
                        .onGeometryChange(for: CGRect.self) { proxy in
                            proxy.frame(in: .global)
                        } action: { rect in
                            smartPillFrames[FolderDirectoryItem.starred.id] = rect
                        }
                        .dropDestination(for: String.self) { droppedIDs, _ in
                            handleDropToStarred(droppedIDs)
                        } isTargeted: { targeted in
                            updateDropTarget(FolderDirectoryItem.starred.id, targeted: targeted)
                        }
                    }

                    // Section Header
                    Text("收藏夹")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.leading, 2)
                        .padding(.top, 2)
                        .onGeometryChange(for: CGRect.self) { proxy in
                            proxy.frame(in: .global)
                        } action: { rect in
                            sectionHeaderFrame = rect
                        }

                    // 2-Column Bento Collage Grid
                    if entries.isEmpty && !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        emptyHintCard
                            .frame(maxWidth: .infinity)
                            .padding(.top, 16)
                    } else {
                        LazyVGrid(columns: columns, alignment: .leading, spacing: BentoGridMetrics.gridSpacing) {
                            ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                                let entryItems = entry.items(from: allItems)
                                let isDropHit = dropTargetEntryID == entry.id

                                Button {
                                    let fallbackOrigin = CGRect(
                                        x: BentoGridMetrics.horizontalPadding + CGFloat(index % 2) * (cardWidth + BentoGridMetrics.gridSpacing),
                                        y: 200 + CGFloat(index / 2) * (BentoGridMetrics.cardHeight(for: cardWidth) + BentoGridMetrics.gridSpacing),
                                        width: cardWidth,
                                        height: BentoGridMetrics.cardHeight(for: cardWidth)
                                    )
                                    let origin = cardFrames[entry.id] ?? fallbackOrigin
                                    onOpenFolder(
                                        OpenedFolderSession(
                                            entry: entry,
                                            themeIndex: index,
                                            originRect: origin,
                                            entries: entries,
                                            activeIndex: index,
                                            cardRects: cardFrames,
                                            smartPillRects: smartPillFrames,
                                            sectionHeaderRect: sectionHeaderFrame,
                                            newFolderRect: newFolderFrame,
                                            isSearchVisible: isSearchVisible,
                                            searchText: searchText
                                        )
                                    )
                                } label: {
                                    BentoCollectionCardView(
                                        title: entry.displayTitle,
                                        items: entryItems,
                                        cardWidth: cardWidth,
                                        isDropTargeted: isDropHit
                                    )
                                    .scaleEffect(isDropHit ? 1.02 : 1.0)
                                }
                                .buttonStyle(.plain)
                                .onGeometryChange(for: CGRect.self) { proxy in
                                    proxy.frame(in: .global)
                                } action: { newFrame in
                                    cardFrames[entry.id] = newFrame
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
                            .onGeometryChange(for: CGRect.self) { proxy in
                                proxy.frame(in: .global)
                            } action: { rect in
                                newFolderFrame = rect
                            }
                        }
                    }
                }
                .padding(.horizontal, BentoGridMetrics.horizontalPadding)
                .padding(.top, isSearchVisible ? 112 : 62)
                .padding(.bottom, 110)
            }
            .scrollClipDisabled()
            .scrollDismissesKeyboard(.interactively)
            .opacity(isOverlayActive ? 0.0 : 1.0)
            .allowsHitTesting(!isOverlayActive)
            .overlay(alignment: .top) {
                ProgressiveBlurTopHeader {
                    VStack(spacing: 8) {
                        foldersTopBar

                        if isSearchVisible {
                            HStack(spacing: 8) {
                                Image(systemName: "magnifyingglass")
                                    .foregroundStyle(.secondary)
                                TextField("筛选来源或自定义收藏夹...", text: $searchText)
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
                .opacity(isOverlayActive ? 0.0 : 1.0)
                .allowsHitTesting(!isOverlayActive)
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

    private func openSmartEntry(_ entry: FolderDirectoryItem, fallbackRect: CGRect) {
        let origin = smartPillFrames[entry.id] ?? fallbackRect
        onOpenFolder(
            OpenedFolderSession(
                entry: entry,
                themeIndex: entry == .starred ? 5 : 9,
                originRect: origin,
                entries: entries,
                activeIndex: -1,
                cardRects: cardFrames,
                smartPillRects: smartPillFrames,
                sectionHeaderRect: sectionHeaderFrame,
                newFolderRect: newFolderFrame,
                isSearchVisible: isSearchVisible,
                searchText: searchText
            )
        )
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
                        Label("新建收藏夹", systemImage: "folder.badge.plus")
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
            Text("没有匹配的收藏夹")
                .font(.headline)
            Text("试试其他关键词，或点右上角「...」新建收藏夹。")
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
                Label("添加链接到此收藏夹", systemImage: "plus.circle")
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
            Label("置顶此收藏夹", systemImage: "arrow.up.to.line")
        }

        if let folder = entry.customFolder {
            Divider()
            Button(role: .destructive) {
                deleteFolder(folder)
            } label: {
                Label("删除自定义收藏夹", systemImage: "trash")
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

// MARK: - True Hardware-Locked 120fps CoreAnimation Bento-Unfold Stage (v2.6.0)

private struct UnfoldCardSlot: Identifiable {
    let item: CollectedItem
    let globalIndex: Int
    let frameInGrid: CGRect
    var id: UUID { item.id }
}

private struct BentoSiblingSnapshot: Identifiable {
    let id: String
    let title: String
    let previewItems: [CollectedItem]
    let totalCount: Int
    let frame: CGRect
}

private struct BentoSmartPillSnapshot: Identifiable {
    let id: String
    let iconName: String
    let title: String
    let count: Int
    let frame: CGRect
    let isActive: Bool
}

private struct BentoFlyingCardSpec: Identifiable {
    let item: CollectedItem
    let idx: Int
    let slotFrameInStage: CGRect?
    let slotCornerRadius: CGFloat
    let p1x: CGFloat
    let p1y: CGFloat
    let targetH: CGFloat
    let isMeasured: Bool
    var id: UUID { item.id }
}

private struct CoreAnimationBentoStage: UIViewRepresentable {
    let runID: UUID
    let isOpening: Bool
    let isSmartOrigin: Bool
    let originRectInStage: CGRect
    let activeTitle: String
    let activeTotalCount: Int
    let smartPills: [BentoSmartPillSnapshot]
    let sectionHeaderFrame: CGRect?
    let siblings: [BentoSiblingSnapshot]
    let newFolderFrame: CGRect?
    let flyingCards: [BentoFlyingCardSpec]
    let bentoCardWidth: CGFloat
    let colWidth: CGFloat
    let containerSize: CGSize
    let scrollSnapshot: CGFloat
    let colorScheme: ColorScheme
    let displayScale: CGFloat
    let onFinished: () -> Void

    final class Coordinator {
        var lastRunID: UUID?
        var cachedSmartPillImages: [String: CGImage] = [:]
        var cachedSectionHeaderImage: CGImage?
        var cachedSiblingImages: [String: CGImage] = [:]
        var cachedNewFolderImage: CGImage?
        var cachedActiveShellKey: String = ""
        var cachedActiveShellImage: CGImage?
        var cachedCardImages: [UUID: CGImage] = [:]
        var cachedThumbImages: [String: CGImage] = [:]
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: CGRect(origin: .zero, size: containerSize))
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        view.clipsToBounds = true
        return view
    }

    @MainActor
    private func snapshotImage<V: View>(_ view: V) -> CGImage? {
        let renderer = ImageRenderer(content: view.environment(\.colorScheme, colorScheme))
        renderer.scale = max(displayScale, 2.0)
        renderer.isOpaque = false
        return renderer.cgImage
    }

    /// Balanced 120Hz cinema curve: brisk takeoff, crystal-clear mid-flight unfold, silky ProMotion settle.
    private func buildSmoothTimeline(steps: Int) -> ([CGFloat], [NSNumber]) {
        var samples: [CGFloat] = []
        samples.reserveCapacity(steps + 1)
        var keyTimes: [NSNumber] = []
        keyTimes.reserveCapacity(steps + 1)

        for i in 0...steps {
            let s = CGFloat(i) / CGFloat(steps)
            let sm = s * s * (3.0 - 2.0 * s)
            let eo = 1.0 - pow(1.0 - s, 2.15)
            let eased = SlantedCabinetMetrics.clamp(0.65 * sm + 0.35 * eo, 0.0, 1.0)
            samples.append(isOpening ? eased : (1.0 - eased))
            keyTimes.append(NSNumber(value: Double(s)))
        }
        return (samples, keyTimes)
    }

    private func makeKeyframe(
        keyPath: String,
        values: [Any],
        keyTimes: [NSNumber],
        duration: CFTimeInterval
    ) -> CAKeyframeAnimation {
        let anim = CAKeyframeAnimation(keyPath: keyPath)
        anim.values = values
        anim.keyTimes = keyTimes
        anim.duration = duration
        anim.calculationMode = .linear
        anim.fillMode = .forwards
        anim.isRemovedOnCompletion = false
        anim.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        return anim
    }

    private func addRecedingLayer(
        cgImg: CGImage,
        frame: CGRect,
        pad: CGFloat,
        scale: CGFloat,
        zPos: CGFloat,
        originCenter: CGPoint,
        tSamples: [CGFloat],
        keyTimes: [NSNumber],
        duration: CFTimeInterval,
        to rootLayer: CALayer
    ) {
        let layer = CALayer()
        layer.contents = cgImg
        layer.contentsScale = scale
        layer.bounds = CGRect(x: 0, y: 0, width: frame.width + pad * 2, height: frame.height + pad * 2)
        layer.zPosition = zPos

        let restCenter = CGPoint(x: frame.midX, y: frame.midY)
        let dx = restCenter.x - originCenter.x
        let dy = restCenter.y - originCenter.y
        let dist = max(hypot(dx, dy), 1)
        let pushX = (dx / dist) * 26
        let pushY = (dy / dist) * 26

        var posValues: [NSValue] = []
        var scaleValues: [NSNumber] = []
        var alphaValues: [NSNumber] = []
        posValues.reserveCapacity(tSamples.count)
        scaleValues.reserveCapacity(tSamples.count)
        alphaValues.reserveCapacity(tSamples.count)

        for t in tSamples {
            let u = SlantedCabinetMetrics.smoothstep(0.0, 0.36, t)
            posValues.append(NSValue(cgPoint: CGPoint(x: restCenter.x + pushX * u, y: restCenter.y + pushY * u)))
            scaleValues.append(NSNumber(value: Double(SlantedCabinetMetrics.lerp(1.0, 0.90, u))))
            alphaValues.append(NSNumber(value: Double(1.0 - u)))
        }

        layer.position = posValues.last?.cgPointValue ?? restCenter
        let finalS = CGFloat(scaleValues.last?.doubleValue ?? 1.0)
        layer.transform = CATransform3DMakeScale(finalS, finalS, 1)
        layer.opacity = alphaValues.last?.floatValue ?? 0

        layer.add(makeKeyframe(keyPath: "position", values: posValues, keyTimes: keyTimes, duration: duration), forKey: "pos")
        layer.add(makeKeyframe(keyPath: "transform.scale", values: scaleValues, keyTimes: keyTimes, duration: duration), forKey: "sc")
        layer.add(makeKeyframe(keyPath: "opacity", values: alphaValues, keyTimes: keyTimes, duration: duration), forKey: "op")
        rootLayer.addSublayer(layer)
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        guard context.coordinator.lastRunID != runID else { return }
        context.coordinator.lastRunID = runID

        let currentRunID = runID
        let rootLayer = uiView.layer
        rootLayer.sublayers?.forEach { $0.removeFromSuperlayer() }
        uiView.frame = CGRect(origin: .zero, size: containerSize)

        let scale = max(displayScale, 2.0)
        let pad: CGFloat = 14
        let isEmptyFolder = flyingCards.isEmpty
        // 96 samples over 0.72s ≈ 7.5ms/sample -> locked 120Hz ProMotion cadence
        let steps = isEmptyFolder ? 56 : 96
        let duration: CFTimeInterval = isEmptyFolder
            ? (isOpening ? 0.46 : 0.42)
            : (isOpening ? 0.72 : 0.64)
        let (tSamples, keyTimes) = buildSmoothTimeline(steps: steps)

        // Warm synchronous NSCache only for uncached assets
        for spec in flyingCards where context.coordinator.cachedCardImages[spec.item.id] == nil {
            let cover = spec.item.coverLocalPath ?? spec.item.mediaItems.first?.localImagePath
            ImageMemoryCache.shared.warmUpSync(localPath: cover, maxPixelSize: 480)
            ImageMemoryCache.shared.warmUpSync(localPath: spec.item.authorAvatarLocalPath, maxPixelSize: 96)
        }
        for sibling in siblings where context.coordinator.cachedSiblingImages[sibling.id] == nil {
            for item in sibling.previewItems {
                let cover = item.coverLocalPath ?? item.mediaItems.first?.localImagePath
                ImageMemoryCache.shared.warmUpSync(localPath: cover, maxPixelSize: 420)
            }
        }

        let originCenter = CGPoint(x: originRectInStage.midX, y: originRectInStage.midY)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock {
            DispatchQueue.main.async {
                if context.coordinator.lastRunID == currentRunID {
                    onFinished()
                }
            }
        }

        // 1. Smart Pills (receding siblings, or expanding active pill)
        for pill in smartPills {
            let cacheKey = "\(pill.id)|\(pill.count)"
            let cgImg: CGImage?
            if let cached = context.coordinator.cachedSmartPillImages[cacheKey] {
                cgImg = cached
            } else {
                let v = BentoSmartPillView(iconName: pill.iconName, title: pill.title, count: pill.count)
                    .frame(width: pill.frame.width, height: pill.frame.height)
                    .padding(pad)
                let rendered = snapshotImage(v)
                if let rendered { context.coordinator.cachedSmartPillImages[cacheKey] = rendered }
                cgImg = rendered
            }
            guard let cgImg else { continue }

            if pill.isActive {
                let layer = CALayer()
                layer.contents = cgImg
                layer.contentsScale = scale
                layer.bounds = CGRect(x: 0, y: 0, width: pill.frame.width + pad * 2, height: pill.frame.height + pad * 2)
                layer.position = CGPoint(x: pill.frame.midX, y: pill.frame.midY)
                layer.zPosition = 20

                var scaleValues: [NSNumber] = []
                var alphaValues: [NSNumber] = []
                for t in tSamples {
                    let u = SlantedCabinetMetrics.smoothstep(0.02, 0.34, t)
                    scaleValues.append(NSNumber(value: Double(SlantedCabinetMetrics.lerp(1.0, 1.08, u))))
                    alphaValues.append(NSNumber(value: Double(1.0 - u)))
                }
                let finalS = CGFloat(scaleValues.last?.doubleValue ?? 1.0)
                layer.transform = CATransform3DMakeScale(finalS, finalS, 1)
                layer.opacity = alphaValues.last?.floatValue ?? 0
                layer.add(makeKeyframe(keyPath: "transform.scale", values: scaleValues, keyTimes: keyTimes, duration: duration), forKey: "sc")
                layer.add(makeKeyframe(keyPath: "opacity", values: alphaValues, keyTimes: keyTimes, duration: duration), forKey: "op")
                rootLayer.addSublayer(layer)
            } else {
                addRecedingLayer(
                    cgImg: cgImg,
                    frame: pill.frame,
                    pad: pad,
                    scale: scale,
                    zPos: 10,
                    originCenter: originCenter,
                    tSamples: tSamples,
                    keyTimes: keyTimes,
                    duration: duration,
                    to: rootLayer
                )
            }
        }

        // 1b. Section Header ("收藏夹")
        if let headerFrame = sectionHeaderFrame {
            let cgImg: CGImage?
            if let cached = context.coordinator.cachedSectionHeaderImage {
                cgImg = cached
            } else {
                let v = Text("收藏夹")
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: headerFrame.width, height: headerFrame.height, alignment: .leading)
                let rendered = snapshotImage(v)
                context.coordinator.cachedSectionHeaderImage = rendered
                cgImg = rendered
            }
            if let cgImg {
                addRecedingLayer(
                    cgImg: cgImg,
                    frame: headerFrame,
                    pad: 0,
                    scale: scale,
                    zPos: 10,
                    originCenter: originCenter,
                    tSamples: tSamples,
                    keyTimes: keyTimes,
                    duration: duration,
                    to: rootLayer
                )
            }
        }

        // 2. Sibling Bento Collection Cards (recede gently away from tapped card)
        for sibling in siblings {
            let cgImg: CGImage?
            if let cached = context.coordinator.cachedSiblingImages[sibling.id] {
                cgImg = cached
            } else {
                let v = BentoCollectionCardView(
                    title: sibling.title,
                    items: sibling.previewItems,
                    cardWidth: sibling.frame.width,
                    totalCountOverride: sibling.totalCount,
                    preSortedPreviews: sibling.previewItems
                )
                .padding(pad)
                let rendered = snapshotImage(v)
                if let rendered { context.coordinator.cachedSiblingImages[sibling.id] = rendered }
                cgImg = rendered
            }
            guard let cgImg else { continue }

            addRecedingLayer(
                cgImg: cgImg,
                frame: sibling.frame,
                pad: pad,
                scale: scale,
                zPos: 12,
                originCenter: originCenter,
                tSamples: tSamples,
                keyTimes: keyTimes,
                duration: duration,
                to: rootLayer
            )
        }

        // 2b. Dashed "新建收藏夹" Bento card
        if let nfFrame = newFolderFrame, nfFrame.minY < containerSize.height + 60 {
            let cgImg: CGImage?
            if let cached = context.coordinator.cachedNewFolderImage {
                cgImg = cached
            } else {
                let v = BentoNewFolderCardView(cardWidth: nfFrame.width)
                    .padding(pad)
                let rendered = snapshotImage(v)
                context.coordinator.cachedNewFolderImage = rendered
                cgImg = rendered
            }
            if let cgImg {
                addRecedingLayer(
                    cgImg: cgImg,
                    frame: nfFrame,
                    pad: pad,
                    scale: scale,
                    zPos: 12,
                    originCenter: originCenter,
                    tSamples: tSamples,
                    keyTimes: keyTimes,
                    duration: duration,
                    to: rootLayer
                )
            }
        }

        // 3. Tapped Bento Card Shell (white frame + title footer dissolves cleanly as cards fly out)
        if !isSmartOrigin {
            let shellKey = "\(activeTitle)|\(activeTotalCount)|\(isEmptyFolder)"
            if context.coordinator.cachedActiveShellKey != shellKey {
                context.coordinator.cachedActiveShellKey = shellKey
                context.coordinator.cachedActiveShellImage = nil
            }
            let cgShell: CGImage?
            if let cached = context.coordinator.cachedActiveShellImage {
                cgShell = cached
            } else {
                let shellView = BentoCollectionCardView(
                    title: activeTitle,
                    items: [],
                    cardWidth: originRectInStage.width,
                    totalCountOverride: activeTotalCount,
                    hideCollageThumbnails: !isEmptyFolder
                )
                .padding(pad)
                let rendered = snapshotImage(shellView)
                context.coordinator.cachedActiveShellImage = rendered
                cgShell = rendered
            }
            if let cgShell {
                let shellLayer = CALayer()
                shellLayer.contents = cgShell
                shellLayer.contentsScale = scale
                shellLayer.bounds = CGRect(x: 0, y: 0, width: originRectInStage.width + pad * 2, height: originRectInStage.height + pad * 2)
                shellLayer.position = originCenter
                shellLayer.zPosition = 22

                var scaleValues: [NSNumber] = []
                var alphaValues: [NSNumber] = []
                scaleValues.reserveCapacity(steps + 1)
                alphaValues.reserveCapacity(steps + 1)
                for t in tSamples {
                    let u = SlantedCabinetMetrics.smoothstep(0.02, 0.36, t)
                    scaleValues.append(NSNumber(value: Double(SlantedCabinetMetrics.lerp(1.0, 1.07, u))))
                    alphaValues.append(NSNumber(value: Double(1.0 - u)))
                }
                let finalS = CGFloat(scaleValues.last?.doubleValue ?? 1.0)
                shellLayer.transform = CATransform3DMakeScale(finalS, finalS, 1)
                shellLayer.opacity = alphaValues.last?.floatValue ?? 0
                shellLayer.add(makeKeyframe(keyPath: "transform.scale", values: scaleValues, keyTimes: keyTimes, duration: duration), forKey: "sc")
                shellLayer.add(makeKeyframe(keyPath: "opacity", values: alphaValues, keyTimes: keyTimes, duration: duration), forKey: "op")
                rootLayer.addSublayer(shellLayer)
            }
        }

        // 4. Flying Real CollectionCardViews morphing out of their EXACT Bento Collage Slots to fill the screen!
        for spec in flyingCards {
            let cgCard: CGImage?
            if let existing = context.coordinator.cachedCardImages[spec.item.id] {
                cgCard = existing
            } else {
                let cardView = CollectionCardView(item: spec.item, fixedWidth: colWidth)
                    .frame(width: colWidth, alignment: .top)
                let rendered = snapshotImage(cardView)
                if let rendered {
                    context.coordinator.cachedCardImages[spec.item.id] = rendered
                }
                cgCard = rendered
            }
            guard let cgCard else { continue }

            let cardPtH = max(CGFloat(cgCard.height) / scale, spec.targetH)
            let cardLayer = CALayer()
            cardLayer.contents = cgCard
            cardLayer.contentsScale = scale
            cardLayer.anchorPoint = .zero
            cardLayer.bounds = CGRect(x: 0, y: 0, width: colWidth, height: cardPtH)
            cardLayer.zPosition = CGFloat(50 + max(0, 12 - spec.idx))

            // Staggered fan-out window (0.00..0.98) so cards gracefully unfold one by one
            let cardStart = CGFloat(min(spec.idx, 7)) * 0.036
            let cardEnd = min(0.99, cardStart + 0.74)

            if let slotRect = spec.slotFrameInStage {
                // Hero card directly from Bento collage slot 0, 1, or 2:
                // Exact 100% pixel match on Frame 0 via mask + crossfading collage thumbnail overlay!
                let restScale = max(slotRect.width / colWidth, 0.25)
                let startMaskH = max(slotRect.height / restScale, 20)
                let startCorner = spec.slotCornerRadius / restScale

                let maskLayer = CALayer()
                maskLayer.backgroundColor = UIColor.black.cgColor
                maskLayer.anchorPoint = .zero
                maskLayer.position = .zero
                maskLayer.bounds = CGRect(x: 0, y: 0, width: colWidth + 4, height: cardPtH + 4)
                maskLayer.cornerRadius = 14
                maskLayer.cornerCurve = .continuous
                cardLayer.mask = maskLayer

                // Crossfade overlay matching exact Bento collage crop at u=0 (prevents 1-frame snap on landscape/text cards)
                let thumbKey = "\(spec.item.id.uuidString)|\(Int(slotRect.width))x\(Int(slotRect.height))"
                let cgThumb: CGImage?
                if let cached = context.coordinator.cachedThumbImages[thumbKey] {
                    cgThumb = cached
                } else {
                    let thumbView = BentoCollageThumbnailView(
                        item: spec.item,
                        size: slotRect.size,
                        cornerRadius: spec.slotCornerRadius
                    )
                    let rendered = snapshotImage(thumbView)
                    if let rendered { context.coordinator.cachedThumbImages[thumbKey] = rendered }
                    cgThumb = rendered
                }
                var thumbLayer: CALayer? = nil
                if let cgThumb {
                    let ov = CALayer()
                    ov.contents = cgThumb
                    ov.contentsScale = scale
                    ov.anchorPoint = .zero
                    ov.position = .zero
                    ov.bounds = CGRect(x: 0, y: 0, width: colWidth, height: startMaskH)
                    ov.zPosition = 2
                    cardLayer.addSublayer(ov)
                    thumbLayer = ov
                }

                let p0x = slotRect.minX
                let p0y = slotRect.minY

                var posValues: [NSValue] = []
                var scaleValues: [NSNumber] = []
                var maskHValues: [NSNumber] = []
                var cornerValues: [NSNumber] = []
                var thumbAlphaValues: [NSNumber] = []
                posValues.reserveCapacity(steps + 1)
                scaleValues.reserveCapacity(steps + 1)
                maskHValues.reserveCapacity(steps + 1)
                cornerValues.reserveCapacity(steps + 1)
                thumbAlphaValues.reserveCapacity(steps + 1)

                for i in 0...steps {
                    let t = tSamples[i]
                    let activeScroll = scrollSnapshot * SlantedCabinetMetrics.smoothstep(0.75, 1.0, t)
                    let u = SlantedCabinetMetrics.smoothstep(cardStart, cardEnd, t)
                    let p1x = spec.p1x
                    let p1y = spec.isMeasured ? spec.p1y : (spec.p1y - activeScroll)

                    // Gentle weightless quadratic arc from collage slot to masonry grid cell
                    let cx = SlantedCabinetMetrics.lerp(p0x, p1x, 0.48) + (p1x - p0x) * 0.05
                    let cy = max(28, min(p0y, p1y) - 22)
                    let oneMinusU = 1 - u
                    let x = oneMinusU * oneMinusU * p0x + 2 * oneMinusU * u * cx + u * u * p1x
                    let y = oneMinusU * oneMinusU * p0y + 2 * oneMinusU * u * cy + u * u * p1y

                    let s = SlantedCabinetMetrics.lerp(restScale, 1.0, u)
                    let unclipU = SlantedCabinetMetrics.smoothstep(0.0, 0.72, u)
                    let maskH = SlantedCabinetMetrics.lerp(startMaskH, cardPtH + 4, unclipU)
                    let cornerR = SlantedCabinetMetrics.lerp(startCorner, 14.0, SlantedCabinetMetrics.smoothstep(0.0, 0.65, u))
                    let thumbAlpha = 1.0 - SlantedCabinetMetrics.smoothstep(0.04, 0.32, u)

                    posValues.append(NSValue(cgPoint: CGPoint(x: x, y: y)))
                    scaleValues.append(NSNumber(value: Double(s)))
                    maskHValues.append(NSNumber(value: Double(maskH)))
                    cornerValues.append(NSNumber(value: Double(cornerR)))
                    thumbAlphaValues.append(NSNumber(value: Double(thumbAlpha)))
                }

                cardLayer.position = posValues.last?.cgPointValue ?? .zero
                let finalS = CGFloat(scaleValues.last?.doubleValue ?? 1.0)
                cardLayer.transform = CATransform3DMakeScale(finalS, finalS, 1)
                maskLayer.bounds = CGRect(x: 0, y: 0, width: colWidth + 4, height: CGFloat(maskHValues.last?.doubleValue ?? Double(cardPtH + 4)))
                maskLayer.cornerRadius = CGFloat(cornerValues.last?.doubleValue ?? 14.0)

                cardLayer.add(makeKeyframe(keyPath: "position", values: posValues, keyTimes: keyTimes, duration: duration), forKey: "pos")
                cardLayer.add(makeKeyframe(keyPath: "transform.scale", values: scaleValues, keyTimes: keyTimes, duration: duration), forKey: "sc")
                maskLayer.add(makeKeyframe(keyPath: "bounds.size.height", values: maskHValues, keyTimes: keyTimes, duration: duration), forKey: "mh")
                maskLayer.add(makeKeyframe(keyPath: "cornerRadius", values: cornerValues, keyTimes: keyTimes, duration: duration), forKey: "cr")
                if let thumbLayer {
                    thumbLayer.opacity = thumbAlphaValues.last?.floatValue ?? 0
                    thumbLayer.add(makeKeyframe(keyPath: "opacity", values: thumbAlphaValues, keyTimes: keyTimes, duration: duration), forKey: "op")
                }
            } else {
                // Cards 3..7 (or Smart Pill cards): emerge smoothly from behind originRect and glide into full-screen grid
                let restScale: CGFloat = 0.44
                let p0x = originCenter.x - (colWidth * restScale) * 0.5
                let p0y = originCenter.y - (min(cardPtH, 160) * restScale) * 0.5

                var posValues: [NSValue] = []
                var scaleValues: [NSNumber] = []
                var alphaValues: [NSNumber] = []
                posValues.reserveCapacity(steps + 1)
                scaleValues.reserveCapacity(steps + 1)
                alphaValues.reserveCapacity(steps + 1)

                for i in 0...steps {
                    let t = tSamples[i]
                    let activeScroll = scrollSnapshot * SlantedCabinetMetrics.smoothstep(0.75, 1.0, t)
                    let u = SlantedCabinetMetrics.smoothstep(cardStart, cardEnd, t)
                    let p1x = spec.p1x
                    let p1y = spec.isMeasured ? spec.p1y : (spec.p1y - activeScroll)

                    let cx = SlantedCabinetMetrics.lerp(p0x, p1x, 0.50)
                    let cy = max(36, SlantedCabinetMetrics.lerp(p0y, p1y, 0.45) - 18)
                    let oneMinusU = 1 - u
                    let x = oneMinusU * oneMinusU * p0x + 2 * oneMinusU * u * cx + u * u * p1x
                    let y = oneMinusU * oneMinusU * p0y + 2 * oneMinusU * u * cy + u * u * p1y

                    let s = SlantedCabinetMetrics.lerp(restScale, 1.0, u)
                    let alpha = SlantedCabinetMetrics.smoothstep(0.0, 0.34, u)

                    posValues.append(NSValue(cgPoint: CGPoint(x: x, y: y)))
                    scaleValues.append(NSNumber(value: Double(s)))
                    alphaValues.append(NSNumber(value: Double(alpha)))
                }

                cardLayer.position = posValues.last?.cgPointValue ?? .zero
                let finalS = CGFloat(scaleValues.last?.doubleValue ?? 1.0)
                cardLayer.transform = CATransform3DMakeScale(finalS, finalS, 1)
                cardLayer.opacity = alphaValues.last?.floatValue ?? 1

                cardLayer.add(makeKeyframe(keyPath: "position", values: posValues, keyTimes: keyTimes, duration: duration), forKey: "pos")
                cardLayer.add(makeKeyframe(keyPath: "transform.scale", values: scaleValues, keyTimes: keyTimes, duration: duration), forKey: "sc")
                cardLayer.add(makeKeyframe(keyPath: "opacity", values: alphaValues, keyTimes: keyTimes, duration: duration), forKey: "op")
            }

            rootLayer.addSublayer(cardLayer)
        }

        CATransaction.commit()
    }
}

struct FolderUnfoldOverlayView: View {
    let session: OpenedFolderSession
    let cardZoomNamespace: Namespace.ID
    var onStageReady: (() -> Void)? = nil
    let onClose: () -> Void
    var onSelectTag: ((String) -> Void)? = nil

    @Environment(\.modelContext) private var modelContext
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale
    @Query(sort: \CollectionFolder.sortOrder) private var customFolders: [CollectionFolder]
    @Query(sort: \CollectedItem.createdAt, order: .reverse) private var allItems: [CollectedItem]

    @State private var orderStore = FolderOrderStore.shared
    @State private var stageRunID: UUID? = nil
    @State private var showBackdrop = false
    @State private var showFoldersHeader = true
    @State private var showDetailHeader = false
    @State private var showEmptyState = false
    @State private var isSettledOpen = false
    @State private var isClosing = false
    @State private var hasAppeared = false
    @State private var scrollOffset: CGFloat = 0
    @State private var closeScrollSnapshot: CGFloat = 0
    @State private var measuredCardFrames: [UUID: CGRect] = [:]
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
        session.entry.items(from: allItems)
            .filter { $0.matchesSearch(searchQuery) }
            .sorted { lhs, rhs in
                if lhs.isPinned != rhs.isPinned { return lhs.isPinned && !rhs.isPinned }
                return lhs.createdAt > rhs.createdAt
            }
    }

    private func globalToStage(_ rect: CGRect, containerFrame: CGRect) -> CGRect {
        CGRect(
            x: rect.minX - containerFrame.minX,
            y: rect.minY - containerFrame.minY,
            width: rect.width,
            height: rect.height
        )
    }

    private func buildSmartPillSnapshots(containerFrame: CGRect) -> [BentoSmartPillSnapshot] {
        var result: [BentoSmartPillSnapshot] = []
        let uncatID = FolderDirectoryItem.uncategorized.id
        if let rect = session.smartPillRects[uncatID] {
            let local = globalToStage(rect, containerFrame: containerFrame)
            if local.maxY >= -40 && local.minY <= containerFrame.height + 60 {
                result.append(
                    BentoSmartPillSnapshot(
                        id: uncatID,
                        iconName: "tray",
                        title: "未分类",
                        count: allItems.filter { $0.folderID == nil }.count,
                        frame: local,
                        isActive: session.entry == .uncategorized
                    )
                )
            }
        }
        let starID = FolderDirectoryItem.starred.id
        if let rect = session.smartPillRects[starID] {
            let local = globalToStage(rect, containerFrame: containerFrame)
            if local.maxY >= -40 && local.minY <= containerFrame.height + 60 {
                result.append(
                    BentoSmartPillSnapshot(
                        id: starID,
                        iconName: "star",
                        title: "星标",
                        count: allItems.filter { $0.isPinned }.count,
                        frame: local,
                        isActive: session.entry == .starred
                    )
                )
            }
        }
        return result
    }

    private func buildSiblingSnapshots(containerFrame: CGRect) -> [BentoSiblingSnapshot] {
        var result: [BentoSiblingSnapshot] = []
        for entry in session.entries where entry.id != session.entry.id {
            guard let globalRect = session.cardRects[entry.id] else { continue }
            let localRect = globalToStage(globalRect, containerFrame: containerFrame)
            guard localRect.maxY >= -40 && localRect.minY <= containerFrame.height + 80 else { continue }
            let rawItems = entry.items(from: allItems)
            let previews = Array(
                rawItems.sorted { lhs, rhs in
                    if lhs.isPinned != rhs.isPinned { return lhs.isPinned && !rhs.isPinned }
                    return lhs.createdAt > rhs.createdAt
                }.prefix(3)
            )
            result.append(
                BentoSiblingSnapshot(
                    id: entry.id,
                    title: entry.displayTitle,
                    previewItems: previews,
                    totalCount: rawItems.count,
                    frame: localRect
                )
            )
        }
        return result
    }

    private func buildFlyingCardSpecs(
        originRectInStage: CGRect,
        viewportHeight: CGFloat,
        colWidth: CGFloat,
        fallbackTargets: [UUID: CGRect]
    ) -> [BentoFlyingCardSpec] {
        let subset: [CollectedItem]
        if isClosing {
            let visible = folderItems.filter { item in
                guard let rect = measuredCardFrames[item.id] else { return false }
                return rect.maxY > -40 && rect.minY < viewportHeight + 60
            }
            subset = visible.isEmpty ? Array(folderItems.prefix(8)) : Array(visible.prefix(8))
        } else {
            subset = Array(folderItems.prefix(8))
        }

        // Exact collage slot rects inside the Bento card (for first 3 items when opening a Bento collection card)
        let topThreeIDs = Array(folderItems.prefix(3).map(\.id))
        let localSlots = session.entry.isSmart
            ? []
            : BentoGridMetrics.collageSlotRects(count: min(folderItems.count, 3), cardWidth: originRectInStage.width)

        return subset.enumerated().map { idx, item in
            let slotInfo: (rect: CGRect, cornerRadius: CGFloat)?
            if !session.entry.isSmart,
               let heroIdx = topThreeIDs.firstIndex(of: item.id),
               heroIdx < localSlots.count {
                let s = localSlots[heroIdx]
                let stageRect = CGRect(
                    x: originRectInStage.minX + s.rect.minX,
                    y: originRectInStage.minY + s.rect.minY,
                    width: s.rect.width,
                    height: s.rect.height
                )
                slotInfo = (stageRect, s.cornerRadius)
            } else {
                slotInfo = nil
            }

            if let measured = measuredCardFrames[item.id] {
                return BentoFlyingCardSpec(
                    item: item,
                    idx: idx,
                    slotFrameInStage: slotInfo?.rect,
                    slotCornerRadius: slotInfo?.cornerRadius ?? BentoGridMetrics.largeSlotCornerRadius,
                    p1x: measured.minX,
                    p1y: measured.minY,
                    targetH: measured.height,
                    isMeasured: true
                )
            } else if let fallback = fallbackTargets[item.id] {
                return BentoFlyingCardSpec(
                    item: item,
                    idx: idx,
                    slotFrameInStage: slotInfo?.rect,
                    slotCornerRadius: slotInfo?.cornerRadius ?? BentoGridMetrics.largeSlotCornerRadius,
                    p1x: fallback.minX,
                    p1y: fallback.minY,
                    targetH: fallback.height,
                    isMeasured: false
                )
            } else {
                return BentoFlyingCardSpec(
                    item: item,
                    idx: idx,
                    slotFrameInStage: slotInfo?.rect,
                    slotCornerRadius: slotInfo?.cornerRadius ?? BentoGridMetrics.largeSlotCornerRadius,
                    p1x: SlantedCabinetMetrics.horizontalPadding,
                    p1y: 62,
                    targetH: SlantedCabinetMetrics.estimatedCardHeight(for: item, colWidth: colWidth),
                    isMeasured: false
                )
            }
        }
    }

    var body: some View {
        GeometryReader { geo in
            let containerFrame = geo.frame(in: .global)
            let horizontalMargin = SlantedCabinetMetrics.horizontalPadding
            let colSpacing = SlantedCabinetMetrics.cardSpacing
            let colWidth = SlantedCabinetMetrics.masonryCardWidth(for: geo.size.width)
            let bentoCardWidth = BentoGridMetrics.cardWidth(for: geo.size.width)
            let gridTopPad: CGFloat = isSearchVisible ? 112 : 62
            let layout = computeColumns(items: folderItems, colWidth: colWidth, spacing: colSpacing, topPad: gridTopPad, horizontalMargin: horizontalMargin)
            let fallbackTargets = buildTargetFrames(items: folderItems, colWidth: colWidth, spacing: colSpacing, topPad: gridTopPad, horizontalMargin: horizontalMargin)
            let originInStage = globalToStage(session.originRect, containerFrame: containerFrame)

            ZStack(alignment: .topLeading) {
                LiquidHeaderBackdrop()
                    .opacity(showBackdrop ? 1.0 : 0.0)
                    .allowsHitTesting(false)
                    .zIndex(0)

                // Keep real ScrollView mounted behind transition stage so exact measuredCardFrames populate on Frame 0
                ScrollView {
                    if folderItems.isEmpty {
                        emptyFolderState
                            .opacity(showEmptyState ? 1.0 : 0.0)
                            .scaleEffect(showEmptyState ? 1.0 : 0.94)
                            .padding(.top, gridTopPad + 48)
                            .padding(.horizontal, 24)
                    } else {
                        HStack(alignment: .top, spacing: colSpacing) {
                            VStack(spacing: colSpacing) {
                                ForEach(layout.left) { slot in
                                    let zoomKey = "folder-\(slot.item.id.uuidString)"
                                    NavigationLink(value: ItemDetailRoute(itemID: slot.item.id, zoomSourceID: zoomKey)) {
                                        CollectionCardView(item: slot.item, fixedWidth: colWidth)
                                    }
                                    .buttonStyle(.plain)
                                    .matchedTransitionSource(id: zoomKey, in: cardZoomNamespace) { source in
                                        source.clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    }
                                    .contextMenu { cardContextMenu(for: slot.item) }
                                    .onGeometryChange(for: CGRect.self) { proxy in
                                        proxy.frame(in: .named("folderOverlaySpace"))
                                    } action: { rect in
                                        if rect.width > 10 && rect.height > 10 {
                                            measuredCardFrames[slot.item.id] = rect
                                        }
                                    }
                                }
                            }
                            .frame(width: colWidth)

                            VStack(spacing: colSpacing) {
                                ForEach(layout.right) { slot in
                                    let zoomKey = "folder-\(slot.item.id.uuidString)"
                                    NavigationLink(value: ItemDetailRoute(itemID: slot.item.id, zoomSourceID: zoomKey)) {
                                        CollectionCardView(item: slot.item, fixedWidth: colWidth)
                                    }
                                    .buttonStyle(.plain)
                                    .matchedTransitionSource(id: zoomKey, in: cardZoomNamespace) { source in
                                        source.clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    }
                                    .contextMenu { cardContextMenu(for: slot.item) }
                                    .onGeometryChange(for: CGRect.self) { proxy in
                                        proxy.frame(in: .named("folderOverlaySpace"))
                                    } action: { rect in
                                        if rect.width > 10 && rect.height > 10 {
                                            measuredCardFrames[slot.item.id] = rect
                                        }
                                    }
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
                .opacity((isSettledOpen && !isClosing) || (folderItems.isEmpty && showEmptyState) ? 1.0 : 0.001)
                .allowsHitTesting(isSettledOpen && !isClosing)
                .zIndex(50)

                if let activeRunID = stageRunID {
                    let smartPills = buildSmartPillSnapshots(containerFrame: containerFrame)
                    let siblingSnapshots = buildSiblingSnapshots(containerFrame: containerFrame)
                    let sectionHeaderStageRect = session.sectionHeaderRect.map { globalToStage($0, containerFrame: containerFrame) }
                    let newFolderStageRect = session.newFolderRect.map { globalToStage($0, containerFrame: containerFrame) }
                    let cardSpecs = buildFlyingCardSpecs(
                        originRectInStage: originInStage,
                        viewportHeight: geo.size.height,
                        colWidth: colWidth,
                        fallbackTargets: fallbackTargets
                    )

                    CoreAnimationBentoStage(
                        runID: activeRunID,
                        isOpening: !isClosing,
                        isSmartOrigin: session.entry.isSmart,
                        originRectInStage: originInStage,
                        activeTitle: folderTitle,
                        activeTotalCount: folderItems.count,
                        smartPills: smartPills,
                        sectionHeaderFrame: sectionHeaderStageRect,
                        siblings: siblingSnapshots,
                        newFolderFrame: newFolderStageRect,
                        flyingCards: cardSpecs,
                        bentoCardWidth: bentoCardWidth,
                        colWidth: colWidth,
                        containerSize: geo.size,
                        scrollSnapshot: isClosing ? closeScrollSnapshot : 0,
                        colorScheme: colorScheme,
                        displayScale: displayScale,
                        onFinished: {
                            if isClosing {
                                onClose()
                            } else {
                                isSettledOpen = true
                            }
                        }
                    )
                    .opacity((isSettledOpen && !isClosing) ? 0.0 : 1.0)
                    .allowsHitTesting(false)
                    .zIndex(60)
                }
            }
            .coordinateSpace(name: "folderOverlaySpace")
            .overlay(alignment: .top) {
                ZStack(alignment: .top) {
                    if stageRunID != nil {
                        ProgressiveBlurTopHeader {
                            foldersMirrorHeaderContent
                        }
                        .opacity(showFoldersHeader ? 1.0 : 0.0)
                        .allowsHitTesting(false)
                    }

                    ProgressiveBlurTopHeader {
                        VStack(spacing: 8) {
                            alignedTopBar

                            if isSearchVisible {
                                HStack(spacing: 8) {
                                    Image(systemName: "magnifyingglass")
                                        .foregroundStyle(.secondary)
                                    TextField("在此合集内搜索...", text: $searchQuery)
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
                    .opacity(showDetailHeader ? 1.0 : 0.0)
                    .allowsHitTesting(isSettledOpen && !isClosing)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if currentCustomFolder != nil && isSettledOpen && !isClosing {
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
            isSettledOpen = false
            showBackdrop = false
            showFoldersHeader = true
            showDetailHeader = false
            showEmptyState = false

            let isEmpty = folderItems.isEmpty
            DispatchQueue.main.async {
                onStageReady?()
                showBackdrop = true
                stageRunID = UUID()
                withAnimation(.easeOut(duration: 0.20)) {
                    showFoldersHeader = false
                }
                withAnimation(.easeOut(duration: 0.26).delay(isEmpty ? 0.16 : 0.28)) {
                    showDetailHeader = true
                }
                if isEmpty {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.86).delay(0.18)) {
                        showEmptyState = true
                    }
                }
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
            Button("仅删收藏夹（保留收藏内容）", role: .destructive) {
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
            Text("删除收藏夹不会删除里面的收藏条目，它们会回到「未分类」与主页列表。")
        }
    }

    private var foldersMirrorHeaderContent: some View {
        VStack(spacing: 8) {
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

                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(session.isSearchVisible ? SwissEditorialPalette.persimmon : Color.primary)
                        .frame(width: 40, height: 40)
                        .glassEffect(.regular, in: Circle())

                    Image(systemName: "ellipsis")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(.primary)
                        .frame(width: 40, height: 40)
                        .glassEffect(.regular, in: Circle())
                }
            }

            if session.isSearchVisible {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    Text(session.searchText.isEmpty ? "筛选来源或自定义收藏夹..." : session.searchText)
                        .font(.system(size: 14))
                        .foregroundStyle(session.searchText.isEmpty ? .tertiary : .primary)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .glassEffect(.regular, in: Capsule())
            }
        }
    }

    private func computeColumns(
        items: [CollectedItem],
        colWidth: CGFloat,
        spacing: CGFloat,
        topPad: CGFloat,
        horizontalMargin: CGFloat
    ) -> (left: [UnfoldCardSlot], right: [UnfoldCardSlot]) {
        var left: [UnfoldCardSlot] = []
        var right: [UnfoldCardSlot] = []
        var leftY: CGFloat = topPad
        var rightY: CGFloat = topPad

        for (idx, item) in items.enumerated() {
            let estH = SlantedCabinetMetrics.estimatedCardHeight(for: item, colWidth: colWidth)
            if leftY <= rightY {
                let rect = CGRect(x: horizontalMargin, y: leftY, width: colWidth, height: estH)
                left.append(UnfoldCardSlot(item: item, globalIndex: idx, frameInGrid: rect))
                leftY += estH + spacing
            } else {
                let rect = CGRect(x: horizontalMargin + colWidth + spacing, y: rightY, width: colWidth, height: estH)
                right.append(UnfoldCardSlot(item: item, globalIndex: idx, frameInGrid: rect))
                rightY += estH + spacing
            }
        }
        return (left, right)
    }

    private func buildTargetFrames(
        items: [CollectedItem],
        colWidth: CGFloat,
        spacing: CGFloat,
        topPad: CGFloat,
        horizontalMargin: CGFloat
    ) -> [UUID: CGRect] {
        var leftY: CGFloat = topPad
        var rightY: CGFloat = topPad
        var results: [UUID: CGRect] = [:]
        for item in items.prefix(12) {
            let estH = SlantedCabinetMetrics.estimatedCardHeight(for: item, colWidth: colWidth)
            if leftY <= rightY {
                results[item.id] = CGRect(x: horizontalMargin, y: leftY, width: colWidth, height: estH)
                leftY += estH + spacing
            } else {
                results[item.id] = CGRect(x: horizontalMargin + colWidth + spacing, y: rightY, width: colWidth, height: estH)
                rightY += estH + spacing
            }
        }
        return results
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
                            Label("删除收藏夹", systemImage: "trash")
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

    private func triggerClose() {
        guard !isClosing else { return }
        let isEmpty = folderItems.isEmpty
        closeScrollSnapshot = max(scrollOffset, 0)
        isClosing = true
        isSettledOpen = false
        stageRunID = UUID()
        UIImpactFeedbackGenerator(style: .light).impactOccurred()

        withAnimation(.easeOut(duration: 0.14)) {
            showEmptyState = false
        }
        withAnimation(.easeOut(duration: 0.16)) {
            showDetailHeader = false
        }
        withAnimation(.easeOut(duration: 0.22).delay(isEmpty ? 0.18 : 0.36)) {
            showFoldersHeader = true
        }
        withAnimation(.spring(response: 0.30, dampingFraction: 0.88)) {
            dragDismissX = 0
        }
    }

    private var emptyFolderState: some View {
        VStack(spacing: 14) {
            Image(systemName: session.entry == .starred ? "star" : "photo.on.rectangle.angled")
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
                    Label("收藏到当前收藏夹", systemImage: "plus.circle.fill")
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
        switch session.entry {
        case .starred:
            return "长按任意卡片选择「置顶/星标」后会自动汇总到这里。"
        case .uncategorized:
            return "所有内容都已经井井有条地归入收藏夹啦。"
        case .custom:
            return "点右下角「+」直接采集进此收藏夹，或从主页长按卡片移入。"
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
                Label("移出此收藏夹（回到未分类）", systemImage: "folder.badge.minus")
            }
        }

        let otherFolders = customFolders.filter { $0.id != currentCustomFolder?.id }
        if !otherFolders.isEmpty {
            Menu("移动到自定义收藏夹") {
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

    var body: some View {
        NavigationStack {
            Form {
                Section("实时预览") {
                    HStack {
                        Spacer()
                        BentoCollectionCardView(
                            title: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "未命名收藏夹" : name,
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
