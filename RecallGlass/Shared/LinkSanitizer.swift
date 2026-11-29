import Foundation

enum SourcePlatform: String, Codable, CaseIterable, Hashable {
    case douyin
    case x
    case heybox
    case coolapk
    case web

    var displayName: String {
        switch self {
        case .douyin: return "抖音"
        case .x: return "X"
        case .heybox: return "小黑盒"
        case .coolapk: return "酷安"
        case .web: return "网页"
        }
    }

    var systemIcon: String {
        switch self {
        case .douyin: return "play.rectangle.on.rectangle"
        case .x: return "bubble.left.and.text.bubble.right"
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
        return .web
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
