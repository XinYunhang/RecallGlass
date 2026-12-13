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
    var entries: [FolderDirectoryItem] = []
    var activeIndex: Int = 0
    var stackOriginGlobalY: CGFloat? = nil
    var tierMinYs: [String: CGFloat] = [:]
    var isSearchVisible: Bool = false
    var searchText: String = ""
}

// MARK: - v2.3.2 Slanted Tapered Cabinet Folders View

struct FoldersTabView: View {
    var isOverlayActive: Bool = false
    var onOpenFolder: (OpenedFolderSession) -> Void

    @Environment(\.modelContext) private var modelContext
    @Query(sort: \CollectionFolder.sortOrder) private var customFolders: [CollectionFolder]
    @Query(sort: \CollectedItem.createdAt, order: .reverse) private var allItems: [CollectedItem]

    @State private var orderStore = FolderOrderStore.shared
    @State private var folderFrames: [String: CGRect] = [:]
    @State private var stackOriginGlobalY: CGFloat? = nil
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
        GeometryReader { geo in
            let tierWidth = max(geo.size.width - SlantedCabinetMetrics.horizontalPadding * 2, 260)
            let stackHeight: CGFloat = entries.isEmpty
                ? 0
                : CGFloat(entries.count - 1) * SlantedCabinetMetrics.tierStep + SlantedCabinetMetrics.tierHeight

            ScrollView {
                VStack(spacing: 18) {
                    if entries.isEmpty {
                        emptyHintCard
                            .padding(.top, 24)
                    } else {
                        ZStack(alignment: .top) {
                            ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                                let entryItems = entry.items(from: allItems)
                                let theme = orderStore.theme(for: entry, fallbackIndex: index)
                                let isDropHit = dropTargetEntryID == entry.id

                                Button {
                                    let baseY = stackOriginGlobalY ?? ((folderFrames[entry.id]?.minY).map { $0 - CGFloat(index) * SlantedCabinetMetrics.tierStep } ?? 120)
                                    var computedMinYs: [String: CGFloat] = [:]
                                    for (i, item) in entries.enumerated() {
                                        computedMinYs[item.id] = baseY + CGFloat(i) * SlantedCabinetMetrics.tierStep
                                    }
                                    let rect = CGRect(
                                        x: SlantedCabinetMetrics.horizontalPadding,
                                        y: baseY + CGFloat(index) * SlantedCabinetMetrics.tierStep,
                                        width: tierWidth,
                                        height: SlantedCabinetMetrics.tierHeight
                                    )
                                    onOpenFolder(
                                        OpenedFolderSession(
                                            entry: entry,
                                            themeIndex: index,
                                            originRect: rect,
                                            entries: entries,
                                            activeIndex: index,
                                            stackOriginGlobalY: baseY,
                                            tierMinYs: computedMinYs,
                                            isSearchVisible: isSearchVisible,
                                            searchText: searchText
                                        )
                                    )
                                } label: {
                                    SlantedCabinetFolderTierView(
                                        index: index,
                                        title: entry.displayTitle,
                                        theme: theme,
                                        items: entryItems,
                                        tierWidth: tierWidth
                                    )
                                    .scaleEffect(isDropHit ? 1.02 : 1.0)
                                }
                                .buttonStyle(.plain)
                                .padding(.top, CGFloat(index) * SlantedCabinetMetrics.tierStep)
                                .zIndex(Double(index))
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
                        .frame(width: tierWidth, height: stackHeight, alignment: .top)
                        .onGeometryChange(for: CGFloat.self) { proxy in
                            proxy.frame(in: .global).minY
                        } action: { minY in
                            stackOriginGlobalY = minY
                        }
                    }

                    Button {
                        showNewFolderSheet = true
                    } label: {
                        BauhausNewFolderCard(compact: true)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, SlantedCabinetMetrics.horizontalPadding)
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

// MARK: - 120fps Pre-Cached Metal Bézier Transition Overlay (v2.3.3)

private struct UnfoldCardSlot: Identifiable {
    let item: CollectedItem
    let globalIndex: Int
    let frameInGrid: CGRect
    var id: UUID { item.id }
}

private struct NeighborTierSnapshot: Identifiable {
    let id: String
    let index: Int
    let title: String
    let theme: BauhausPocketTheme
    let previewItems: [CollectedItem]
    let totalCount: Int
    let restTop: CGFloat
}

private struct FlyingCardSpec: Identifiable {
    let item: CollectedItem
    let idx: Int
    let restX: CGFloat
    let restYLocal: CGFloat
    let restScale: CGFloat
    let p1x: CGFloat
    let p1y: CGFloat
    let targetH: CGFloat
    let isMeasured: Bool
    var id: UUID { item.id }
}

private struct CabinetTransitionCanvas: View, Animatable {
    var progress: CGFloat
    let neighbors: [NeighborTierSnapshot]
    let activeIndex: Int
    let activeRestTop: CGFloat
    let newFolderRestTop: CGFloat
    let totalEntriesCount: Int
    let theme: BauhausPocketTheme
    let folderTitle: String
    let totalFolderItemCount: Int
    let flyingCards: [FlyingCardSpec]
    let colWidth: CGFloat
    let tierWidth: CGFloat
    let containerSize: CGSize
    let scrollSnapshot: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    private struct CardPose {
        let x: CGFloat
        let y: CGFloat
        let scale: CGFloat
        let zIndex: Double
        let blur: CGFloat
        let isAboveLip: Bool
        let clipHeight: CGFloat
    }

    private func computeCardPose(
        spec: FlyingCardSpec,
        t: CGFloat,
        pocketY: CGFloat,
        activeScroll: CGFloat
    ) -> CardPose {
        let staggerNorm: CGFloat = 0.036
        let delay = CGFloat(min(spec.idx, 6)) * staggerNorm
        let u = SlantedCabinetMetrics.smoothstep(delay, min(0.98, delay + 0.76), t)

        let p1x = spec.p1x
        let p1y = spec.isMeasured ? spec.p1y : (spec.p1y - activeScroll)
        let targetH = spec.targetH

        let uClear = SlantedCabinetMetrics.uClear
        let denom = 2 * uClear * (1 - uClear)
        let s = SlantedCabinetMetrics.lerp(spec.restScale, 1.0, u)
        let sClear = SlantedCabinetMetrics.lerp(spec.restScale, 1.0, uClear)

        let p0x = spec.restX
        let p0y = pocketY + spec.restYLocal
        let mx = SlantedCabinetMetrics.lerp(spec.restX, p1x, 0.38)
        let effectiveH = min(targetH, 230)
        let rawMy = (pocketY + SlantedCabinetMetrics.lipTop) - effectiveH * sClear - 18
        let my = max(76, rawMy)

        let w0 = (1 - uClear) * (1 - uClear)
        let w2 = uClear * uClear
        let cx = (mx - w0 * p0x - w2 * p1x) / denom
        let cy = (my - w0 * p0y - w2 * p1y) / denom

        let oneMinusU = 1 - u
        let x = oneMinusU * oneMinusU * p0x + 2 * oneMinusU * u * cx + u * u * p1x
        let y = oneMinusU * oneMinusU * p0y + 2 * oneMinusU * u * cy + u * u * p1y

        let isAboveLip = u >= uClear
        let cardZ = isAboveLip ? Double(20 + max(0, 12 - spec.idx)) : Double(2 + max(0, 12 - spec.idx))
        let cardBlur = (t > 0.002 && t < 0.998) ? SlantedCabinetMetrics.bellSpeed(u) * 0.75 : 0
        let visibleBottomY = pocketY + SlantedCabinetMetrics.pocketBottom
        let clipH = max(1, (visibleBottomY - y) / max(s, 0.01))

        return CardPose(
            x: x,
            y: y,
            scale: s,
            zIndex: cardZ,
            blur: cardBlur,
            isAboveLip: isAboveLip,
            clipHeight: clipH
        )
    }

    var body: some View {
        let t = SlantedCabinetMetrics.clamp(progress, 0, 1)
        let u1 = SlantedCabinetMetrics.smoothstep(0.0, 0.42, t)

        let launchY = SlantedCabinetMetrics.clamp(activeRestTop + 36, activeRestTop, containerSize.height * 0.34)
        let liftU = SlantedCabinetMetrics.smoothstep(0.0, 0.28, t)
        let dropU = SlantedCabinetMetrics.smoothstep(0.42, 0.82, t)
        let pocketY = SlantedCabinetMetrics.lerp(activeRestTop, launchY, liftU) + dropU * (containerSize.height + 90 - launchY)
        let pocketAlpha = Double(1.0 - SlantedCabinetMetrics.smoothstep(0.66, 0.84, t))

        let activeScroll = scrollSnapshot * SlantedCabinetMetrics.smoothstep(0.75, 1.0, t)
        let activeZ: Double = t >= 0.28 ? 70.0 : Double(15 + activeIndex)

        let newFolderDy = (containerSize.height - newFolderRestTop + 60) * u1
        let newFolderAlpha = Double(1.0 - SlantedCabinetMetrics.smoothstep(0.0, 0.30, t))

        ZStack(alignment: .topLeading) {
            // 1. Pre-cached neighbor tiers (pure GPU transform, zero per-frame filter/sort/blur)
            ForEach(neighbors) { neighbor in
                let dy = neighbor.index < activeIndex
                    ? -(neighbor.restTop + 200) * u1
                    : (containerSize.height - neighbor.restTop + 60) * u1

                SlantedCabinetFolderTierView(
                    index: neighbor.index,
                    title: neighbor.title,
                    theme: neighbor.theme,
                    items: neighbor.previewItems,
                    tierWidth: tierWidth,
                    totalCountOverride: neighbor.totalCount,
                    preSortedPreviews: neighbor.previewItems
                )
                .padding(14)
                .drawingGroup()
                .padding(-14)
                .offset(x: SlantedCabinetMetrics.horizontalPadding, y: neighbor.restTop + dy)
                .opacity(1.0 - Double(u1) * 0.25)
                .zIndex(Double(15 + neighbor.index))
            }

            // 1b. Mirrored bottom New Folder dashed card
            if newFolderAlpha > 0.01 && newFolderRestTop < containerSize.height + 40 {
                BauhausNewFolderCard(compact: true)
                    .frame(width: tierWidth)
                    .drawingGroup()
                    .offset(x: SlantedCabinetMetrics.horizontalPadding, y: newFolderRestTop + newFolderDy)
                    .opacity(newFolderAlpha)
                    .zIndex(Double(15 + totalEntriesCount))
            }

            // 2. Active folder isolated stacking context (pre-rasterized Metal textures)
            ZStack(alignment: .topLeading) {
                if pocketAlpha > 0.01 {
                    SlantedCabinetBackplateView(
                        tabPos: activeIndex % 5,
                        title: folderTitle,
                        itemCount: totalFolderItemCount,
                        theme: theme,
                        tierWidth: tierWidth
                    )
                    .padding(14)
                    .drawingGroup()
                    .padding(-14)
                    .offset(x: SlantedCabinetMetrics.horizontalPadding, y: pocketY)
                    .opacity(pocketAlpha)
                    .zIndex(1)
                }

                ForEach(flyingCards) { spec in
                    let pose = computeCardPose(
                        spec: spec,
                        t: t,
                        pocketY: pocketY,
                        activeScroll: activeScroll
                    )
                    let maxCardH = spec.targetH + 40
                    let scissorH = pose.isAboveLip ? maxCardH : min(maxCardH, pose.clipHeight)

                    CollectionCardView(item: spec.item)
                        .frame(width: colWidth, alignment: .top)
                        .drawingGroup()
                        .frame(width: colWidth, height: scissorH, alignment: .top)
                        .clipped()
                        .scaleEffect(pose.scale, anchor: .topLeading)
                        .blur(radius: pose.blur > 0.08 ? pose.blur : 0)
                        .offset(x: pose.x, y: pose.y)
                        .zIndex(pose.zIndex)
                }

                if pocketAlpha > 0.01 {
                    SlantedCabinetFrontLipView(theme: theme, tierWidth: tierWidth)
                        .padding(14)
                        .drawingGroup()
                        .padding(-14)
                        .offset(x: SlantedCabinetMetrics.horizontalPadding, y: pocketY + SlantedCabinetMetrics.lipTop)
                        .opacity(pocketAlpha)
                        .zIndex(14)
                }
            }
            .zIndex(activeZ)
        }
        .frame(width: containerSize.width, height: containerSize.height, alignment: .topLeading)
        .allowsHitTesting(false)
    }
}

struct FolderUnfoldOverlayView: View {
    let session: OpenedFolderSession
    let onClose: () -> Void
    var onSelectTag: ((String) -> Void)? = nil

    @Environment(\.modelContext) private var modelContext
    @Query(sort: \CollectionFolder.sortOrder) private var customFolders: [CollectionFolder]
    @Query(sort: \CollectedItem.createdAt, order: .reverse) private var allItems: [CollectedItem]

    @State private var orderStore = FolderOrderStore.shared
    @State private var transitionProgress: CGFloat = 0
    @State private var showBackdrop = false
    @State private var showFoldersHeader = true
    @State private var showDetailHeader = false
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

    private var effectiveEntries: [FolderDirectoryItem] {
        session.entries.isEmpty ? [session.entry] : session.entries
    }

    private var effectiveActiveIndex: Int {
        min(max(session.activeIndex, 0), max(effectiveEntries.count - 1, 0))
    }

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

    private func tierRestLocalY(for idx: Int, entryID: String, containerMinY: CGFloat) -> CGFloat {
        if let stackY = session.stackOriginGlobalY {
            return (stackY + CGFloat(idx) * SlantedCabinetMetrics.tierStep) - containerMinY
        }
        if let mappedY = session.tierMinYs[entryID] {
            return mappedY - containerMinY
        }
        return (session.originRect.minY + CGFloat(idx - effectiveActiveIndex) * SlantedCabinetMetrics.tierStep) - containerMinY
    }

    private func buildNeighborSnapshots(containerSize: CGSize, containerMinY: CGFloat) -> [NeighborTierSnapshot] {
        var result: [NeighborTierSnapshot] = []
        for (idx, entry) in effectiveEntries.enumerated() where idx != effectiveActiveIndex {
            let restTop = tierRestLocalY(for: idx, entryID: entry.id, containerMinY: containerMinY)
            guard restTop + SlantedCabinetMetrics.tierHeight >= -40 && restTop <= containerSize.height + 100 else {
                continue
            }
            let rawItems = entry.items(from: allItems)
            let sortedPreviews = Array(
                rawItems.sorted { lhs, rhs in
                    if lhs.isPinned != rhs.isPinned { return lhs.isPinned && !rhs.isPinned }
                    return lhs.createdAt > rhs.createdAt
                }.prefix(3)
            )
            result.append(
                NeighborTierSnapshot(
                    id: entry.id,
                    index: idx,
                    title: entry.displayTitle,
                    theme: orderStore.theme(for: entry, fallbackIndex: idx),
                    previewItems: sortedPreviews,
                    totalCount: rawItems.count,
                    restTop: restTop
                )
            )
        }
        return result
    }

    private func buildFlyingCardSpecs(
        viewportHeight: CGFloat,
        tierWidth: CGFloat,
        colWidth: CGFloat,
        fallbackTargets: [UUID: CGRect]
    ) -> [FlyingCardSpec] {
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

        return subset.enumerated().map { idx, item in
            let slot = SlantedCabinetMetrics.restSlot(
                index: idx,
                visibleCount: subset.count,
                tierWidth: tierWidth,
                colWidth: colWidth
            )
            let restX = SlantedCabinetMetrics.horizontalPadding + slot.xLocal
            if let measured = measuredCardFrames[item.id] {
                return FlyingCardSpec(
                    item: item,
                    idx: idx,
                    restX: restX,
                    restYLocal: slot.yLocal,
                    restScale: slot.scale,
                    p1x: measured.minX,
                    p1y: measured.minY,
                    targetH: measured.height,
                    isMeasured: true
                )
            } else if let fallback = fallbackTargets[item.id] {
                return FlyingCardSpec(
                    item: item,
                    idx: idx,
                    restX: restX,
                    restYLocal: slot.yLocal,
                    restScale: slot.scale,
                    p1x: fallback.minX,
                    p1y: fallback.minY,
                    targetH: fallback.height,
                    isMeasured: false
                )
            } else {
                return FlyingCardSpec(
                    item: item,
                    idx: idx,
                    restX: restX,
                    restYLocal: slot.yLocal,
                    restScale: slot.scale,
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
            let tierWidth = max(geo.size.width - horizontalMargin * 2, 260)
            let colWidth = SlantedCabinetMetrics.masonryCardWidth(for: geo.size.width)
            let gridTopPad: CGFloat = isSearchVisible ? 112 : 62
            let layout = computeColumns(items: folderItems, colWidth: colWidth, spacing: colSpacing, topPad: gridTopPad, horizontalMargin: horizontalMargin)
            let fallbackTargets = buildTargetFrames(items: folderItems, colWidth: colWidth, spacing: colSpacing, topPad: gridTopPad, horizontalMargin: horizontalMargin)

            let activeRestTop = tierRestLocalY(
                for: effectiveActiveIndex,
                entryID: effectiveEntries[effectiveActiveIndex].id,
                containerMinY: containerFrame.minY
            )
            let firstRestTop = effectiveEntries.isEmpty
                ? activeRestTop
                : tierRestLocalY(for: 0, entryID: effectiveEntries[0].id, containerMinY: containerFrame.minY)
            let stackHeight = effectiveEntries.isEmpty
                ? 0
                : CGFloat(effectiveEntries.count - 1) * SlantedCabinetMetrics.tierStep + SlantedCabinetMetrics.tierHeight
            let newFolderRestTop = firstRestTop + stackHeight + 18

            ZStack(alignment: .topLeading) {
                // CoreAnimation-driven backdrop (outside Animatable for 0 CPU cost per frame)
                LiquidHeaderBackdrop()
                    .opacity(showBackdrop ? 1.0 : 0.0)
                    .allowsHitTesting(false)
                    .zIndex(0)

                // Keep real ScrollView mounted behind transition canvas so exact measuredCardFrames are live from frame 0
                ScrollView {
                    if folderItems.isEmpty {
                        emptyFolderState
                            .padding(.top, gridTopPad + 48)
                            .padding(.horizontal, 24)
                    } else {
                        HStack(alignment: .top, spacing: colSpacing) {
                            VStack(spacing: colSpacing) {
                                ForEach(layout.left) { slot in
                                    NavigationLink(value: slot.item.id) {
                                        CollectionCardView(item: slot.item)
                                    }
                                    .buttonStyle(.plain)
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
                                    NavigationLink(value: slot.item.id) {
                                        CollectionCardView(item: slot.item)
                                    }
                                    .buttonStyle(.plain)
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
                .opacity(isSettledOpen && !isClosing ? 1.0 : 0.001)
                .allowsHitTesting(isSettledOpen && !isClosing)
                .zIndex(50)

                if !(isSettledOpen && !isClosing) {
                    let neighborSnapshots = buildNeighborSnapshots(containerSize: geo.size, containerMinY: containerFrame.minY)
                    let cardSpecs = buildFlyingCardSpecs(
                        viewportHeight: geo.size.height,
                        tierWidth: tierWidth,
                        colWidth: colWidth,
                        fallbackTargets: fallbackTargets
                    )

                    CabinetTransitionCanvas(
                        progress: transitionProgress,
                        neighbors: neighborSnapshots,
                        activeIndex: effectiveActiveIndex,
                        activeRestTop: activeRestTop,
                        newFolderRestTop: newFolderRestTop,
                        totalEntriesCount: effectiveEntries.count,
                        theme: theme,
                        folderTitle: folderTitle,
                        totalFolderItemCount: folderItems.count,
                        flyingCards: cardSpecs,
                        colWidth: colWidth,
                        tierWidth: tierWidth,
                        containerSize: geo.size,
                        scrollSnapshot: isClosing ? closeScrollSnapshot : 0
                    )
                    .zIndex(60)
                }
            }
            .coordinateSpace(name: "folderOverlaySpace")
            .overlay(alignment: .top) {
                ZStack(alignment: .top) {
                    // Sequential CoreAnimation fade: folders header exits BEFORE detail header enters (zero overlap, 0 Animatable cost)
                    ProgressiveBlurTopHeader {
                        foldersMirrorHeaderContent
                    }
                    .opacity(showFoldersHeader ? 1.0 : 0.0)
                    .allowsHitTesting(false)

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
            transitionProgress = 0
            showBackdrop = false
            showFoldersHeader = true
            showDetailHeader = false

            DispatchQueue.main.async {
                withAnimation(.easeOut(duration: 0.24)) {
                    showBackdrop = true
                }
                withAnimation(.easeOut(duration: 0.16)) {
                    showFoldersHeader = false
                }
                withAnimation(.easeOut(duration: 0.24).delay(0.22)) {
                    showDetailHeader = true
                }
                withAnimation(.spring(response: 0.78, dampingFraction: 0.88)) {
                    transitionProgress = 1.0
                } completion: {
                    if !isClosing {
                        isSettledOpen = true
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

    private var foldersMirrorHeaderContent: some View {
        VStack(spacing: 8) {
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

                    Image(systemName: "plus")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 40, height: 40)
                        .glassEffect(.regular, in: Circle())

                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(session.isSearchVisible ? SwissEditorialPalette.persimmon : Color.primary)
                        .frame(width: 40, height: 40)
                        .glassEffect(.regular, in: Circle())
                }
            }

            if session.isSearchVisible {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    Text(session.searchText.isEmpty ? "筛选来源或自定义文件夹..." : session.searchText)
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

                HStack(spacing: 9) {
                    Circle()
                        .fill(theme.topColor)
                        .frame(width: 9, height: 9)

                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(folderTitle)
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text("共\(folderItems.count)条")
                            .font(.system(size: 11, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 14)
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
        closeScrollSnapshot = max(scrollOffset, 0)
        transitionProgress = 1.0
        isClosing = true
        isSettledOpen = false
        UIImpactFeedbackGenerator(style: .light).impactOccurred()

        DispatchQueue.main.async {
            withAnimation(.easeOut(duration: 0.16)) {
                showDetailHeader = false
            }
            withAnimation(.easeOut(duration: 0.22).delay(0.32)) {
                showFoldersHeader = true
            }
            withAnimation(.easeIn(duration: 0.22).delay(0.42)) {
                showBackdrop = false
            }
            withAnimation(.spring(response: 0.74, dampingFraction: 0.90)) {
                transitionProgress = 0.0
                dragDismissX = 0
            } completion: {
                onClose()
            }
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
                    SlantedCabinetFolderTierView(
                        index: previewIndex,
                        title: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "未命名文件夹" : name,
                        theme: selectedTheme,
                        items: [],
                        tierWidth: 320
                    )
                    .frame(maxWidth: .infinity)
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
