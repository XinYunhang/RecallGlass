import SwiftUI
import SwiftData

struct AddLinkSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \CollectionFolder.sortOrder) private var folders: [CollectionFolder]

    @State var inputText: String = ""
    @State var selectedFolderID: UUID?

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label("粘贴抖音 / 小红书 / X / B站 / GitHub / 酷安 / 小黑盒链接", systemImage: "link.badge.plus")
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(2)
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

                Spacer()

                Button {
                    ContentImportManager.shared.startSilentImport(
                        rawText: inputText,
                        folderID: selectedFolderID,
                        modelContext: modelContext
                    )
                    dismiss()
                } label: {
                    Text("静默提取并存入私人收藏夹")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .buttonStyle(.borderedProminent)
                .clipShape(Capsule())
                .disabled(LinkSanitizer.extractURL(from: inputText) == nil)
            }
            .padding(18)
            .navigationTitle("新增收藏")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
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
        .presentationDetents([.medium, .fraction(0.82)])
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
}
