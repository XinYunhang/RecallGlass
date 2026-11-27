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

        guard let tweetID = LinkSanitizer.extractTweetID(from: targetURL) else {
            throw ExtractionError.emptyPayload("未识别到 X 推文 ID")
        }

        let endpoints = [
            "https://api.fxtwitter.com/2/status/\(tweetID)",
            "https://api.fxtwitter.com/i/status/\(tweetID)",
            "https://api.vxtwitter.com/i/status/\(tweetID)"
        ]

        var lastError = "FxTwitter API 暂不可用"
        for ep in endpoints {
            guard let apiURL = URL(string: ep) else { continue }
            do {
                var req = URLRequest(url: apiURL)
                req.setValue("RecallGlass/1.0 (+https://github.com)", forHTTPHeaderField: "User-Agent")
                req.setValue("application/json", forHTTPHeaderField: "Accept")

                let (data, response) = try await session.data(for: req)
                guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                    continue
                }
                guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    continue
                }

                if let statusDict = (root["status"] as? [String: Any]) ?? (root["tweet"] as? [String: Any]) {
                    return parseTweetDict(
                        statusDict,
                        tweetID: tweetID,
                        sourceURL: inputURL.absoluteString,
                        isVx: ep.contains("vxtwitter")
                    )
                }
            } catch {
                lastError = error.localizedDescription
            }
        }

        throw ExtractionError.networkFailure(lastError)
    }

    private func resolveRedirect(_ url: URL) async throws -> URL {
        var req = URLRequest(url: url)
        req.setValue("RecallGlass/1.0", forHTTPHeaderField: "User-Agent")
        let (_, response) = try await session.data(for: req)
        return response.url ?? url
    }

    private func parseTweetDict(
        _ dict: [String: Any],
        tweetID: String,
        sourceURL: String,
        isVx: Bool
    ) -> ExtractedPost {
        let canonical = (dict["url"] as? String) ?? "https://x.com/i/status/\(tweetID)"

        // Clean text (prefer FxTwitter's already t.co-stripped `text`)
        let rawText = (dict["text"] as? String) ?? ""
        let cleanText = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        let hashtags = LinkSanitizer.extractHashtags(from: cleanText)

        // Author
        let author = dict["author"] as? [String: Any] ?? [:]
        let authorName = (author["name"] as? String)
            ?? (dict["user_name"] as? String)
            ?? "X 用户"
        let screenName = (author["screen_name"] as? String)
            ?? (dict["user_screen_name"] as? String)
            ?? ""
        let avatarURL = (author["avatar_url"] as? String)
            ?? (dict["user_profile_image_url"] as? String)

        // Timestamp
        var publishedAt: Date?
        if let ts = dict["created_timestamp"] as? TimeInterval {
            publishedAt = Date(timeIntervalSince1970: ts)
        } else if let tsInt = dict["created_timestamp"] as? Int {
            publishedAt = Date(timeIntervalSince1970: TimeInterval(tsInt))
        }

        // Media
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
                    mediaItems.append(MediaAsset(
                        kind: .staticImage,
                        remoteImageURL: photoURL,
                        width: w,
                        height: h
                    ))
                    if coverURL == nil {
                        coverURL = photoURL
                        coverWidth = w
                        coverHeight = h
                    }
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
                    // X GIFs behave like silent looping dynamic photos!
                    let kind: MediaKind = (vType == "gif") ? .livePhoto : .video
                    mediaItems.append(MediaAsset(
                        kind: kind,
                        remoteImageURL: thumb,
                        remoteVideoURL: videoURL,
                        width: w,
                        height: h,
                        duration: dur
                    ))
                    if coverURL == nil {
                        coverURL = thumb
                        coverWidth = w
                        coverHeight = h
                    }
                }
            }
        } else if let mediaExtended = dict["media_extended"] as? [[String: Any]] {
            // vxTwitter fallback structure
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

        // Quoted tweet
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
            hashtags: hashtags,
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
