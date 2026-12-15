import Foundation
import SwiftData
import Observation

struct ImportProgressTask: Identifiable, Equatable {
    enum TaskState: Equatable {
        case running
        case completed
        case failed(String)
    }

    let id: UUID
    let rawInput: String
    let platform: SourcePlatform
    let urlDisplay: String
    var progress: Double
    var stageText: String
    var state: TaskState
}

@MainActor
@Observable
final class ContentImportManager {
    static let shared = ContentImportManager()

    var isImporting = false
    var statusMessage = ""
    var lastErrorMessage: String?
    var activeTasks: [ImportProgressTask] = []

    private let douyinExtractor = DouyinExtractor()
    private let xExtractor = XExtractor()
    private let webExtractor = WebExtractor()

    private init() {}

    func startSilentImport(
        rawText: String,
        modelContext: ModelContext
    ) {
        guard let url = LinkSanitizer.extractURL(from: rawText) else {
            let taskID = UUID()
            activeTasks.insert(ImportProgressTask(
                id: taskID,
                rawInput: rawText,
                platform: .web,
                urlDisplay: rawText,
                progress: 1.0,
                stageText: "未识别到有效链接",
                state: .failed("未识别到有效链接")
            ), at: 0)
            return
        }

        let platform = LinkSanitizer.classify(url)
        let taskID = UUID()
        let task = ImportProgressTask(
            id: taskID,
            rawInput: rawText,
            platform: platform,
            urlDisplay: url.absoluteString,
            progress: 0.12,
            stageText: "正在解析\(platform.displayName)内容...",
            state: .running
        )
        activeTasks.insert(task, at: 0)

        Task {
            await executeTask(taskID: taskID, url: url, platform: platform, modelContext: modelContext)
        }
    }

    func dismissTask(id: UUID) {
        activeTasks.removeAll { $0.id == id }
    }

    func retryTask(id: UUID, modelContext: ModelContext) {
        guard let existing = activeTasks.first(where: { $0.id == id }) else { return }
        dismissTask(id: id)
        startSilentImport(rawText: existing.rawInput, modelContext: modelContext)
    }

    private func executeTask(
        taskID: UUID,
        url: URL,
        platform: SourcePlatform,
        modelContext: ModelContext
    ) async {
        do {
            DebugLogStore.shared.log("开始解析 \(platform.displayName): \(url.absoluteString)", category: "Import")
            let post = try await extractPost(for: url, platform: platform)
            updateTask(id: taskID, progress: 0.42, stageText: "正在归档本地高清媒体与封面...")

            let itemID = UUID()
            let archived = await MediaStorageManager.shared.archiveMedia(for: post, itemID: itemID) { fraction in
                let mapped = 0.42 + fraction * 0.52
                self.updateTask(id: taskID, progress: mapped, stageText: "正在归档本地高清媒体...")
            }

            let item = buildCollectedItem(from: post, itemID: itemID, archived: archived)
            modelContext.insert(item)
            try modelContext.save()
            LinkBackupService.shared.appendIfNeeded(item: item)
            DebugLogStore.shared.log("入库成功 [\(platform.displayName)] 媒体 \(archived.mediaItems.count) 项 · \(post.extractionSource)", category: "Import")

            updateTask(id: taskID, progress: 1.0, stageText: "已收入本地收藏", state: .completed)
            try? await Task.sleep(for: .seconds(2))
            dismissTask(id: taskID)
        } catch {
            let msg = error.localizedDescription
            lastErrorMessage = msg
            DebugLogStore.shared.log("导入失败 [\(platform.displayName)] \(url.absoluteString) -> \(msg)", category: "Import", level: .error)
            updateTask(id: taskID, progress: 1.0, stageText: msg, state: .failed(msg))
        }
    }

    private func updateTask(
        id: UUID,
        progress: Double,
        stageText: String,
        state: ImportProgressTask.TaskState = .running
    ) {
        guard let idx = activeTasks.firstIndex(where: { $0.id == id }) else { return }
        activeTasks[idx].progress = progress
        activeTasks[idx].stageText = stageText
        activeTasks[idx].state = state
    }

    @discardableResult
    func importFromRawInput(
        _ rawText: String,
        modelContext: ModelContext
    ) async throws -> CollectedItem {
        guard let url = LinkSanitizer.extractURL(from: rawText) else {
            throw ExtractionError.invalidURL
        }

        isImporting = true
        lastErrorMessage = nil
        defer {
            isImporting = false
            statusMessage = ""
        }

        let platform = LinkSanitizer.classify(url)
        statusMessage = "正在解析\(platform.displayName)内容..."
        let post = try await extractPost(for: url, platform: platform)

        let itemID = UUID()
        statusMessage = "正在本地归档高清媒体与封面..."
        let archived = await MediaStorageManager.shared.archiveMedia(for: post, itemID: itemID)

        let item = buildCollectedItem(from: post, itemID: itemID, archived: archived)
        modelContext.insert(item)
        try modelContext.save()
        LinkBackupService.shared.appendIfNeeded(item: item)
        return item
    }

