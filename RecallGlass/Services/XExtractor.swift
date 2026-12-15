import Foundation

final class XExtractor {
    private let session: URLSession

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 18
        config.timeoutIntervalForResource = 30
        self.session = URLSession(configuration: config)
    }

    func extract(from inputURL: URL) async throws -> ExtractedPost {
        var targetURL = inputURL
        if targetURL.host?.lowercased() == "t.co" {
            targetURL = (try? await resolveRedirect(targetURL)) ?? targetURL
        }

        // Non-status X links (e.g. /i/article/, /articles/) fall back smoothly to WebExtractor
        guard let tweetID = LinkSanitizer.extractTweetID(from: targetURL) else {
            await log("未匹配到传统推文 ID，降级网页提取: \(targetURL.absoluteString)", level: .warning)
            var webPost = try await WebExtractor().extract(from: targetURL)
            webPost.platform = .x
            webPost.sourceURL = inputURL.absoluteString
            webPost.extractionSource = "X-WebFallback"
            return webPost
        }

        let endpoints: [(label: String, url: String, isVx: Bool)] = [
            ("FxTwitter-v2", "https://api.fxtwitter.com/2/status/\(tweetID)", false),
            ("FxTwitter", "https://api.fxtwitter.com/i/status/\(tweetID)", false),
            ("VxTwitter", "https://api.vxtwitter.com/i/status/\(tweetID)", true)
        ]

        var errorTrail: [String] = []

        for ep in endpoints {
            guard let apiURL = URL(string: ep.url) else { continue }
            do {
                var req = URLRequest(url: apiURL)
                req.setValue("RecallGlass/2.2 (+https://github.com)", forHTTPHeaderField: "User-Agent")
                req.setValue("application/json", forHTTPHeaderField: "Accept")

                let (data, response) = try await session.data(for: req)
                guard let http = response as? HTTPURLResponse else {
                    let msg = "\(ep.label) 无效 HTTP 响应"
                    errorTrail.append(msg)
                    await log(msg, level: .warning)
                    continue
                }

                guard (200..<300).contains(http.statusCode) else {
                    let detail = extractServerMessage(from: data)
                    let msg = detail.isEmpty
                        ? "\(ep.label) HTTP \(http.statusCode)"
                        : "\(ep.label) HTTP \(http.statusCode) (\(detail))"
                    errorTrail.append(msg)
                    await log("\(msg) · \(ep.url)", level: .warning)
                    continue
                }

                guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    let msg = "\(ep.label) 返回非 JSON 对象"
                    errorTrail.append(msg)
                    await log(msg, level: .warning)
                    continue
                }

                if let statusDict = resolveStatusDict(from: root, isVx: ep.isVx) {
                    await log("\(ep.label) 解析成功 tweetID=\(tweetID)", level: .info)
                    return parseTweetDict(
                        statusDict,
                        tweetID: tweetID,
                        sourceURL: inputURL.absoluteString,
                        isVx: ep.isVx
                    )
                } else {
                    let keys = root.keys.sorted().prefix(6).joined(separator: ",")
                    let msg = "\(ep.label) 缺少推文字段 (keys: \(keys))"
                    errorTrail.append(msg)
                    await log(msg, level: .warning)
                }
            } catch {
                let msg = "\(ep.label): \(error.localizedDescription)"
                errorTrail.append(msg)
                await log(msg, level: .warning)
            }
        }

        // Official Fallback 1: X Syndication API
        if let syndicationPost = await fetchFromSyndication(tweetID: tweetID, sourceURL: inputURL.absoluteString, errorTrail: &errorTrail) {
            return syndicationPost
        }

        // Official Fallback 2: X oEmbed API
        if let oembedPost = await fetchFromOEmbed(tweetID: tweetID, sourceURL: inputURL.absoluteString, errorTrail: &errorTrail) {
            return oembedPost
        }

        // Final Fallback: WebExtractor
        if var webPost = try? await WebExtractor().extract(from: targetURL),
           !webPost.title.isEmpty || !webPost.bodyText.isEmpty {
            await log("第三方与官方接口均失败，已降级 WebExtractor 成功提取", level: .warning)
            webPost.platform = .x
            webPost.sourceURL = inputURL.absoluteString
            webPost.externalID = tweetID
            webPost.extractionSource = "X-WebFallback"
            return webPost
        }

        let summary = errorTrail.isEmpty ? "X 解析接口全部不可用" : errorTrail.joined(separator: " | ")
        await log("X 解析全部失败: \(summary)", level: .error)
        throw ExtractionError.networkFailure(summary)
    }

    private func resolveStatusDict(from root: [String: Any], isVx: Bool) -> [String: Any]? {
        if let nested = (root["status"] as? [String: Any]) ?? (root["tweet"] as? [String: Any]) {
            return nested
        }
        // VxTwitter returns a flat top-level JSON object without a `tweet` / `status` wrapper
        if isVx, (root["tweetID"] != nil || root["text"] != nil || root["user_name"] != nil || root["media_extended"] != nil) {
            return root
        }
        return nil
    }

    private func fetchFromSyndication(
        tweetID: String,
        sourceURL: String,
        errorTrail: inout [String]
    ) async -> ExtractedPost? {
        let ep = "https://cdn.syndication.twimg.com/tweet-result?id=\(tweetID)&lang=zh-cn&token=a"
        guard let url = URL(string: ep) else { return nil }
        do {
            var req = URLRequest(url: url)
            req.setValue(DouyinParserHelper.mobileSafariUA, forHTTPHeaderField: "User-Agent")
            let (data, response) = try await session.data(for: req)
            guard let http = response as? HTTPURLResponse else { return nil }
            guard (200..<300).contains(http.statusCode) else {
                let msg = "X-Syndication HTTP \(http.statusCode)"
                errorTrail.append(msg)
                await log(msg, level: .warning)
                return nil
            }
            guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return nil
            }
            let text = ((root["text"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let user = root["user"] as? [String: Any] ?? [:]
            let authorName = (user["name"] as? String) ?? "X 用户"
            let screenName = (user["screen_name"] as? String) ?? ""
            let avatarURL = user["profile_image_url_https"] as? String

            var mediaItems: [MediaAsset] = []
            var coverURL: String?
            var coverWidth: Int?
            var coverHeight: Int?

            if let photos = root["photos"] as? [[String: Any]] {
                for photo in photos {
                    guard let photoURL = photo["url"] as? String, !photoURL.isEmpty else { continue }
                    let w = photo["width"] as? Int
                    let h = photo["height"] as? Int
                    mediaItems.append(MediaAsset(kind: .staticImage, remoteImageURL: photoURL, width: w, height: h))
                    if coverURL == nil { coverURL = photoURL; coverWidth = w; coverHeight = h }
                }
            } else if let details = root["mediaDetails"] as? [[String: Any]] {
                for item in details {
                    let type = (item["type"] as? String)?.lowercased() ?? "photo"
                    let thumb = item["media_url_https"] as? String
                    let orig = item["original_info"] as? [String: Any]
                    let w = orig?["width"] as? Int
                    let h = orig?["height"] as? Int
                    if type == "photo", let thumb {
                        mediaItems.append(MediaAsset(kind: .staticImage, remoteImageURL: thumb, width: w, height: h))
                        if coverURL == nil { coverURL = thumb; coverWidth = w; coverHeight = h }
                    } else if type == "video" || type == "animated_gif" {
                        let variants = (item["video_info"] as? [String: Any])?["variants"] as? [[String: Any]] ?? []
                        let bestMP4 = variants
                            .filter { ($0["content_type"] as? String) == "video/mp4" }
                            .max { ($0["bitrate"] as? Int ?? 0) < ($1["bitrate"] as? Int ?? 0) }
                        let videoURL = bestMP4?["url"] as? String
                        let kind: MediaKind = (type == "animated_gif") ? .livePhoto : .video
                        mediaItems.append(MediaAsset(kind: kind, remoteImageURL: thumb, remoteVideoURL: videoURL, width: w, height: h))
                        if coverURL == nil { coverURL = thumb; coverWidth = w; coverHeight = h }
                    }
                }
            }

            guard !text.isEmpty || !mediaItems.isEmpty else {
                errorTrail.append("X-Syndication 返回空正文")
                return nil
            }

            await log("X-Syndication 官方降级成功 tweetID=\(tweetID)", level: .info)
            let firstLine = text.components(separatedBy: .newlines).first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let title = firstLine.isEmpty ? "\(authorName) (@\(screenName))" : String(firstLine.prefix(64))

            return ExtractedPost(
                platform: .x,
                sourceURL: sourceURL,
                canonicalURL: "https://x.com/i/status/\(tweetID)",
                externalID: tweetID,
                title: title,
                bodyText: text,
                hashtags: [],
                authorName: authorName,
                authorHandle: screenName,
                authorAvatarURL: avatarURL,
                publishedAt: nil,
                coverURL: coverURL,
                coverWidth: coverWidth,
                coverHeight: coverHeight,
                mediaItems: mediaItems,
                bgmTitle: nil,
                bgmAuthor: nil,
                bgmURL: nil,
                quotedPost: nil,
                likeCount: root["favorite_count"] as? Int,
                collectCount: nil,
                commentCount: root["conversation_count"] as? Int,
                extractionSource: "X-Syndication"
            )
        } catch {
            let msg = "X-Syndication: \(error.localizedDescription)"
            errorTrail.append(msg)
            await log(msg, level: .warning)
            return nil
        }
    }

    private func fetchFromOEmbed(
        tweetID: String,
        sourceURL: String,
        errorTrail: inout [String]
    ) async -> ExtractedPost? {
        let encoded = "https://x.com/i/status/\(tweetID)"
        guard let url = URL(string: "https://publish.twitter.com/oembed?url=\(encoded)&omit_script=true") else {
            return nil
        }
        do {
            var req = URLRequest(url: url)
            req.setValue(DouyinParserHelper.mobileSafariUA, forHTTPHeaderField: "User-Agent")
            let (data, response) = try await session.data(for: req)
            guard let http = response as? HTTPURLResponse else { return nil }
            guard (200..<300).contains(http.statusCode) else {
                let msg = "X-oEmbed HTTP \(http.statusCode)"
                errorTrail.append(msg)
                await log(msg, level: .warning)
                return nil
            }
            guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
            let authorName = (root["author_name"] as? String) ?? "X 用户"
            let html = (root["html"] as? String) ?? ""
            let plainText = stripHTML(html)
            guard !plainText.isEmpty else { return nil }

            await log("X-oEmbed 官方降级成功 tweetID=\(tweetID)", level: .info)
            let firstLine = plainText.components(separatedBy: .newlines).first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let title = firstLine.isEmpty ? authorName : String(firstLine.prefix(64))

            return ExtractedPost(
                platform: .x,
                sourceURL: sourceURL,
                canonicalURL: encoded,
                externalID: tweetID,
                title: title,
                bodyText: plainText,
                hashtags: [],
                authorName: authorName,
                authorHandle: "",
                authorAvatarURL: nil,
                publishedAt: nil,
                coverURL: nil,
                coverWidth: nil,
                coverHeight: nil,
                mediaItems: [],
                bgmTitle: nil,
                bgmAuthor: nil,
                bgmURL: nil,
                quotedPost: nil,
                likeCount: nil,
                collectCount: nil,
                commentCount: nil,
                extractionSource: "X-oEmbed"
            )
        } catch {
            let msg = "X-oEmbed: \(error.localizedDescription)"
            errorTrail.append(msg)
            await log(msg, level: .warning)
            return nil
        }
    }

    private func resolveRedirect(_ url: URL) async throws -> URL {
        var req = URLRequest(url: url)
        req.setValue("RecallGlass/2.2", forHTTPHeaderField: "User-Agent")
        let (_, response) = try await session.data(for: req)
        return response.url ?? url
    }

    private func extractServerMessage(from data: Data) -> String {
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let msg = json["message"] as? String, !msg.isEmpty { return String(msg.prefix(60)) }
            if let err = json["error"] as? String, !err.isEmpty { return String(err.prefix(60)) }
        }
        if let raw = String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !raw.isEmpty,
           !raw.lowercased().hasPrefix("<!doctype"),
           !raw.lowercased().hasPrefix("<html") {
            return String(raw.prefix(60))
        }
        return ""
    }

    private func stripHTML(_ html: String) -> String {
        var text = html.replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: .regularExpression)
        text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        text = text
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&mdash;", with: "—")
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func log(_ message: String, level: DebugLogStore.Level = .info) async {
        await MainActor.run {
            DebugLogStore.shared.log(message, category: "XExtractor", level: level)
        }
    }

    private func parseTweetDict(
        _ dict: [String: Any],
        tweetID: String,
        sourceURL: String,
        isVx: Bool
    ) -> ExtractedPost {
        let canonical = (dict["url"] as? String) ?? "https://x.com/i/status/\(tweetID)"
        let rawText = (dict["text"] as? String) ?? ""
        let cleanText = rawText.trimmingCharacters(in: .whitespacesAndNewlines)

        let author = dict["author"] as? [String: Any] ?? [:]
        let authorName = (author["name"] as? String)
            ?? (dict["user_name"] as? String)
            ?? "X 用户"
        let screenName = (author["screen_name"] as? String)
            ?? (dict["user_screen_name"] as? String)
            ?? ""
        let avatarURL = (author["avatar_url"] as? String)
            ?? (dict["user_profile_image_url"] as? String)

        var publishedAt: Date?
        if let ts = dict["created_timestamp"] as? TimeInterval {
            publishedAt = Date(timeIntervalSince1970: ts)
        } else if let tsInt = dict["created_timestamp"] as? Int {
            publishedAt = Date(timeIntervalSince1970: TimeInterval(tsInt))
        } else if let epoch = dict["date_epoch"] as? TimeInterval {
            publishedAt = Date(timeIntervalSince1970: epoch)
        } else if let epochInt = dict["date_epoch"] as? Int {
            publishedAt = Date(timeIntervalSince1970: TimeInterval(epochInt))
        }

        var mediaItems: [MediaAsset] = []
        var coverURL: String?
        var coverWidth: Int?
        var coverHeight: Int?

        if let media = dict["media"] as? [String: Any] {
            if let photos = media["photos"] as? [[String: Any]] {
                for photo in photos {
                    guard let photoURL = photo["url"] as? String, !photoURL.isEmpty else { continue }
                    let w = photo["width"] as? Int
                    let h = photo["height"] as? Int
                    mediaItems.append(MediaAsset(kind: .staticImage, remoteImageURL: photoURL, width: w, height: h))
                    if coverURL == nil { coverURL = photoURL; coverWidth = w; coverHeight = h }
                }
            }
            if let videos = media["videos"] as? [[String: Any]] {
                for video in videos {
                    guard let videoURL = video["url"] as? String, !videoURL.isEmpty else { continue }
                    let thumb = video["thumbnail_url"] as? String
                    let w = video["width"] as? Int
                    let h = video["height"] as? Int
                    let dur = video["duration"] as? Double
                    let vType = (video["type"] as? String)?.lowercased() ?? "video"
                    let kind: MediaKind = (vType == "gif") ? .livePhoto : .video
                    mediaItems.append(MediaAsset(kind: kind, remoteImageURL: thumb, remoteVideoURL: videoURL, width: w, height: h, duration: dur))
                    if coverURL == nil { coverURL = thumb; coverWidth = w; coverHeight = h }
                }
            }
        } else if let mediaExtended = dict["media_extended"] as? [[String: Any]] {
            for item in mediaExtended {
                let type = (item["type"] as? String)?.lowercased() ?? "image"
                let url = item["url"] as? String
                let thumb = item["thumbnail_url"] as? String
                let size = item["size"] as? [String: Any]
                let w = size?["width"] as? Int
                let h = size?["height"] as? Int
                if type == "image", let url {
                    mediaItems.append(MediaAsset(kind: .staticImage, remoteImageURL: url, width: w, height: h))
                    if coverURL == nil { coverURL = url; coverWidth = w; coverHeight = h }
                } else if (type == "video" || type == "gif"), let url {
                    let kind: MediaKind = (type == "gif") ? .livePhoto : .video
                    mediaItems.append(MediaAsset(kind: kind, remoteImageURL: thumb, remoteVideoURL: url, width: w, height: h))
                    if coverURL == nil { coverURL = thumb; coverWidth = w; coverHeight = h }
                }
            }
        }

        var quoted: QuotedPost?
        if let q = dict["quote"] as? [String: Any] {
            let qa = q["author"] as? [String: Any] ?? [:]
            quoted = QuotedPost(
                authorName: (qa["name"] as? String) ?? "引用作者",
                authorHandle: (qa["screen_name"] as? String) ?? "",
                authorAvatarURL: qa["avatar_url"] as? String,
                text: (q["text"] as? String) ?? "",
                url: q["url"] as? String
            )
        }

        let firstLine = cleanText.components(separatedBy: .newlines).first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let title = firstLine.isEmpty ? "\(authorName) (@\(screenName))" : String(firstLine.prefix(64))

        return ExtractedPost(
            platform: .x,
            sourceURL: sourceURL,
            canonicalURL: canonical,
            externalID: tweetID,
            title: title,
            bodyText: cleanText,
            hashtags: [],
            authorName: authorName,
            authorHandle: screenName,
            authorAvatarURL: avatarURL,
            publishedAt: publishedAt,
            coverURL: coverURL,
            coverWidth: coverWidth,
            coverHeight: coverHeight,
            mediaItems: mediaItems,
            bgmTitle: nil,
            bgmAuthor: nil,
            bgmURL: nil,
            quotedPost: quoted,
            likeCount: dict["likes"] as? Int,
            collectCount: dict["bookmarks"] as? Int,
            commentCount: dict["replies"] as? Int,
            extractionSource: isVx ? "VxTwitter" : "FxTwitter"
        )
    }
}
