import Foundation
import SwiftData
import Observation

@MainActor
@Observable
final class ContentImportManager {
    static let shared = ContentImportManager()

    var isImporting = false
    var statusMessage = ""
    var lastErrorMessage: String?

    private let douyinExtractor = DouyinExtractor()
    private let xExtractor = XExtractor()
    private let webExtractor = WebExtractor()

    private init() {}

    @discardableResult
    func importFromRawInput(
        _ rawText: String,
        folderID: UUID? = nil,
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

        var post: ExtractedPost
        switch platform {
        case .douyin:
            post = try await douyinExtractor.extract(from: url)
        case .x:
            post = try await xExtractor.extract(from: url)
        case .web:
            post = try await webExtractor.extract(from: url)
        }

        let itemID = UUID()
        statusMessage = "正在本地归档高清媒体与封面..."
        let archived = await MediaStorageManager.shared.archiveMedia(for: post, itemID: itemID)

        let item = CollectedItem(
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
            folderID: folderID,
            personalNote: "",
            isPinned: false,
            isFavorite: false,
            extractionSource: post.extractionSource,
            createdAt: Date(),
            publishedAt: post.publishedAt,
            mediaItems: archived.mediaItems,
            hashtags: post.hashtags,
            highlights: [],
            quotedPost: post.quotedPost
        )

        modelContext.insert(item)
        try modelContext.save()
        return item
    }

    func processPendingShareQueue(modelContext: ModelContext) async -> Int {
        let entries = AppGroupConfig.drainPendingImports()
        guard !entries.isEmpty else { return 0 }

        var importedCount = 0
        for entry in entries {
            do {
                _ = try await importFromRawInput(entry.rawInput.isEmpty ? entry.extractedURL : entry.rawInput, modelContext: modelContext)
                importedCount += 1
            } catch {
                lastErrorMessage = error.localizedDescription
            }
        }
        return importedCount
    }
}
