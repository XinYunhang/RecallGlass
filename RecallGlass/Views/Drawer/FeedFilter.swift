import Foundation

enum FeedFilter: Equatable, Hashable {
    case all
    case platform(SourcePlatform)
    case tag(String)

    var title: String {
        switch self {
        case .all:
            return "Recall"
        case .platform(let platform):
            return platform.displayName
        case .tag(let tag):
            return "#\(tag)"
        }
    }

    var isFiltered: Bool {
        self != .all
    }

    func matches(_ item: CollectedItem) -> Bool {
        switch self {
        case .all:
            return true
        case .platform(let platform):
            return item.platform == platform
        case .tag(let tag):
            let lowered = tag.lowercased()
            return item.hashtags.contains { $0.lowercased() == lowered }
        }
    }
}
