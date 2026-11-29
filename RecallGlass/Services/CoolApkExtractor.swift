import Foundation

final class CoolApkExtractor {
    private let session: URLSession

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 18
        config.timeoutIntervalForResource = 30
        config.httpCookieStorage = HTTPCookieStorage.shared
        self.session = URLSession(configuration: config)
    }

    func extract(from inputURL: URL) async throws -> ExtractedPost {
        // Direct SSR fetch preserving `?s=...` share token
        if let ssrPost = try? await fetchSSR(url: inputURL),
           (!ssrPost.bodyText.isEmpty || !ssrPost.mediaItems.isEmpty) {
            return ssrPost
        }

        // WebView fallback if SSR returned an unexpected error or challenge
        return try await CommunityWebExtractor.shared.extract(
            url: inputURL,
            platform: .coolapk,
            sourceURL: inputURL.absoluteString
        )
    }

    private func fetchSSR(url: URL) async throws -> ExtractedPost? {
        var req = URLRequest(url: url)
        req.setValue(DouyinParserHelper.mobileSafariUA, forHTTPHeaderField: "User-Agent")
        req.setValue("zh-CN,zh;q=0.9", forHTTPHeaderField: "Accept-Language")
        req.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")

        let (data, response) = try await session.data(for: req)
        let finalURL = response.url ?? url
        guard let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              let html = String(data: data, encoding: .utf8),
              !html.isEmpty else {
            return nil
        }

        let feedID = LinkSanitizer.extractCoolapkFeedID(from: finalURL)
            ?? LinkSanitizer.extractCoolapkFeedID(from: url)
            ?? finalURL.absoluteString

        // Author & title from <title>... 来自 {author} - 酷安</title> and userinfo block
        let rawTitle = extractFirst(pattern: #"<title[^>]*>(.*?)</title>"#, in: html) ?? ""
        var authorName = "酷安用户"
        if let fromMatch = extractFirst(pattern: #"来自\s+([^\-<]+?)\s*-\s*酷安"#, in: rawTitle) {
            authorName = decodeEntities(fromMatch).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if authorName == "酷安用户",
           let nickMatch = extractFirst(pattern: #"class="[^"]*userinfo[^"]*"[\s\S]{0,600}?<p[^>]*>([^<]+)</p>"#, in: html) {
            let trimmed = decodeEntities(nickMatch).trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { authorName = trimmed }
        }

        let avatarRaw = extractFirst(pattern: #"<img[^>]+src="([^"]*avatar\.coolapk\.com[^"]+)"#, in: html)
        let avatarURL = normalizeURL(avatarRaw)

        // Full body text inside <div class="feed-message"...>...</div>
        var bodyText = ""
        if let msgBlock = extractFirst(pattern: #"<div\s+class="feed-message"[^>]*>(.*?)</div>"#, in: html) {
            bodyText = cleanCoolapkHTML(msgBlock)
        }

        // All <img class="message-image" ... src="...">
        var mediaItems: [MediaAsset] = []
        var seenURLs = Set<String>()
        let imgTagPattern = #"<img[^>]*class="[^"]*message-image[^"]*"[^>]*>"#
        if let tagRegex = try? NSRegularExpression(pattern: imgTagPattern, options: [.caseInsensitive]) {
            let nsRange = NSRange(html.startIndex..<html.endIndex, in: html)
            for match in tagRegex.matches(in: html, range: nsRange) {
                guard let r = Range(match.range, in: html) else { continue }
                let tagStr = String(html[r])
                guard let srcRaw = extractFirst(pattern: #"\bsrc="([^"]+)""#, in: tagStr),
                      let fullSrc = normalizeURL(srcRaw) else {
                    continue
                }
                let origURL = stripThumbnailSuffix(fullSrc)
                guard seenURLs.insert(origURL).inserted else { continue }
                let dims = parseDimensions(from: origURL)
                mediaItems.append(MediaAsset(
                    kind: .staticImage,
                    remoteImageURL: origURL,
                    width: dims?.width,
                    height: dims?.height
                ))
            }
        }

        guard !bodyText.isEmpty || !mediaItems.isEmpty else { return nil }

        let hashtags = LinkSanitizer.extractCoolapkHashtags(from: bodyText)
        let firstLine = bodyText.components(separatedBy: .newlines).first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let title = !firstLine.isEmpty ? String(firstLine.prefix(64)) : "\(authorName) 的酷安动态"

        return ExtractedPost(
            platform: .coolapk,
            sourceURL: url.absoluteString,
            canonicalURL: finalURL.absoluteString,
            externalID: feedID,
            title: title,
            bodyText: bodyText,
            hashtags: hashtags,
            authorName: authorName,
            authorHandle: "",
            authorAvatarURL: avatarURL,
            publishedAt: nil,
            coverURL: mediaItems.first?.remoteImageURL,
            coverWidth: mediaItems.first?.width ?? 4,
            coverHeight: mediaItems.first?.height ?? 3,
            mediaItems: mediaItems,
            bgmTitle: nil,
            bgmAuthor: nil,
            bgmURL: nil,
            quotedPost: nil,
            likeCount: nil,
            collectCount: nil,
            commentCount: nil,
            extractionSource: "CoolApkSSR"
        )
    }

    private func cleanCoolapkHTML(_ raw: String) -> String {
        var text = raw.replacingOccurrences(of: "<!--break-->", with: "")
        text = text.replacingOccurrences(of: #"<br\s*/?>"#, with: "\n", options: .regularExpression)
        text = text.replacingOccurrences(of: "</p>", with: "\n", options: .caseInsensitive)
        if let stripTags = try? NSRegularExpression(pattern: "<[^>]+>") {
            text = stripTags.stringByReplacingMatches(
                in: text,
                range: NSRange(text.startIndex..<text.endIndex, in: text),
                withTemplate: ""
            )
        }
        text = decodeEntities(text)
        let lines = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        return lines.joined(separator: "\n")
            .replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func stripThumbnailSuffix(_ url: String) -> String {
        for suffix in [".m.jpg", ".s.jpg", ".t.jpg", ".n.jpg"] {
            if url.hasSuffix(suffix) {
                return String(url.dropLast(suffix.count))
            }
        }
        return url
    }

    private func parseDimensions(from url: String) -> (width: Int, height: Int)? {
        guard let regex = try? NSRegularExpression(pattern: #"@(\d+)x(\d+)"#),
              let match = regex.firstMatch(in: url, range: NSRange(url.startIndex..<url.endIndex, in: url)),
              match.numberOfRanges >= 3,
              let wr = Range(match.range(at: 1), in: url),
              let hr = Range(match.range(at: 2), in: url),
              let w = Int(url[wr]), let h = Int(url[hr]), w > 0, h > 0 else {
            return nil
        }
        return (w, h)
    }

    private func normalizeURL(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix("//") { return "https:" + trimmed }
        if trimmed.hasPrefix("http://") { return "https://" + trimmed.dropFirst("http://".count) }
        return trimmed.hasPrefix("https://") ? trimmed : nil
    }

    private func extractFirst(pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..<text.endIndex, in: text)),
              match.numberOfRanges >= 2,
              let r = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return String(text[r])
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
