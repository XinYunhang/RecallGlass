import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct RecallBackupDocument: Codable {
    var exportedAt: Date
    var folders: [FolderBackup]
    var items: [ItemBackup]

    struct FolderBackup: Codable {
        var id: UUID
        var name: String
        var iconName: String
        var colorHex: String
        var sortOrder: Int
    }

    struct ItemBackup: Codable {
        var id: UUID
        var sourceURL: String
        var canonicalURL: String
        var platformRaw: String
        var externalID: String
        var title: String
        var bodyText: String
        var authorName: String
        var authorHandle: String
        var coverRemoteURL: String?
        var coverWidth: Double
        var coverHeight: Double
        var bgmTitle: String?
        var bgmAuthor: String?
        var bgmRemoteURL: String?
        var folderID: UUID?
        var personalNote: String
        var isPinned: Bool
        var extractionSource: String
        var createdAt: Date
        var publishedAt: Date?
        var mediaItems: [MediaAsset]
        var hashtags: [String]
        var highlights: [TextHighlight]
        var quotedPost: QuotedPost?
        var aiMessages: [ChatMessage]?
    }
}

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \CollectedItem.createdAt, order: .reverse) private var items: [CollectedItem]
    @Query(sort: \CollectionFolder.sortOrder) private var folders: [CollectionFolder]

    @State private var aiConfig = AIConfigStore.shared
    @State private var isTestingAI = false
    @State private var aiTestResult: String?

    @State private var cacheSizeText = "计算中..."
    @State private var showExporter = false
    @State private var showImporter = false
    @State private var backupDocument: BackupJSONFile?
    @State private var statusBanner: String?
    @State private var showWiredTransfer = false

    var body: some View {
        NavigationStack {
            List {
                Section("AI 读取与总结（OpenAI 兼容接口）") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(AIProviderPreset.allCases) { preset in
                                Button(preset.rawValue) {
                                    aiConfig.applyPreset(preset)
                                    aiTestResult = nil
                                }
                                .font(.caption.weight(.medium))
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                        .padding(.vertical, 2)
                    }

                    TextField("Base URL（如 https://api.deepseek.com/v1）", text: $aiConfig.baseURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)

                    SecureField("API Key（安全存储于系统钥匙串）", text: $aiConfig.apiKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    TextField("模型名称（如 deepseek-chat / gpt-4o-mini）", text: $aiConfig.modelName)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    Toggle("对话时附带收藏图片（需视觉模型）", isOn: $aiConfig.includeImages)

                    Button {
                        Task { await runAITest() }
                    } label: {
                        HStack {
                            Label("测试 AI 连接", systemImage: "bolt.horizontal.circle")
                            Spacer()
                            if isTestingAI {
                                ProgressView().controlSize(.small)
                            }
                        }
                    }
                    .disabled(isTestingAI || !aiConfig.isConfigured)

                    if let aiTestResult {
                        Text(aiTestResult)
                            .font(.footnote)
                            .foregroundStyle(aiTestResult.contains("成功") ? .green : .red)
                    }
                }

                Section("App Group 与分享菜单") {
                    LabeledContent("App Group 状态", value: AppGroupConfig.isAppGroupAvailable ? "已激活" : "本地回退模式")
                    LabeledContent("Bundle ID", value: Bundle.main.bundleIdentifier ?? "com.xinyunhang.recallglass")
                    LabeledContent("已收藏条目", value: "\(items.count) 条")
                }

                Section("本地离线媒体缓存") {
                    LabeledContent("媒体占用空间", value: cacheSizeText)
                }

                Section("数据备份与迁移") {
                    Button {
                        prepareExport()
                    } label: {
                        Label("导出 JSON 备份（含笔记、高亮与对话）", systemImage: "square.and.arrow.up")
                    }

                    Button {
                        showImporter = true
                    } label: {
                        Label("从 JSON 备份恢复", systemImage: "square.and.arrow.down")
                    }

                    Button {
                        showWiredTransfer = true
                    } label: {
                        Label("有线导入与局域网互传", systemImage: "cable.connector")
                    }
                }

                if let statusBanner {
                    Section {
                        Text(statusBanner)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("设置与备份")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .task {
                let bytes = MediaStorageManager.shared.totalCacheSizeBytes()
                cacheSizeText = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
            }
            .fileExporter(
                isPresented: $showExporter,
                document: backupDocument,
                contentType: .json,
                defaultFilename: "RecallBackup-\(Date().formatted(.iso8601.year().month().day()))"
            ) { result in
                switch result {
                case .success:
                    statusBanner = "备份导出成功"
                case .failure(let err):
                    statusBanner = "导出失败：\(err.localizedDescription)"
                }
            }
            .fileImporter(
                isPresented: $showImporter,
                allowedContentTypes: [.json]
            ) { result in
                if case .success(let url) = result {
                    restoreBackup(from: url)
                }
            }
            .sheet(isPresented: $showWiredTransfer) {
                LANTransferView(initialMode: .wiredUSB)
            }
        }
    }

    private func runAITest() async {
        isTestingAI = true
        aiTestResult = nil
        defer { isTestingAI = false }
        do {
            aiTestResult = try await AIService.shared.testConnection()
        } catch {
            aiTestResult = error.localizedDescription
        }
    }

    private func prepareExport() {
        let folderBackups = folders.map {
            RecallBackupDocument.FolderBackup(
                id: $0.id,
                name: $0.name,
                iconName: $0.iconName,
                colorHex: $0.colorHex,
                sortOrder: $0.sortOrder
            )
        }
        let itemBackups = items.map {
            RecallBackupDocument.ItemBackup(
                id: $0.id,
                sourceURL: $0.sourceURL,
                canonicalURL: $0.canonicalURL,
                platformRaw: $0.platformRaw,
                externalID: $0.externalID,
                title: $0.title,
                bodyText: $0.bodyText,
                authorName: $0.authorName,
                authorHandle: $0.authorHandle,
                coverRemoteURL: $0.coverRemoteURL,
                coverWidth: $0.coverWidth,
                coverHeight: $0.coverHeight,
                bgmTitle: $0.bgmTitle,
                bgmAuthor: $0.bgmAuthor,
                bgmRemoteURL: $0.bgmRemoteURL,
                folderID: $0.folderID,
                personalNote: $0.personalNote,
                isPinned: $0.isPinned,
                extractionSource: $0.extractionSource,
                createdAt: $0.createdAt,
                publishedAt: $0.publishedAt,
                mediaItems: $0.mediaItems,
                hashtags: $0.hashtags,
                highlights: $0.highlights,
                quotedPost: $0.quotedPost,
                aiMessages: $0.aiMessages
            )
        }
        let doc = RecallBackupDocument(exportedAt: Date(), folders: folderBackups, items: itemBackups)
        if let data = try? JSONEncoder().encode(doc) {
            backupDocument = BackupJSONFile(data: data)
            showExporter = true
        }
    }

    private func restoreBackup(from url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url),
              let doc = try? JSONDecoder().decode(RecallBackupDocument.self, from: data) else {
            statusBanner = "无法读取备份文件"
            return
        }

        let existingFolderIDs = Set(folders.map(\.id))
        for f in doc.folders where !existingFolderIDs.contains(f.id) {
            modelContext.insert(CollectionFolder(
                id: f.id,
                name: f.name,
                iconName: f.iconName,
                colorHex: f.colorHex,
                sortOrder: f.sortOrder
            ))
        }

        let existingItemIDs = Set(items.map(\.id))
        var restored = 0
        for b in doc.items where !existingItemIDs.contains(b.id) {
            let newItem = CollectedItem(
                id: b.id,
                sourceURL: b.sourceURL,
                canonicalURL: b.canonicalURL,
                platform: SourcePlatform(rawValue: b.platformRaw) ?? .web,
                externalID: b.externalID,
                title: b.title,
                bodyText: b.bodyText,
                authorName: b.authorName,
                authorHandle: b.authorHandle,
                coverRemoteURL: b.coverRemoteURL,
                coverWidth: b.coverWidth,
                coverHeight: b.coverHeight,
                bgmTitle: b.bgmTitle,
                bgmAuthor: b.bgmAuthor,
                bgmRemoteURL: b.bgmRemoteURL,
                folderID: b.folderID,
                personalNote: b.personalNote,
                isPinned: b.isPinned,
                extractionSource: b.extractionSource,
                createdAt: b.createdAt,
                publishedAt: b.publishedAt,
                mediaItems: b.mediaItems,
                hashtags: b.hashtags,
                highlights: b.highlights,
                quotedPost: b.quotedPost,
                aiMessages: b.aiMessages ?? []
            )
            modelContext.insert(newItem)
            restored += 1
        }
        try? modelContext.save()
        statusBanner = "成功恢复 \(restored) 条收藏记录"
    }
}

struct BackupJSONFile: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data

    init(data: Data = Data()) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        self.data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
