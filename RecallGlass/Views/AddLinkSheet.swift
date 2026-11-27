import SwiftUI
import SwiftData

struct AddLinkSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \CollectionFolder.sortOrder) private var folders: [CollectionFolder]

    @State var inputText: String = ""
    @State var selectedFolderID: UUID?
    @State private var isLoading = false
    @State private var errorMessage: String?

    var onImported: ((CollectedItem) -> Void)? = nil

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label("粘贴抖音 / X / 网页链接或口令", systemImage: "link.badge.plus")
                            .font(.system(size: 14, weight: .semibold))
                        Spacer()
                        Button("粘贴剪贴板") {
                            if let clip = UIPasteboard.general.string {
                                inputText = clip
                            }
                        }
                        .font(.system(size: 13, weight: .medium))
                    }

                    TextEditor(text: $inputText)
                        .frame(minHeight: 110, maxHeight: 160)
                        .padding(10)
                        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(.primary.opacity(0.08), lineWidth: 0.75)
                        )

                    if let detected = LinkSanitizer.extractURL(from: inputText) {
                        let platform = LinkSanitizer.classify(detected)
                        HStack(spacing: 6) {
                            PlatformBadge(platform: platform)
                            Text(detected.absoluteString)
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }

                if !folders.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("归类到收藏夹（可选）")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.secondary)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                folderPill(title: "不指定", icon: "tray", id: nil)
                                ForEach(folders) { folder in
                                    folderPill(title: folder.name, icon: folder.iconName, id: folder.id)
                                }
                            }
                        }
                    }
                }

                if let errorMessage {
                    Text(errorMessage)
                        .font(.system(size: 13))
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                Spacer()

                Button {
                    Task { await startImport() }
                } label: {
                    HStack(spacing: 8) {
                        if isLoading {
                            ProgressView()
                                .tint(.white)
                        }
                        Text(isLoading ? (ContentImportManager.shared.statusMessage.isEmpty ? "正在提取并排版..." : ContentImportManager.shared.statusMessage) : "提取并存入私人收藏夹")
                            .font(.system(size: 16, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                }
                .buttonStyle(.borderedProminent)
                .clipShape(Capsule())
                .disabled(isLoading || LinkSanitizer.extractURL(from: inputText) == nil)
            }
            .padding(18)
            .navigationTitle("新增收藏")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                        .disabled(isLoading)
                }
            }
            .onAppear {
                if inputText.isEmpty,
                   let clip = UIPasteboard.general.string,
                   LinkSanitizer.extractURL(from: clip) != nil {
                    inputText = clip
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func folderPill(title: String, icon: String, id: UUID?) -> some View {
        let isSelected = selectedFolderID == id
        return Button {
            selectedFolderID = id
        } label: {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.caption)
                Text(title)
                    .font(.system(size: 13, weight: .medium))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .foregroundStyle(isSelected ? .white : .primary)
            .background(isSelected ? Color.accentColor : Color(uiColor: .secondarySystemGroupedBackground), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func startImport() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let item = try await ContentImportManager.shared.importFromRawInput(
                inputText,
                folderID: selectedFolderID,
                modelContext: modelContext
            )
            onImported?(item)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
