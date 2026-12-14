import Foundation
import SwiftData
import CoreGraphics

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

    var extractionSource: String
    var createdAt: Date
    var publishedAt: Date?

    var mediaItemsData: Data
    var hashtagsData: Data
    var quotedPostData: Data?
    var supplementsData: Data = Data()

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
        extractionSource: String = "SSR",
        createdAt: Date = Date(),
        publishedAt: Date? = nil,
        mediaItems: [MediaAsset] = [],
        hashtags: [String] = [],
        quotedPost: QuotedPost? = nil,
        supplements: [PostSupplement] = []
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
        self.extractionSource = extractionSource
        self.createdAt = createdAt
        self.publishedAt = publishedAt
        self.mediaItemsData = (try? JSONEncoder().encode(mediaItems)) ?? Data()
        self.hashtagsData = (try? JSONEncoder().encode(hashtags)) ?? Data()
        self.quotedPostData = quotedPost.flatMap { try? JSONEncoder().encode($0) }
        self.supplementsData = (try? JSONEncoder().encode(supplements)) ?? Data()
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

    var quotedPost: QuotedPost? {
        get {
            guard let quotedPostData else { return nil }
            return try? JSONDecoder().decode(QuotedPost.self, from: quotedPostData)
        }
        set {
            quotedPostData = newValue.flatMap { try? JSONEncoder().encode($0) }
        }
    }

    var supplements: [PostSupplement] {
        get { (try? JSONDecoder().decode([PostSupplement].self, from: supplementsData)) ?? [] }
        set { supplementsData = (try? JSONEncoder().encode(newValue)) ?? Data() }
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
        if platform.displayName.lowercased().contains(q) { return true }
        if hashtags.contains(where: { $0.lowercased().contains(q) }) { return true }
        if supplements.contains(where: {
            $0.text.lowercased().contains(q) || ($0.linkURL?.lowercased().contains(q) ?? false)
        }) {
            return true
        }
        return false
    }
}
