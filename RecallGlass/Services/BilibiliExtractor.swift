import Foundation

/// Lightweight Bilibili card extractor focused on cover, metadata, UP主, description,
/// chapters, and tags without downloading large long-form video streams.
final class BilibiliExtractor {
    private let session: URLSession

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 18
        config.timeoutIntervalForResource = 25
        self.session = URLSession(configuration: config)
    }

    func extract(from inputURL: URL) async throws -> ExtractedPost {
        var resolvedURL = inputURL
        if let host = inputURL.host?.lowercased(), host.contains("b23.tv") {
            resolvedURL = (try? await resolveRedirect(inputURL)) ?? inputURL
        }

        let ids = LinkSanitizer.extractBilibiliID(from: resolvedURL)
        if let bvid = ids.bvid {
            return try await fetchVideoInfo(query: "bvid=\(bvid)", idForCanonical: bvid, sourceURL: inputURL.absoluteString)
        } else if let aid = ids.aid {
            return try await fetchVideoInfo(query: "aid=\(aid)", idForCanonical: "av\(aid)", sourceURL: inputURL.absoluteString)
        }

        // Dynamic / opus / read article fallback
        var webPost = try await WebExtractor().extract(from: resolvedURL)
        webPost.platform = .bilibili
        return webPost
    }

    private func resolveRedirect(_ url: URL) async throws -> URL {
        var req = URLRequest(url: url)
        req.setValue(DouyinParserHelper.mobileSafariUA, forHTTPHeaderField: "User-Agent")
        let (_, resp) = try await session.data(for: req)
        return resp.url ?? url
    }

    private func fetchVideoInfo(query: String, idForCanonical: String, sourceURL: String) async throws -> ExtractedPost {
        guard let viewURL = URL(string: "https://api.bilibili.com/x/web-interface/view?\(query)") else {
            throw ExtractionError.invalidURL
        }

        var req = URLRequest(url: viewURL)
        req.setValue(DouyinParserHelper.mobileSafariUA, forHTTPHeaderField: "User-Agent")
        req.setValue("https://www.bilibili.com/", forHTTPHeaderField: "Referer")
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (root["code"] as? Int) == 0,
              let info = root["data"] as? [String: Any] else {
            throw ExtractionError.emptyPayload("未能获取 B站视频信息")
        }

        let bvid = (info["bvid"] as? String) ?? idForCanonical
        let title = (info["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "B站视频"
        let desc = (info["desc"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let tname = (info["tname"] as? String) ?? ""
        let duration = info["duration"] as? Int ?? 0

        let owner = info["owner"] as? [String: Any] ?? [:]
        let authorName = (owner["name"] as? String) ?? "B站 UP主"
        let avatarURL = normalizeHTTPS(owner["face"] as? String)

        let stat = info["stat"] as? [String: Any] ?? [:]
        let viewCount = stat["view"] as? Int
        let likeCount = stat["like"] as? Int
        let favCount = stat["favorite"] as? Int
        let replyCount = stat["reply"] as? Int

        let picURL = normalizeHTTPS(info["pic"] as? String)
        let dim = info["dimension"] as? [String: Any]
        let width = dim?["width"] as? Int ?? 1280
        let height = dim?["height"] as? Int ?? 720

        var publishedAt: Date?
        if let pub = info["pubdate"] as? TimeInterval, pub > 1_000_000_000 {
            publishedAt = Date(timeIntervalSince1970: pub)
        } else if let pubInt = info["pubdate"] as? Int, pubInt > 1_000_000_000 {
            publishedAt = Date(timeIntervalSince1970: TimeInterval(pubInt))
        }

        var tags = await fetchTags(query: query)
        if !tname.isEmpty && !tags.contains(tname) {
            tags.insert(tname, at: 0)
        }

        // Format readable lightweight summary + description + chapters (without downloading large MP4)
        var bodyParts: [String] = []
        bodyParts.append(title)

        var metaChips: [String] = ["时长 \(formatDuration(duration))"]
        if let v = viewCount { metaChips.append("播放 \(formatCount(v))") }
        if let l = likeCount { metaChips.append("点赞 \(formatCount(l))") }
        if let f = favCount { metaChips.append("收藏 \(formatCount(f))") }
        bodyParts.append(metaChips.joined(separator: " · "))

        if !desc.isEmpty && desc != "-" {
            bodyParts.append("简介：\n\(desc)")
        }

        if let pages = info["pages"] as? [[String: Any]], pages.count > 1 {
            let chapters = pages.prefix(20).enumerated().map { idx, p in
                let partTitle = (p["part"] as? String) ?? "P\(idx + 1)"
                let pDur = formatDuration(p["duration"] as? Int ?? 0)
                return "P\(idx + 1) \(partTitle) (\(pDur))"
            }.joined(separator: "\n")
            bodyParts.append("分P目录（共 \(pages.count) 集）：\n\(chapters)")
        }

        var mediaItems: [MediaAsset] = []
        if let picURL {
            mediaItems.append(MediaAsset(
                kind: .staticImage,
                remoteImageURL: picURL,
                width: width,
                height: height
            ))
        }

        return ExtractedPost(
            platform: .bilibili,
            sourceURL: sourceURL,
            canonicalURL: "https://www.bilibili.com/video/\(bvid)/",
            externalID: bvid,
            title: title,
            bodyText: bodyParts.joined(separator: "\n\n"),
            hashtags: Array(tags.prefix(10)),
            authorName: authorName,
            authorHandle: "",
            authorAvatarURL: avatarURL,
            publishedAt: publishedAt,
            coverURL: picURL,
            coverWidth: width,
            coverHeight: height,
            mediaItems: mediaItems,
            bgmTitle: nil,
            bgmAuthor: nil,
            bgmURL: nil,
            quotedPost: nil,
            likeCount: likeCount,
            collectCount: favCount,
            commentCount: replyCount,
            extractionSource: "BiliAPI"
        )
    }

    private func fetchTags(query: String) async -> [String] {
        guard let url = URL(string: "https://api.bilibili.com/x/tag/archive/tags?\(query)") else { return [] }
        var req = URLRequest(url: url)
        req.setValue(DouyinParserHelper.mobileSafariUA, forHTTPHeaderField: "User-Agent")
        req.setValue("https://www.bilibili.com/", forHTTPHeaderField: "Referer")
        guard let (data, _) = try? await session.data(for: req),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = root["data"] as? [[String: Any]] else {
            return []
        }
        return list.compactMap { $0["tag_name"] as? String }.filter { !$0.isEmpty }
    }

    private func formatDuration(_ seconds: Int) -> String {
        let h = seconds / 3600
        let m = (seconds % 3600) / 60
        let s = seconds % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
    }

    private func formatCount(_ count: Int) -> String {
        if count >= 10_000 {
            return String(format: "%.1f万", Double(count) / 10_000.0)
        }
        return "\(count)"
    }

    private func normalizeHTTPS(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty else { return nil }
        if raw.hasPrefix("//") { return "https:" + raw }
        if raw.hasPrefix("http://") { return "https://" + raw.dropFirst("http://".count) }
        return raw
    }
}
