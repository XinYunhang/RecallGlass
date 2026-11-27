import Foundation

enum MediaKind: String, Codable, Hashable {
    case staticImage
    case livePhoto
    case video
}

struct MediaAsset: Identifiable, Codable, Hashable {
    var id: UUID
    var kind: MediaKind
    var remoteImageURL: String?
    var remoteVideoURL: String?
    var localImagePath: String?
    var localVideoPath: String?
    var width: Int?
    var height: Int?
    var duration: Double?
    /// True when Douyin metadata indicates a Live Photo (`video_publish_height` / `clip_type`)
    /// even if the anonymous endpoint omitted its motion stream.
    var isLikelyLiveMissingMotion: Bool

    init(
        id: UUID = UUID(),
        kind: MediaKind,
        remoteImageURL: String? = nil,
        remoteVideoURL: String? = nil,
        localImagePath: String? = nil,
        localVideoPath: String? = nil,
        width: Int? = nil,
        height: Int? = nil,
        duration: Double? = nil,
        isLikelyLiveMissingMotion: Bool = false
    ) {
        self.id = id
        self.kind = kind
        self.remoteImageURL = remoteImageURL
        self.remoteVideoURL = remoteVideoURL
        self.localImagePath = localImagePath
        self.localVideoPath = localVideoPath
        self.width = width
        self.height = height
        self.duration = duration
        self.isLikelyLiveMissingMotion = isLikelyLiveMissingMotion
    }

    var aspectRatio: CGFloat {
        guard let w = width, let h = height, w > 0, h > 0 else { return 0.75 }
        let ratio = CGFloat(w) / CGFloat(h)
        return min(max(ratio, 0.45), 2.0)
    }
}

struct QuotedPost: Codable, Hashable {
    var authorName: String
    var authorHandle: String
    var authorAvatarURL: String?
    var text: String
    var url: String?
}

struct ExtractedPost {
    var platform: SourcePlatform
    var sourceURL: String
    var canonicalURL: String
    var externalID: String
    var title: String
    var bodyText: String
    var hashtags: [String]
    var authorName: String
    var authorHandle: String
    var authorAvatarURL: String?
    var publishedAt: Date?
    var coverURL: String?
    var coverWidth: Int?
    var coverHeight: Int?
    var mediaItems: [MediaAsset]
    var bgmTitle: String?
    var bgmAuthor: String?
    var bgmURL: String?
    var quotedPost: QuotedPost?
    var likeCount: Int?
    var collectCount: Int?
    var commentCount: Int?
    var extractionSource: String

    var needsDouyinWebFallback: Bool {
        guard platform == .douyin else { return false }
        if mediaItems.isEmpty { return true }
        return mediaItems.contains { $0.isLikelyLiveMissingMotion && $0.remoteVideoURL == nil }
    }
}
