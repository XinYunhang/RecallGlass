import Foundation

enum SourcePlatform: String, Codable, CaseIterable, Hashable {
    case douyin
    case x
    case xiaohongshu
    case bilibili
    case github
    case heybox
    case coolapk
    case web

    var displayName: String {
        switch self {
        case .douyin: return "抖音"
        case .x: return "X"
        case .xiaohongshu: return "小红书"
        case .bilibili: return "B站"
        case .github: return "GitHub"
        case .heybox: return "小黑盒"
        case .coolapk: return "酷安"
        case .web: return "网页"
        }
    }

    var systemIcon: String {
        switch self {
        case .douyin: return "play.rectangle.on.rectangle"
        case .x: return "bubble.left.and.text.bubble.right"
        case .xiaohongshu: return "book.pages.fill"
        case .bilibili: return "play.tv.fill"
        case .github: return "chevron.left.forwardslash.chevron.right"
        case .heybox: return "gamecontroller.fill"
        case .coolapk: return "app.badge.fill"
        case .web: return "safari"
        }
    }
}

enum LinkSanitizer {
    static func extractURL(from rawText: String) -> URL? {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) {
            let nsRange = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
            let matches = detector.matches(in: trimmed, options: [], range: nsRange)
            for match in matches {
                if let url = match.url, let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" {
                    return cleanTrailingPunctuation(url)
                }
            }
        }

        let pattern = #"https?://[^\s\u{3000}<>"'\]）)】]+"#
        if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
            let nsRange = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
            if let match = regex.firstMatch(in: trimmed, options: [], range: nsRange),
               let range = Range(match.range, in: trimmed),
               let url = URL(string: String(trimmed[range])) {
                return cleanTrailingPunctuation(url)
            }
        }

        if trimmed.contains("."), !trimmed.contains(" "),
           let url = URL(string: "https://\(trimmed)"), url.host != nil {
            return url
        }
        return nil
    }

    static func extractAllURLs(from rawText: String) -> [URL] {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        var results: [URL] = []
        var seen = Set<String>()

        func appendUnique(_ url: URL) {
            let clean = cleanTrailingPunctuation(url)
            guard let scheme = clean.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return }
            if seen.insert(clean.absoluteString).inserted {
                results.append(clean)
            }
        }

        if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) {
            let nsRange = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
            for match in detector.matches(in: trimmed, options: [], range: nsRange) {
                if let url = match.url {
                    appendUnique(url)
                }
            }
        }

        let pattern = #"https?://[^\s\u{3000}<>"'\]）)】]+"#
        if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
            let nsRange = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
            for match in regex.matches(in: trimmed, options: [], range: nsRange) {
                if let range = Range(match.range, in: trimmed),
                   let url = URL(string: String(trimmed[range])) {
                    appendUnique(url)
                }
            }
        }

        return results
    }

    static func classify(_ url: URL) -> SourcePlatform {
        let host = (url.host ?? "").lowercased()
        if host.contains("douyin.com") || host.contains("iesdouyin.com") {
            return .douyin
        }
        if host == "x.com" || host.hasSuffix(".x.com")
            || host == "twitter.com" || host.hasSuffix(".twitter.com")
            || host.contains("fxtwitter.com") || host.contains("vxtwitter.com")
            || host == "t.co" {
            return .x
        }
        if host.contains("xiaoheihe.cn") || host.contains("heybox.cn") || host.contains("max-c.com") {
            return .heybox
        }
        if host.contains("coolapk.com") {
            return .coolapk
        }
        if host.contains("xiaohongshu.com") || host.contains("xhslink.com") {
            return .xiaohongshu
        }
        if host.contains("bilibili.com") || host == "b23.tv" || host.hasSuffix(".b23.tv") {
            return .bilibili
        }
        if host == "github.com" || host == "www.github.com" {
            return .github
        }
        return .web
    }

    static func extractBilibiliID(from url: URL) -> (bvid: String?, aid: String?) {
        let str = url.absoluteString
        if let regex = try? NSRegularExpression(pattern: #"(BV[0-9A-Za-z]{10})"#),
           let match = regex.firstMatch(in: str, range: NSRange(str.startIndex..<str.endIndex, in: str)),
           match.numberOfRanges >= 2,
           let r = Range(match.range(at: 1), in: str) {
            return (String(str[r]), nil)
        }
        if let regex = try? NSRegularExpression(pattern: #"(?:/av|aid=)(\d+)"#, options: [.caseInsensitive]),
           let match = regex.firstMatch(in: str, range: NSRange(str.startIndex..<str.endIndex, in: str)),
           match.numberOfRanges >= 2,
           let r = Range(match.range(at: 1), in: str) {
            return (nil, String(str[r]))
        }
        return (nil, nil)
    }

    static func extractGitHubRepo(from url: URL) -> (owner: String, repo: String)? {
        let parts = url.pathComponents.filter { $0 != "/" }
        guard parts.count >= 2 else { return nil }
        let owner = parts[0]
        var repo = parts[1]
        if repo.hasSuffix(".git") { repo = String(repo.dropLast(4)) }
        let reservedOwners = Set(["settings", "explore", "topics", "trending", "notifications", "marketplace", "orgs", "users", "search", "login"])
        guard !owner.isEmpty, !repo.isEmpty, !reservedOwners.contains(owner.lowercased()) else {
            return nil
        }
        return (owner, repo)
    }

    static func extractXiaohongshuNoteID(from url: URL) -> String? {
        let str = url.absoluteString
        for pat in [#"/explore/([0-9a-fA-F]{16,32})"#, #"/discovery/item/([0-9a-fA-F]{16,32})"#, #"note_id=([0-9a-fA-F]{16,32})"#] {
            if let regex = try? NSRegularExpression(pattern: pat, options: [.caseInsensitive]),
               let match = regex.firstMatch(in: str, range: NSRange(str.startIndex..<str.endIndex, in: str)),
               match.numberOfRanges >= 2,
               let r = Range(match.range(at: 1), in: str) {
                return String(str[r])
            }
        }
        return nil
    }

    static func extractTweetID(from url: URL) -> String? {
        let pattern = #"(?:status|statuses)/(\d+)"#
        let str = url.absoluteString
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: str, range: NSRange(str.startIndex..<str.endIndex, in: str)),
              match.numberOfRanges >= 2,
              let range = Range(match.range(at: 1), in: str) else {
            return nil
        }
        return String(str[range])
    }

    static func extractHeyboxLinkID(from url: URL) -> String? {
        let str = url.absoluteString
        let patterns = [
            #"(?:link_id|post_id)=([0-9a-zA-Z_-]+)"#,
            #"/bbs/link/([0-9a-zA-Z_-]+)"#,
            #"/app/bbs/link/([0-9a-zA-Z_-]+)"#
        ]
        for pat in patterns {
            if let regex = try? NSRegularExpression(pattern: pat, options: [.caseInsensitive]),
               let match = regex.firstMatch(in: str, range: NSRange(str.startIndex..<str.endIndex, in: str)),
               match.numberOfRanges >= 2,
               let range = Range(match.range(at: 1), in: str) {
                return String(str[range])
            }
        }
        return nil
    }

    static func extractCoolapkHashtags(from text: String) -> [String] {
        var result: [String] = []
        var seen = Set<String>()
        // Match #topic# style first, then fallback to #tag
        for pattern in [#"(?<!\S)#([^#\n\r]{1,28})#"#, #"#\s*([^\s#@\n\r.,!?;:，。！？；：]+)"#] {
            if let regex = try? NSRegularExpression(pattern: pattern) {
                let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
                for match in regex.matches(in: text, range: nsRange) {
                    guard match.numberOfRanges >= 2, let r = Range(match.range(at: 1), in: text) else { continue }
                    let tag = String(text[r]).trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !tag.isEmpty, tag.count <= 28 else { continue }
                    let lower = tag.lowercased()
                    if seen.insert(lower).inserted {
                        result.append(tag)
                    }
                }
            }
        }
        return result
    }

    static func extractCoolapkFeedID(from url: URL) -> String? {
        let str = url.absoluteString
        let patterns = [
            #"/feed/(\d+)"#,
            #"(?:id|feed_id)=(\d+)"#
        ]
        for pat in patterns {
            if let regex = try? NSRegularExpression(pattern: pat, options: [.caseInsensitive]),
               let match = regex.firstMatch(in: str, range: NSRange(str.startIndex..<str.endIndex, in: str)),
               match.numberOfRanges >= 2,
               let range = Range(match.range(at: 1), in: str) {
                return String(str[range])
            }
        }
        return nil
    }

    static func extractHashtags(from text: String) -> [String] {
        let pattern = #"#\s*([^\s#@\n\r.,!?;:，。！？；：]+)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        var seen = Set<String>()
        var result: [String] = []
        for match in regex.matches(in: text, range: nsRange) {
            guard match.numberOfRanges >= 2, let r = Range(match.range(at: 1), in: text) else { continue }
            let tag = String(text[r]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !tag.isEmpty, tag.count <= 32 else { continue }
            let lowered = tag.lowercased()
            if seen.insert(lowered).inserted {
                result.append(tag)
            }
        }
        return result
    }

    static func cleanDouyinCaption(_ raw: String) -> (cleanBody: String, hashtags: [String]) {
        let tags = extractHashtags(from: raw)
        var body = raw
        let boilerplatePatterns = [
            #"^\d+\.\d+\s+[^\n]*?:/\s*"#,
            #"复制此链接.*$"#,
            #"https?://v\.douyin\.com/\S+"#
        ]
        for pat in boilerplatePatterns {
            if let regex = try? NSRegularExpression(pattern: pat, options: [.anchorsMatchLines]) {
                body = regex.stringByReplacingMatches(
                    in: body,
                    range: NSRange(body.startIndex..<body.endIndex, in: body),
                    withTemplate: ""
                )
            }
        }
        if let tagRegex = try? NSRegularExpression(pattern: #"\s*#\s*[^\s#@\n\r.,!?;:，。！？；：]+"#) {
            body = tagRegex.stringByReplacingMatches(
                in: body,
                range: NSRange(body.startIndex..<body.endIndex, in: body),
                withTemplate: ""
            )
        }
        let cleaned = body.trimmingCharacters(in: .whitespacesAndNewlines)
        return (cleaned.isEmpty ? raw.trimmingCharacters(in: .whitespacesAndNewlines) : cleaned, tags)
    }

    private static func cleanTrailingPunctuation(_ url: URL) -> URL {
        var str = url.absoluteString
        let trimSet = CharacterSet(charactersIn: ".,;:!?\"'<>()[]{}，。；：！？）)】")
        while let last = str.unicodeScalars.last, trimSet.contains(last) {
            str.removeLast()
        }
        return URL(string: str) ?? url
    }
}
