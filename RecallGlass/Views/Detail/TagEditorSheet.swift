import SwiftUI
import SwiftData

struct TagEditorSheet: View {
    let item: CollectedItem

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query private var allItems: [CollectedItem]

    @State private var draftTag = ""

    private var existingLibraryTags: [String] {
        var displayMap: [String: String] = [:]
        var counts: [String: Int] = [:]
        for entry in allItems {
            for raw in entry.hashtags {
                let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !clean.isEmpty else { continue }
                let key = clean.lowercased()
                if displayMap[key] == nil { displayMap[key] = clean }
                counts[key, default: 0] += 1
            }
        }
        return counts
            .sorted { lhs, rhs in
                if lhs.value != rhs.value { return lhs.value > rhs.value }
                return (displayMap[lhs.key] ?? lhs.key) < (displayMap[rhs.key] ?? rhs.key)
            }
            .compactMap { displayMap[$0.key] }
    }

    var body: some View {
        NavigationStack {
            List {
                Section("添加自定义标签") {
                    HStack(spacing: 8) {
                        TextField("输入标签名称...", text: $draftTag)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .submitLabel(.done)
                            .onSubmit(addDraftTag)

                        Button("添加", action: addDraftTag)
                            .font(.subheadline.weight(.semibold))
                            .disabled(cleanedDraft.isEmpty)
                    }
                }

                Section {
                    HStack(spacing: 8) {
                        PlatformBadge(platform: item.platform)
                        Text("默认来源标签")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    ForEach(item.hashtags, id: \.self) { tag in
                        HStack {
                            Label(tag, systemImage: "number")
                                .font(.subheadline)
                            Spacer()
                            Button(role: .destructive) {
                                removeTag(tag)
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } header: {
                    Text("当前标签")
                }

                let suggestions = existingLibraryTags.filter { !containsTag($0) }
                if !suggestions.isEmpty {
                    Section("常用标签") {
                        ForEach(suggestions, id: \.self) { tag in
                            Button {
                                appendTag(tag)
                            } label: {
                                HStack {
                                    Label(tag, systemImage: "number")
                                        .font(.subheadline)
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    Image(systemName: "plus")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .navigationTitle("管理标签")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var cleanedDraft: String {
        draftTag
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "#"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func containsTag(_ tag: String) -> Bool {
        let key = tag.lowercased()
        return item.hashtags.contains { $0.lowercased() == key }
    }

    private func addDraftTag() {
        let clean = cleanedDraft
        guard !clean.isEmpty else { return }
        appendTag(clean)
        draftTag = ""
    }

    private func appendTag(_ tag: String) {
        guard !containsTag(tag) else { return }
        var updated = item.hashtags
        updated.append(tag)
        item.hashtags = updated
        try? modelContext.save()
    }

    private func removeTag(_ tag: String) {
        let key = tag.lowercased()
        var updated = item.hashtags
        updated.removeAll { $0.lowercased() == key }
        item.hashtags = updated
        try? modelContext.save()
    }
}
