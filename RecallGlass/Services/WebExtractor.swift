import Foundation

final class WebExtractor {
    private let session: URLSession

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 18
        config.timeoutIntervalForResource = 25
        self.session = URLSession(configuration: config)
    }

    func extract(from inputURL: URL) async throws -> ExtractedPost {
        var req = URLRequest(url: inputURL)
        req.setValue(DouyinParserHelper.mobileSafariUA, forHTTPHeaderField: "User-Agent")
        req.setValue("zh-CN,zh;q=0.9,en;q=0.8", forHTTPHeaderField: "Accept-Language")

        let (data, response) = try await session.data(for: req)
        let finalURL = response.url ?? inputURL
        let html = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1)
            ?? ""

        guard !html.isEmpty else {
            throw ExtractionError.emptyPayload("网页返回内容为空")
        }

        let ogTitle = extractMeta(property: "og:title", in: html)
            ?? extractTag(name: "title", in: html)
            ?? (finalURL.host ?? "网页收藏")
        let ogDesc = extractMeta(property: "og:description", in: html)
            ?? extractMeta(name: "description", in: html)
            ?? ""
        let ogImage = extractMeta(property: "og:image", in: html)
        let siteName = extractMeta(property: "og:site_name", in: html)
            ?? (finalURL.host ?? "网页")

        let paragraphs = extractReadableParagraphs(from: html)
        let body = paragraphs.isEmpty ? decodeEntities(ogDesc) : paragraphs.joined(separator: "\n\n")

        var mediaItems: [MediaAsset] = []
        if let ogImage, let resolvedImg = URL(string: ogImage, relativeTo: finalURL)?.absoluteString {
            mediaItems.append(MediaAsset(kind: .staticImage, remoteImageURL: resolvedImg))
        }

        return ExtractedPost(
            platform: .web,
            sourceURL: inputURL.absoluteString,
            canonicalURL: finalURL.absoluteString,
            externalID: finalURL.absoluteString,
            title: decodeEntities(ogTitle).trimmingCharacters(in: .whitespacesAndNewlines),
            bodyText: body.trimmingCharacters(in: .whitespacesAndNewlines),
            hashtags: [],
            authorName: decodeEntities(siteName),
            authorHandle: finalURL.host ?? "",
            authorAvatarURL: nil,
            publishedAt: nil,
            coverURL: mediaItems.first?.remoteImageURL,
            coverWidth: 4,
            coverHeight: 3,
            mediaItems: mediaItems,
            bgmTitle: nil,
            bgmAuthor: nil,
            bgmURL: nil,
            quotedPost: nil,
            likeCount: nil,
            collectCount: nil,
            commentCount: nil,
            extractionSource: "WebHTML"
        )
    }

    private func extractMeta(property: String, in html: String) -> String? {
        let p = NSRegularExpression.escapedPattern(for: property)
        let patterns = [
            "<meta[^>]+property=[\"']\(p)[\"'][^>]+content=[\"']([^\"']+)[\"']",
            "<meta[^>]+content=[\"']([^\"']+)[\"'][^>]+property=[\"']\(p)[\"']"
        ]
        return firstMatch(patterns: patterns, in: html)
    }

    private func extractMeta(name: String, in html: String) -> String? {
        let p = NSRegularExpression.escapedPattern(for: name)
        let patterns = [
            "<meta[^>]+name=[\"']\(p)[\"'][^>]+content=[\"']([^\"']+)[\"']",
            "<meta[^>]+content=[\"']([^\"']+)[\"'][^>]+name=[\"']\(p)[\"']"
        ]
        return firstMatch(patterns: patterns, in: html)
    }

    private func extractTag(name: String, in html: String) -> String? {
        firstMatch(patterns: ["<\(name)[^>]*>(.*?)</\(name)>"], in: html)
    }

    private func firstMatch(patterns: [String], in html: String) -> String? {
        let range = NSRange(html.startIndex..<html.endIndex, in: html)
        for pat in patterns {
            if let regex = try? NSRegularExpression(pattern: pat, options: [.caseInsensitive, .dotMatchesLineSeparators]),
               let match = regex.firstMatch(in: html, range: range),
               match.numberOfRanges >= 2,
               let r = Range(match.range(at: 1), in: html) {
                let text = String(html[r]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty { return text }
            }
        }
        return nil
    }

    private func extractReadableParagraphs(from html: String) -> [String] {
        var cleaned = html
        for tag in ["script", "style", "noscript", "nav", "header", "footer"] {
            if let rx = try? NSRegularExpression(pattern: "<\(tag)[^>]*>.*?</\(tag)>", options: [.caseInsensitive, .dotMatchesLineSeparators]) {
                cleaned = rx.stringByReplacingMatches(in: cleaned, range: NSRange(cleaned.startIndex..<cleaned.endIndex, in: cleaned), withTemplate: "")
            }
        }
        guard let pRegex = try? NSRegularExpression(pattern: "<(?:p|h1|h2|h3|blockquote|li)[^>]*>(.*?)</(?:p|h1|h2|h3|blockquote|li)>", options: [.caseInsensitive, .dotMatchesLineSeparators]) else {
            return []
        }
        let stripTags = try? NSRegularExpression(pattern: "<[^>]+>", options: [])
        var results: [String] = []
        let nsRange = NSRange(cleaned.startIndex..<cleaned.endIndex, in: cleaned)
        for match in pRegex.matches(in: cleaned, range: nsRange) {
            guard match.numberOfRanges >= 2, let r = Range(match.range(at: 1), in: cleaned) else { continue }
            var text = String(cleaned[r])
            if let stripTags {
                text = stripTags.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..<text.endIndex, in: text), withTemplate: "")
            }
            text = decodeEntities(text).trimmingCharacters(in: .whitespacesAndNewlines)
            if text.count >= 8 {
                results.append(text)
            }
            if results.count >= 40 { break }
        }
        return results
    }

    private func decodeEntities(_ str: String) -> String {
        str.replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&nbsp;", with: " ")
    }
}
