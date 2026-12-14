import Foundation

enum SupplementKind: String, Codable, CaseIterable, Hashable, Identifiable {
    case note
    case comment

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .note: return "笔记"
        case .comment: return "评论"
        }
    }
}

struct PostSupplement: Identifiable, Codable, Hashable {
    var id: UUID
    var kind: SupplementKind
    var text: String
    var linkURL: String?
    var mediaAssets: [MediaAsset]
    var createdAt: Date

    init(
        id: UUID = UUID(),
        kind: SupplementKind = .note,
        text: String = "",
        linkURL: String? = nil,
        mediaAssets: [MediaAsset] = [],
        createdAt: Date = Date()
    ) {
        self.id = id
        self.kind = kind
        self.text = text
        self.linkURL = linkURL
        self.mediaAssets = mediaAssets
        self.createdAt = createdAt
    }

    var trimmedText: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var parsedLinkURL: URL? {
        guard let raw = linkURL?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return nil
        }
        if let url = URL(string: raw), url.scheme != nil {
            return url
        }
        return URL(string: "https://\(raw)")
    }

    var linkDomainLabel: String? {
        guard let url = parsedLinkURL else { return nil }
        if let host = url.host, !host.isEmpty {
            return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        }
        return url.absoluteString
    }
}