    func refreshMedia(for item: CollectedItem, modelContext: ModelContext) async throws {
        let input = item.sourceURL.isEmpty ? item.canonicalURL : item.sourceURL
        guard let url = LinkSanitizer.extractURL(from: input) else {
            throw ExtractionError.invalidURL
        }

        isImporting = true
        lastErrorMessage = nil
        defer {
            isImporting = false
            statusMessage = ""
        }

        let platform = LinkSanitizer.classify(url)
        statusMessage = "正在重新提取\(platform.displayName)媒体..."
        let post = try await extractPost(for: url, platform: platform)

        statusMessage = "正在更新本地高清缓存..."
        MediaStorageManager.shared.deleteMedia(for: item.id)
        let archived = await MediaStorageManager.shared.archiveMedia(for: post, itemID: item.id)

        if !post.bodyText.isEmpty { item.bodyText = post.bodyText }
        if !post.title.isEmpty { item.title = post.title }
        if !post.authorName.isEmpty { item.authorName = post.authorName }
        item.authorAvatarLocalPath = archived.avatarLocalPath ?? item.authorAvatarLocalPath
        item.authorAvatarRemoteURL = post.authorAvatarURL ?? item.authorAvatarRemoteURL
        item.coverLocalPath = archived.coverLocalPath ?? item.coverLocalPath
        item.coverRemoteURL = post.coverURL ?? item.coverRemoteURL
        if let w = post.coverWidth, let h = post.coverHeight {
            item.coverWidth = Double(w)
            item.coverHeight = Double(h)
        }
        item.bgmLocalPath = archived.bgmLocalPath ?? item.bgmLocalPath
        item.bgmRemoteURL = post.bgmURL ?? item.bgmRemoteURL
        item.mediaItems = archived.mediaItems
        item.extractionSource = post.extractionSource

        try modelContext.save()
    }

    func processPendingShareQueue(modelContext: ModelContext) async -> Int {
        let entries = AppGroupConfig.drainPendingImports()
        guard !entries.isEmpty else { return 0 }

        for entry in entries {
            let raw = entry.rawInput.isEmpty ? entry.extractedURL : entry.rawInput
            startSilentImport(rawText: raw, modelContext: modelContext)
        }
        return entries.count
    }

    private func extractPost(for url: URL, platform: SourcePlatform) async throws -> ExtractedPost {
        switch platform {
        case .douyin:
            return try await douyinExtractor.extract(from: url)
        case .x:
            return try await xExtractor.extract(from: url)
        case .xiaohongshu:
            return try await XiaohongshuExtractor().extract(from: url)
        case .bilibili:
            return try await BilibiliExtractor().extract(from: url)
        case .github:
            return try await GitHubExtractor().extract(from: url)
        case .coolapk:
            return try await CoolApkExtractor().extract(from: url)
        case .heybox:
            return try await CommunityWebExtractor.shared.extract(
                url: url,
                platform: .heybox,
                sourceURL: url.absoluteString
            )
        case .web:
            return try await webExtractor.extract(from: url)
        }
    }

    private func buildCollectedItem(
        from post: ExtractedPost,
        itemID: UUID,
        archived: MediaArchiveResult
    ) -> CollectedItem {
        CollectedItem(
            id: itemID,
            sourceURL: post.sourceURL,
            canonicalURL: post.canonicalURL,
            platform: post.platform,
            externalID: post.externalID,
            title: post.title,
            bodyText: post.bodyText,
            authorName: post.authorName,
            authorHandle: post.authorHandle,
            authorAvatarLocalPath: archived.avatarLocalPath,
            authorAvatarRemoteURL: post.authorAvatarURL,
            coverLocalPath: archived.coverLocalPath,
            coverRemoteURL: post.coverURL,
            coverWidth: Double(post.coverWidth ?? 3),
            coverHeight: Double(post.coverHeight ?? 4),
            bgmTitle: post.bgmTitle,
            bgmAuthor: post.bgmAuthor,
            bgmLocalPath: archived.bgmLocalPath,
            bgmRemoteURL: post.bgmURL,
            extractionSource: post.extractionSource,
            createdAt: Date(),
            publishedAt: post.publishedAt,
            mediaItems: archived.mediaItems,
            hashtags: [],
            quotedPost: post.quotedPost
        )
    }
}
