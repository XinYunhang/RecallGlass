import SwiftUI
import SwiftData
import UIKit

enum HomeRoute: Hashable {
    case folderGallery
}

struct OpenedFolderSession: Identifiable, Equatable {
    let id = UUID()
    let folderID: UUID
    let originRect: CGRect
}

// MARK: - Single-Column Bauhaus Magazine Folder Wall (Custom Aligned Liquid Header)

struct FolderGalleryView: View {
    var onSelectTag: ((String) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \CollectionFolder.sortOrder) private var folders: [CollectionFolder]
    @Query(sort: \CollectedItem.createdAt, order: .reverse) private var allItems: [CollectedItem]

    @State private var folderFrames: [UUID: CGRect] = [:]
    @State private var openedFolder: OpenedFolderSession?
    @State private var pressedFolderID: UUID?
    @State private var dropTargetFolderID: UUID?
    @State private var showNewFolderSheet = false
    @State private var editingFolder: CollectionFolder?
    @State private var addToFolderTarget: CollectionFolder?

    var body: some View {
        ZStack {
            BauhausDotGridBackdrop()

            VStack(spacing: 0) {
                galleryTopBar
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
                    .padding(.bottom, 8)

                ScrollView {
                    LazyVStack(spacing: 18) {
                        if folders.isEmpty {
                            emptyHintCard
                                .padding(.top, 18)
                        } else {
                            ForEach(Array(folders.enumerated()), id: \.element.id) { index, folder in
                                let folderItems = allItems.filter { $0.folderID == folder.id }

                                Button {
                                    let rect = folderFrames[folder.id] ?? CGRect(x: 32, y: 180, width: 320, height: 176)
                                    openedFolder = OpenedFolderSession(folderID: folder.id, originRect: rect)
                                } label: {
                                    BauhausFolderCard(
                                        index: index,
                                        folder: folder,
                                        items: folderItems,
                                        style: .featured,
                                        isDropTargeted: dropTargetFolderID == folder.id,
                                        isPressed: pressedFolderID == folder.id
                                    )
                                    .scrollTransition(.interactive, axis: .vertical) { content, phase in
                                        content
                                            .scaleEffect(phase.isIdentity ? 1.0 : 0.965)
                                            .offset(y: phase.isIdentity ? -4 : 0)
                                    }
                                }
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
                                    withAnimation(.spring(response: 0.3, dampingFraction: 0.72)) {
                                        if targeted {
                                            dropTargetFolderID = folder.id
                                        } else if dropTargetFolderID == folder.id {
                                            dropTargetFolderID = nil
                                        }
                                    }
                                }
                                .contextMenu {
                                    folderContextMenu(for: folder, index: index)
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
                    .frame(maxWidth: 430)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 18)
                    .padding(.top, 4)
                    .padding(.bottom, 42)
                }
            }

            if let session = openedFolder {
                FolderSpillOverlayView(
                    folderID: session.folderID,
                    originRect: session.originRect,
                    onClose: { openedFolder = nil },
                    onSelectTag: onSelectTag
                )
                .zIndex(200)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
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
    }

    private var galleryTopBar: some View {
        GlassEffectContainer(spacing: 16) {
            HStack {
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

                Spacer()

                Text("全部收藏夹")
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                    .foregroundStyle(.primary)

                Spacer()

                Button {
                    showNewFolderSheet = true
                } label: {
                    Image(systemName: "folder.badge.plus")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.primary)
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
            Image(systemName: "archivebox")
                .font(.system(size: 36))
                .foregroundStyle(.secondary)
            Text("还没有私人档案袋")
                .font(.headline)
            Text("创建一个包豪斯档案袋，把抖音、小红书、GitHub 与笔记分类归档。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.vertical, 24)
        .padding(.horizontal, 16)
    }

    @ViewBuilder
    private func folderContextMenu(for folder: CollectionFolder, index: Int) -> some View {
        let currentTheme = BauhausPocketTheme.resolve(colorHex: folder.colorHex, fallbackIndex: index)
        Button {
            addToFolderTarget = folder
        } label: {
            Label("添加链接到此文件夹", systemImage: "plus.circle")
        }

        Button {
            editingFolder = folder
        } label: {
            Label("重命名与编辑", systemImage: "pencil")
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
            deleteFolder(folder)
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
        }
        return moved
    }

    private func deleteFolder(_ folder: CollectionFolder) {
        for item in allItems where item.folderID == folder.id {
            item.folderID = nil
        }
        modelContext.delete(folder)
        try? modelContext.save()
    }
}

// MARK: - Fullscreen Spill-Out Folder Overlay (120fps Cascade + Aligned Top Bar)

private struct IndexedFolderItem: Identifiable {
    let id: UUID
    let index: Int
    let item: CollectedItem
}

struct FolderSpillOverlayView: View {
    let folderID: UUID
    let originRect: CGRect
    let onClose: () -> Void
    var onSelectTag: ((String) -> Void)? = nil

    @Environment(\.modelContext) private var modelContext
    @Query(sort: \CollectionFolder.sortOrder) private var folders: [CollectionFolder]
    @Query(sort: \CollectedItem.createdAt, order: .reverse) private var allItems: [CollectedItem]

    @State private var hasSpilled = false
    @State private var isClosing = false
    @State private var pocketVisible = true
    @State private var pocketOpenPose = false
    @State private var searchQuery = ""
    @State private var isSearchVisible = false
    @State private var showAddSheet = false
    @State private var showEditSheet = false
    @State private var showDeleteConfirm = false
    @State private var dragDismissX: CGFloat = 0

    private var folderIndex: Int {
        folders.firstIndex(where: { $0.id == folderID }) ?? 0
    }

    private var folder: CollectionFolder? {
        folders.first(where: { $0.id == folderID })
    }

    private var theme: BauhausPocketTheme {
        BauhausPocketTheme.resolve(colorHex: folder?.colorHex ?? "", fallbackIndex: folderIndex)
    }

    private var folderItems: [CollectedItem] {
        allItems
            .filter { $0.folderID == folderID && $0.matchesSearch(searchQuery) }
            .sorted { lhs, rhs in
                if lhs.isPinned != rhs.isPinned { return lhs.isPinned && !rhs.isPinned }
                return lhs.createdAt > rhs.createdAt
            }
    }

    var body: some View {
        GeometryReader { geo in
            let containerFrame = geo.frame(in: .global)
            let screenSize = geo.size
            let pocketMouthGlobal = originRect.width > 10
                ? CGPoint(x: originRect.midX, y: originRect.minY + 42)
                : CGPoint(x: containerFrame.midX, y: containerFrame.minY + 210)

            ZStack {
                // Scheme A dot-grid backdrop with whisper-soft Bauhaus accent at top
                ZStack(alignment: .top) {
                    LiquidHeaderBackdrop()

                    LinearGradient(
                        colors: [theme.topColor.opacity(0.10), theme.topColor.opacity(0.02), .clear],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 200)
                    .ignoresSafeArea(edges: .top)
                }
                .opacity(hasSpilled ? 1 : 0)
                .animation(
                    isClosing ? .easeOut(duration: 0.22).delay(0.10) : .easeOut(duration: 0.22),
                    value: hasSpilled
                )

                // Hero Bauhaus pocket sitting at exact originRect during open & close
                if let folder, pocketVisible, originRect.width > 20 {
                    BauhausFolderCard(
                        index: folderIndex,
                        folder: folder,
                        items: allItems.filter { $0.folderID == folder.id },
                        style: .shelf,
                        isDropTargeted: false,
                        isPressed: pocketOpenPose
                    )
                    .frame(width: originRect.width, height: originRect.height)
                    .scaleEffect(pocketOpenPose ? 1.02 : 1.0)
                    .position(
                        x: originRect.midX - containerFrame.minX,
                        y: originRect.midY - containerFrame.minY
                    )
                    .allowsHitTesting(false)
                    .zIndex(isClosing ? 20 : 10)
                    .transition(.opacity)
                }

                VStack(spacing: 0) {
                    alignedTopBar
                        .padding(.horizontal, 16)
                        .padding(.top, 6)
                        .padding(.bottom, 10)
                        .opacity(hasSpilled ? 1 : 0)
                        .offset(y: hasSpilled ? 0 : -12)
                        .animation(.spring(response: 0.34, dampingFraction: 0.84), value: hasSpilled)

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
                        .padding(.horizontal, 16)
                        .padding(.bottom, 8)
                        .transition(.move(edge: .top).combined(with: .opacity))
                    }

                    ScrollView {
                        if folderItems.isEmpty {
                            emptyFolderState
                                .padding(.top, 56)
                                .padding(.horizontal, 24)
                                .opacity(hasSpilled ? 1 : 0)
                                .scaleEffect(hasSpilled ? 1 : 0.88)
                                .animation(.spring(response: 0.38, dampingFraction: 0.82), value: hasSpilled)
                        } else {
                            let indexedItems = folderItems.enumerated().map {
                                IndexedFolderItem(id: $0.element.id, index: $0.offset, item: $0.element)
                            }
                            MasonryGrid(items: indexedItems, spacing: 10, heightEstimate: { pair in
                                let cardWidth: CGFloat = max(140, (screenSize.width - 34) * 0.5)
                                let imageH = cardWidth / pair.item.coverAspectRatio
                                return imageH + 78
                            }) { pair in
                                SpillGridCard(
                                    index: pair.index,
                                    pocketMouthGlobal: pocketMouthGlobal,
                                    viewportHeight: screenSize.height,
                                    hasSpilled: hasSpilled,
                                    isClosing: isClosing
                                ) {
                                    NavigationLink(value: pair.item.id) {
                                        CollectionCardView(item: pair.item)
                                    }
                                    .buttonStyle(.plain)
                                    .contextMenu {
                                        cardContextMenu(for: pair.item)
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
                .zIndex(5)
            }
            .overlay(alignment: .bottomTrailing) {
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
                .padding(.bottom, 14)
                .opacity(hasSpilled ? 1 : 0)
                .scaleEffect(hasSpilled ? 1 : 0.7)
                .animation(.spring(response: 0.34, dampingFraction: 0.82), value: hasSpilled)
            }
            .offset(x: dragDismissX)
            .simultaneousGesture(
                DragGesture(minimumDistance: 18, coordinateSpace: .local)
                    .onChanged { val in
                        if val.startLocation.x < 34 && val.translation.width > 0 {
                            dragDismissX = val.translation.width * 0.8
                        }
                    }
                    .onEnded { val in
                        if val.startLocation.x < 34 && val.translation.width > 88 {
                            triggerClose()
                        } else {
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                                dragDismissX = 0
                            }
                        }
                    }
            )
        }
        .onAppear {
            isClosing = false
            pocketVisible = true
            pocketOpenPose = true
            Task {
                // Allow 1 layout pass so SpillGridCard captures true slotGlobalRect before spilling out
                try? await Task.sleep(nanoseconds: 35_000_000)
                hasSpilled = true
                try? await Task.sleep(nanoseconds: 260_000_000)
                if !isClosing {
                    withAnimation(.easeOut(duration: 0.18)) {
                        pocketVisible = false
                    }
                }
            }
        }
        .sheet(isPresented: $showAddSheet) {
            AddLinkSheet(inputText: "", selectedFolderID: folderID)
        }
        .sheet(isPresented: $showEditSheet) {
            if let folder {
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
        .alert("确认删除「\(folder?.name ?? "此文件夹")」？", isPresented: $showDeleteConfirm) {
            Button("取消", role: .cancel) {}
            Button("仅删文件夹（保留收藏内容）", role: .destructive) {
                if let folder {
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

    private var alignedTopBar: some View {
        GlassEffectContainer(spacing: 16) {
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

                Spacer(minLength: 4)

                HStack(spacing: 8) {
                    Text(String(format: "%02d", folderIndex + 1))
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
                        Text(folder?.name ?? "收藏夹")
                            .font(.system(size: 16, weight: .semibold, design: .rounded))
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

                HStack(spacing: 8) {
                    Button {
                        withAnimation(.spring(response: 0.28)) {
                            isSearchVisible.toggle()
                            if !isSearchVisible { searchQuery = "" }
                        }
                    } label: {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(.primary)
                            .frame(width: 40, height: 40)
                            .contentShape(Circle())
                            .glassEffect(
                                isSearchVisible ? .regular.tint(.cyan.opacity(0.35)).interactive() : .regular.interactive(),
                                in: Circle()
                            )
                    }
                    .buttonStyle(.plain)

                    if let folder {
                        Menu {
                            Button {
                                showEditSheet = true
                            } label: {
                                Label("重命名与配色", systemImage: "pencil")
                            }

                            Menu("切换包豪斯配色") {
                                ForEach(BauhausPocketTheme.allCases) { option in
                                    Button {
                                        folder.colorHex = option.storageHex
                                        try? modelContext.save()
                                    } label: {
                                        if option == theme {
                                            Label(option.displayName, systemImage: "checkmark")
                                        } else {
                                            Text(option.displayName)
                                        }
                                    }
                                }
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
    }

    private func triggerClose() {
        guard !isClosing else { return }
        isClosing = true
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation(.easeIn(duration: 0.10)) {
            pocketVisible = true
            pocketOpenPose = true
        }
        hasSpilled = false
        withAnimation(.spring(response: 0.30, dampingFraction: 0.88)) {
            dragDismissX = 0
        }
        Task {
            try? await Task.sleep(nanoseconds: 220_000_000)
            withAnimation(.spring(response: 0.24, dampingFraction: 0.78)) {
                pocketOpenPose = false
            }
            try? await Task.sleep(nanoseconds: 140_000_000)
            onClose()
        }
    }

    private struct SpillGridCard<Content: View>: View {
        let index: Int
        let pocketMouthGlobal: CGPoint
        let viewportHeight: CGFloat
        let hasSpilled: Bool
        let isClosing: Bool
        @ViewBuilder let content: () -> Content

        @State private var slotGlobalRect: CGRect = .zero

        var body: some View {
            let hasMeasured = slotGlobalRect.width > 10
            let inRange = hasMeasured && slotGlobalRect.maxY > -120 && slotGlobalRect.minY < viewportHeight + 160
            let dx = inRange ? (pocketMouthGlobal.x - slotGlobalRect.midX) : 0
            let dy = inRange ? (pocketMouthGlobal.y - slotGlobalRect.midY) : 0
            let fanAngle: Double = (hasSpilled || !inRange) ? 0 : (index.isMultiple(of: 2) ? -4.5 : 4.5)
            let openDelay = Double(min(index, 10)) * 0.026
            let closeDelay = Double(min(index, 8)) * 0.012

            content()
                .offset(x: hasSpilled ? 0 : dx, y: hasSpilled ? 0 : dy)
                .scaleEffect(hasSpilled ? 1.0 : (inRange ? 0.22 : 0.86))
                .rotationEffect(.degrees(fanAngle))
                .opacity(hasSpilled ? 1.0 : 0.0)
                .animation(
                    isClosing
                        ? .spring(response: 0.34, dampingFraction: 0.88).delay(closeDelay)
                        : .spring(response: 0.46, dampingFraction: 0.84).delay(openDelay),
                    value: hasSpilled
                )
                .background {
                    Color.clear
                        .allowsHitTesting(false)
                        .onGeometryChange(for: CGRect.self) { proxy in
                            proxy.frame(in: .global)
                        } action: { rect in
                            slotGlobalRect = rect
                        }
                }
        }
    }

    private var emptyFolderState: some View {
        VStack(spacing: 14) {
            Image(systemName: "folder")
                .font(.system(size: 40))
                .foregroundStyle(theme.topColor)
            Text("「\(folder?.name ?? "此文件夹")」还是空的")
                .font(.headline)
            Text("点右下角「+」直接采集进此档案袋，或从主页把卡片拖放进来。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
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

        Button {
            item.folderID = nil
            try? modelContext.save()
        } label: {
            Label("移出此文件夹（回到主页）", systemImage: "folder.badge.minus")
        }

        let otherFolders = folders.filter { $0.id != folderID }
        if !otherFolders.isEmpty {
            Menu("移动到其他文件夹") {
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

// MARK: - Folder Create / Edit Sheet with Live Bauhaus Preview

struct FolderEditorSheet: View {
    enum Mode {
        case create(defaultIndex: Int)
        case edit

        var title: String {
            switch self {
            case .create: return "新建包豪斯收藏夹"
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
                    VStack {
                        let previewFolder = CollectionFolder(
                            name: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "未命名档案袋" : name,
                            iconName: "folder.fill",
                            colorHex: selectedTheme.storageHex,
                            sortOrder: previewIndex
                        )
                        BauhausFolderCard(
                            index: previewIndex,
                            folder: previewFolder,
                            items: [],
                            style: .shelf
                        )
                        .frame(maxWidth: 260)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .listRowBackground(Color.clear)
                }

                Section("名称") {
                    TextField("如：AI 灵感 / 设计参考 / 穿搭", text: $name)
                }

                Section("包豪斯四色档案袋") {
                    ForEach(BauhausPocketTheme.allCases) { theme in
                        Button {
                            selectedTheme = theme
                        } label: {
                            HStack(spacing: 12) {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(
                                        LinearGradient(
                                            colors: [theme.topColor, theme.bottomColor],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                                    .frame(width: 28, height: 22)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .stroke(.primary.opacity(0.12), lineWidth: 0.5)
                                    )

                                Text(theme.displayName)
                                    .foregroundStyle(.primary)

                                Spacer()

                                if selectedTheme == theme {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(Color.accentColor)
                                }
                            }
                        }
                    }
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
