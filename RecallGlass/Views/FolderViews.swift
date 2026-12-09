import SwiftUI
import SwiftData
import UIKit

enum HomeRoute: Hashable {
    case folderGallery
    case folderDetail(folderID: UUID, sourceID: String)
}

// MARK: - Single-Column Bauhaus Magazine Folder Wall

struct FolderGalleryView: View {
    let zoomNamespace: Namespace.ID
    var onSelectTag: ((String) -> Void)? = nil

    @Environment(\.modelContext) private var modelContext
    @Query(sort: \CollectionFolder.sortOrder) private var folders: [CollectionFolder]
    @Query(sort: \CollectedItem.createdAt, order: .reverse) private var allItems: [CollectedItem]

    @State private var pressedFolderID: UUID?
    @State private var dropTargetFolderID: UUID?
    @State private var showNewFolderSheet = false
    @State private var editingFolder: CollectionFolder?
    @State private var addToFolderTarget: CollectionFolder?

    var body: some View {
        ZStack {
            BauhausDotGridBackdrop()

            ScrollView {
                LazyVStack(spacing: 18) {
                    if folders.isEmpty {
                        emptyHintCard
                            .padding(.top, 18)
                    } else {
                        ForEach(Array(folders.enumerated()), id: \.element.id) { index, folder in
                            let folderItems = allItems.filter { $0.folderID == folder.id }
                            let sourceID = "gallery-\(folder.id.uuidString)"

                            NavigationLink(value: HomeRoute.folderDetail(folderID: folder.id, sourceID: sourceID)) {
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
                            .matchedTransitionSource(id: sourceID, in: zoomNamespace)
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
                .padding(.top, 6)
                .padding(.bottom, 42)
            }
        }
        .navigationTitle("全部收藏夹")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showNewFolderSheet = true
                } label: {
                    Image(systemName: "folder.badge.plus")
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

// MARK: - Dedicated Folder Detail View

struct FolderDetailView: View {
    let folderID: UUID
    var onSelectTag: ((String) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \CollectionFolder.sortOrder) private var folders: [CollectionFolder]
    @Query(sort: \CollectedItem.createdAt, order: .reverse) private var allItems: [CollectedItem]

    @State private var searchQuery = ""
    @State private var isSearchVisible = false
    @State private var showAddSheet = false
    @State private var showEditSheet = false
    @State private var showDeleteConfirm = false

    private var folderIndex: Int {
        folders.firstIndex(where: { $0.id == folderID }) ?? 0
    }

    private var folder: CollectionFolder? {
        folders.first(where: { $0.id == folderID })
    }

    private var theme: BauhausPocketTheme {
        let hex = folder?.colorHex ?? ""
        return BauhausPocketTheme.resolve(colorHex: hex, fallbackIndex: folderIndex)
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
        ZStack {
            LiquidHeaderBackdrop()

            VStack(spacing: 0) {
                if let folder {
                    folderMetaStrip(folder: folder)
                        .padding(.horizontal, 16)
                        .padding(.top, 6)
                        .padding(.bottom, 8)
                }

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
                    } else {
                        MasonryGrid(items: folderItems, spacing: 10, heightEstimate: { item in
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
                                cardContextMenu(for: item)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.top, 4)
                        .padding(.bottom, 110)
                    }
                }
                .scrollDismissesKeyboard(.interactively)
            }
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
            .zIndex(100)
        }
        .navigationTitle(folder?.name ?? "收藏夹")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    withAnimation(.spring(response: 0.28)) {
                        isSearchVisible.toggle()
                        if !isSearchVisible { searchQuery = "" }
                    }
                } label: {
                    Image(systemName: "magnifyingglass")
                }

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
                    dismiss()
                }
            }
        } message: {
            Text("删除文件夹不会删除里面的收藏条目，它们会回到「全部」列表。")
        }
    }

    private func folderMetaStrip(folder: CollectionFolder) -> some View {
        HStack(spacing: 10) {
            Text(String(format: "%02d", folderIndex + 1))
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(theme.primaryTextColor)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    LinearGradient(
                        colors: [theme.topColor, theme.bottomColor],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                )

            Text("\(folderItems.count) 条收藏")
                .font(.system(size: 13, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.secondary)

            Spacer()

            Button {
                showEditSheet = true
            } label: {
                HStack(spacing: 5) {
                    Circle()
                        .fill(theme.topColor)
                        .frame(width: 9, height: 9)
                    Text(theme.displayName)
                        .font(.system(size: 12, weight: .medium))
                }
                .foregroundStyle(.primary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .glassEffect(.regular.interactive(), in: Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    private var emptyFolderState: some View {
        VStack(spacing: 14) {
            Image(systemName: "folder")
                .font(.system(size: 40))
                .foregroundStyle(theme.topColor)
            Text("「\(folder?.name ?? "此文件夹")」还是空的")
                .font(.headline)
            Text("点右下角「+」直接采集进此档案袋，或长按首页卡片选择「移动到文件夹」。")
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
            Label("移出此文件夹", systemImage: "folder.badge.minus")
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
