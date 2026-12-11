import SwiftUI
import SwiftData

enum FeedFilter: Equatable, Hashable {
    case all
    case favorites
    case platform(SourcePlatform)
    case folder(UUID)
    case tag(String)
}

struct CollectionsDrawerView: View {
    @Binding var activeFilter: FeedFilter
    let allItems: [CollectedItem]
    var onOpenFolder: ((UUID) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \CollectionFolder.sortOrder) private var folders: [CollectionFolder]

    @State private var showNewFolderAlert = false
    @State private var newFolderName = ""

    var body: some View {
        NavigationStack {
            List {
                Section("视图") {
                    filterRow(title: "全部收藏", icon: "sparkles.rectangle.stack", count: allItems.count, filter: .all)
                    filterRow(
                        title: "置顶收藏",
                        icon: "pin.fill",
                        count: allItems.filter { $0.isPinned }.count,
                        filter: .favorites
                    )
                }

                Section("来源平台") {
                    ForEach(SourcePlatform.allCases, id: \.self) { p in
                        filterRow(
                            title: p.displayName,
                            icon: p.systemIcon,
                            count: allItems.filter { $0.platform == p }.count,
                            filter: .platform(p)
                        )
                    }
                }

                Section {
                    ForEach(Array(folders.enumerated()), id: \.element.id) { index, folder in
                        let theme = BauhausPocketTheme.resolve(colorHex: folder.colorHex, fallbackIndex: index)
                        Button {
                            if let onOpenFolder {
                                dismiss()
                                onOpenFolder(folder.id)
                            } else {
                                activeFilter = .folder(folder.id)
                                dismiss()
                            }
                        } label: {
                            HStack(spacing: 10) {
                                Circle()
                                    .fill(theme.topColor)
                                    .frame(width: 10, height: 10)
                                Text(folder.name)
                                    .foregroundStyle(.primary)
                                Spacer()
                                Text("\(allItems.filter { $0.folderID == folder.id }.count)")
                                    .font(.subheadline.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                if activeFilter == .folder(folder.id) {
                                    Image(systemName: "checkmark")
                                        .font(.caption.bold())
                                        .foregroundStyle(Color.accentColor)
                                }
                            }
                        }
                        .listRowBackground(Color.primary.opacity(0.05))
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                deleteFolder(folder)
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                    }

                    Button {
                        newFolderName = ""
                        showNewFolderAlert = true
                    } label: {
                        Label("新建收藏夹", systemImage: "folder.badge.plus")
                    }
                    .listRowBackground(Color.primary.opacity(0.05))
                } header: {
                    Text("私人收藏夹")
                }

                let tags = allTags
                if !tags.isEmpty {
                    Section("标签（\(tags.count)）") {
                        ForEach(tags, id: \.name) { entry in
                            filterRow(
                                title: "#\(entry.name)",
                                icon: "number",
                                count: entry.count,
                                filter: .tag(entry.name)
                            )
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(.clear)
            .navigationTitle("收藏夹与标签")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .alert("新建收藏夹", isPresented: $showNewFolderAlert) {
                TextField("输入收藏夹名称", text: $newFolderName)
                Button("取消", role: .cancel) {}
                Button("创建") {
                    let trimmed = newFolderName.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else { return }
                    let folder = CollectionFolder(
                        name: trimmed,
                        colorHex: BauhausPocketTheme.allCases[folders.count % BauhausPocketTheme.allCases.count].storageHex,
                        sortOrder: folders.count
                    )
                    modelContext.insert(folder)
                    try? modelContext.save()
                }
            }
        }
        // Keep max detent below .large so iOS 26 preserves floating translucent Liquid Glass
        .presentationDetents([.medium, .fraction(0.86)])
    }

    private func filterRow(title: String, icon: String, count: Int, filter: FeedFilter) -> some View {
        Button {
            activeFilter = filter
            dismiss()
        } label: {
            HStack {
                Label(title, systemImage: icon)
                    .foregroundStyle(.primary)
                Spacer()
                Text("\(count)")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
                if activeFilter == filter {
                    Image(systemName: "checkmark")
                        .font(.caption.bold())
                        .foregroundStyle(Color.accentColor)
                }
            }
        }
        .listRowBackground(Color.primary.opacity(0.05))
    }

    private var allTags: [(name: String, count: Int)] {
        var counts: [String: Int] = [:]
        for item in allItems {
            for tag in item.hashtags {
                counts[tag, default: 0] += 1
            }
        }
        return counts.map { ($0.key, $0.value) }.sorted { $0.count > $1.count }
    }

    private func deleteFolder(_ folder: CollectionFolder) {
        for item in allItems where item.folderID == folder.id {
            item.folderID = nil
        }
        modelContext.delete(folder)
        try? modelContext.save()
        if case .folder(let id) = activeFilter, id == folder.id {
            activeFilter = .all
        }
    }
}
