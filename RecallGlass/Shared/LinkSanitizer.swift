import Foundation

enum SourcePlatform: String, Codable, CaseIterable, Hashable {
    case douyin
    case x
    case web

    var displayName: String {
        switch self {
        case .douyin: return "抖音"
        case .x: return "X"
        case .web: return "网页"
        }
    }

    var systemIcon: String {
        switch self {
        case .douyin: return "play.rectangle.on.rectangle"
        case .x: return "bubble.left.and.text.bubble.right"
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

    static func extractHashtags(from text: String) -> [String] {
        // Handles both `#tag` and Douyin share copy style `# tag`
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
        // Remove Douyin share boilerplate if user passed full share text directly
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
        // Strip inline `#tag` tokens from body so they render cleanly as clickable pills below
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
