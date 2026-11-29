import Foundation
import SwiftData
import CoreGraphics

struct TextHighlight: Identifiable, Codable, Hashable {
    var id: UUID
    var quote: String
    var note: String
    var colorHex: String
    var createdAt: Date

    init(
        id: UUID = UUID(),
        quote: String,
        note: String = "",
        colorHex: String = "#38BDF8",
        createdAt: Date = Date()
    ) {
        self.id = id
        self.quote = quote
        self.note = note
        self.colorHex = colorHex
        self.createdAt = createdAt
    }
}

struct ChatMessage: Identifiable, Codable, Hashable {
    enum Role: String, Codable, Hashable {
        case user
        case assistant
    }

    var id: UUID
    var role: Role
    var content: String
    var createdAt: Date

    init(
        id: UUID = UUID(),
        role: Role,
        content: String,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.role = role
        self.content = content
        self.createdAt = createdAt
    }
}

@Model
final class CollectionFolder {
    @Attribute(.unique) var id: UUID
    var name: String
    var iconName: String
    var colorHex: String
    var sortOrder: Int
    var createdAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        iconName: String = "folder.fill",
        colorHex: String = "#0EA5E9",
        sortOrder: Int = 0,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.iconName = iconName
        self.colorHex = colorHex
        self.sortOrder = sortOrder
        self.createdAt = createdAt
    }
}

@Model
final class CollectedItem {
    @Attribute(.unique) var id: UUID
    var sourceURL: String
    var canonicalURL: String
    var platformRaw: String
    var externalID: String

    var title: String
    var bodyText: String
    var authorName: String
    var authorHandle: String
    var authorAvatarLocalPath: String?
    var authorAvatarRemoteURL: String?

    var coverLocalPath: String?
    var coverRemoteURL: String?
    var coverWidth: Double
    var coverHeight: Double

    var bgmTitle: String?
    var bgmAuthor: String?
    var bgmLocalPath: String?
    var bgmRemoteURL: String?

    var folderID: UUID?
    var personalNote: String
    var isPinned: Bool
    var isFavorite: Bool
    var extractionSource: String

    var createdAt: Date
    var publishedAt: Date?

    var mediaItemsData: Data
    var hashtagsData: Data
    var highlightsData: Data
    var quotedPostData: Data?
    var aiChatData: Data?

    init(
        id: UUID = UUID(),
        sourceURL: String,
        canonicalURL: String,
        platform: SourcePlatform,
        externalID: String,
        title: String,
        bodyText: String,
        authorName: String,
        authorHandle: String = "",
        authorAvatarLocalPath: String? = nil,
        authorAvatarRemoteURL: String? = nil,
        coverLocalPath: String? = nil,
        coverRemoteURL: String? = nil,
        coverWidth: Double = 3,
        coverHeight: Double = 4,
        bgmTitle: String? = nil,
        bgmAuthor: String? = nil,
        bgmLocalPath: String? = nil,
        bgmRemoteURL: String? = nil,
        folderID: UUID? = nil,
        personalNote: String = "",
        isPinned: Bool = false,
        isFavorite: Bool = false,
        extractionSource: String = "SSR",
        createdAt: Date = Date(),
        publishedAt: Date? = nil,
        mediaItems: [MediaAsset] = [],
        hashtags: [String] = [],
        highlights: [TextHighlight] = [],
        quotedPost: QuotedPost? = nil,
        aiMessages: [ChatMessage] = []
    ) {
        self.id = id
        self.sourceURL = sourceURL
        self.canonicalURL = canonicalURL
        self.platformRaw = platform.rawValue
        self.externalID = externalID
        self.title = title
        self.bodyText = bodyText
        self.authorName = authorName
        self.authorHandle = authorHandle
        self.authorAvatarLocalPath = authorAvatarLocalPath
        self.authorAvatarRemoteURL = authorAvatarRemoteURL
        self.coverLocalPath = coverLocalPath
        self.coverRemoteURL = coverRemoteURL
        self.coverWidth = coverWidth
        self.coverHeight = coverHeight
        self.bgmTitle = bgmTitle
        self.bgmAuthor = bgmAuthor
        self.bgmLocalPath = bgmLocalPath
        self.bgmRemoteURL = bgmRemoteURL
        self.folderID = folderID
        self.personalNote = personalNote
        self.isPinned = isPinned
        self.isFavorite = isFavorite
        self.extractionSource = extractionSource
        self.createdAt = createdAt
        self.publishedAt = publishedAt
        self.mediaItemsData = (try? JSONEncoder().encode(mediaItems)) ?? Data()
        self.hashtagsData = (try? JSONEncoder().encode(hashtags)) ?? Data()
        self.highlightsData = (try? JSONEncoder().encode(highlights)) ?? Data()
        self.quotedPostData = quotedPost.flatMap { try? JSONEncoder().encode($0) }
        self.aiChatData = aiMessages.isEmpty ? nil : (try? JSONEncoder().encode(aiMessages))
    }

    var platform: SourcePlatform {
        get { SourcePlatform(rawValue: platformRaw) ?? .web }
        set { platformRaw = newValue.rawValue }
    }

    var mediaItems: [MediaAsset] {
        get { (try? JSONDecoder().decode([MediaAsset].self, from: mediaItemsData)) ?? [] }
        set { mediaItemsData = (try? JSONEncoder().encode(newValue)) ?? Data() }
    }

    var hashtags: [String] {
        get { (try? JSONDecoder().decode([String].self, from: hashtagsData)) ?? [] }
        set { hashtagsData = (try? JSONEncoder().encode(newValue)) ?? Data() }
    }

    var highlights: [TextHighlight] {
        get { (try? JSONDecoder().decode([TextHighlight].self, from: highlightsData)) ?? [] }
        set { highlightsData = (try? JSONEncoder().encode(newValue)) ?? Data() }
    }

    var quotedPost: QuotedPost? {
        get {
            guard let quotedPostData else { return nil }
            return try? JSONDecoder().decode(QuotedPost.self, from: quotedPostData)
        }
        set {
            quotedPostData = newValue.flatMap { try? JSONEncoder().encode($0) }
        }
    }

    var aiMessages: [ChatMessage] {
        get {
            guard let aiChatData else { return [] }
            return (try? JSONDecoder().decode([ChatMessage].self, from: aiChatData)) ?? []
        }
        set {
            aiChatData = newValue.isEmpty ? nil : (try? JSONEncoder().encode(newValue))
        }
    }

    var coverAspectRatio: CGFloat {
        guard coverWidth > 0, coverHeight > 0 else { return 0.75 }
        return min(max(CGFloat(coverWidth / coverHeight), 0.5), 1.85)
    }

    var hasLivePhoto: Bool {
        mediaItems.contains { $0.kind == .livePhoto || $0.isLikelyLiveMissingMotion }
    }

    var hasVideo: Bool {
        mediaItems.contains { $0.kind == .video }
    }

    var displayExcerpt: String {
        let base = bodyText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !base.isEmpty { return base }
        if !title.isEmpty { return title }
        return authorName
    }

    func matchesSearch(_ query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return true }
        if title.lowercased().contains(q) { return true }
        if bodyText.lowercased().contains(q) { return true }
        if authorName.lowercased().contains(q) { return true }
        if authorHandle.lowercased().contains(q) { return true }
        if personalNote.lowercased().contains(q) { return true }
        if hashtags.contains(where: { $0.lowercased().contains(q) }) { return true }
        if highlights.contains(where: { $0.quote.lowercased().contains(q) || $0.note.lowercased().contains(q) }) {
            return true
        }
        return false
    }
}
