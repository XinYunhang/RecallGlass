import Foundation

enum DouyinParserHelper {
    static let mobileSafariUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Mobile/15E148 Safari/604.1"
    static let androidMobileUA = "Mozilla/5.0 (Linux; Android 13; 2210132C Build/TKQ1.220829.002) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/123.0.0.0 Mobile Safari/537.36"

    static func extractAwemeIDAndRoute(from url: URL) -> (awemeID: String, route: String)? {
        let str = url.absoluteString
        let patterns: [(String, String)] = [
            (#"/share/slides/(\d+)"#, "slides"),
            (#"/share/note/(\d+)"#, "note"),
            (#"/share/video/(\d+)"#, "video"),
            (#"/slides/(\d+)"#, "slides"),
            (#"/note/(\d+)"#, "note"),
            (#"/video/(\d+)"#, "video"),
            (#"modal_id=(\d+)"#, "video")
        ]
        for (pattern, route) in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
               let match = regex.firstMatch(in: str, range: NSRange(str.startIndex..<str.endIndex, in: str)),
               match.numberOfRanges >= 2,
               let r = Range(match.range(at: 1), in: str) {
                return (String(str[r]), route)
            }
        }
        return nil
    }

    static func extractJSONAssignment(marker: String, in html: String) -> [String: Any]? {
        guard let markerRange = html.range(of: marker) else { return nil }
        let tail = html[markerRange.upperBound...]
        guard let braceStart = tail.firstIndex(of: "{") else { return nil }

        var depth = 0
        var inString = false
        var isEscaped = false
        var idx = braceStart

        while idx < html.endIndex {
            let ch = html[idx]
            if isEscaped {
                isEscaped = false
            } else if ch == "\\" && inString {
                isEscaped = true
            } else if ch == "\"" {
                inString.toggle()
            } else if !inString {
                if ch == "{" {
                    depth += 1
                } else if ch == "}" {
                    depth -= 1
                    if depth == 0 {
                        let jsonSlice = String(html[braceStart...idx])
                        if let data = jsonSlice.data(using: .utf8),
                           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                            return obj
                        }
                        return nil
                    }
                }
            }
            idx = html.index(after: idx)
        }
        return nil
    }

    static func findAwemeDictionary(in root: Any) -> [String: Any]? {
        if let dict = root as? [String: Any] {
            if let details = dict["aweme_details"] as? [[String: Any]], let first = details.first,
               isUsableAweme(first) {
                return first
            }
            if let items = dict["item_list"] as? [[String: Any]], let first = items.first,
               isUsableAweme(first) {
                return first
            }
            if let detail = dict["aweme_detail"] as? [String: Any], isUsableAweme(detail) {
                return detail
            }
            if isUsableAweme(dict) {
                return dict
            }
            for value in dict.values {
                if let found = findAwemeDictionary(in: value) {
                    return found
                }
            }
        } else if let array = root as? [Any] {
            for element in array {
                if let found = findAwemeDictionary(in: element) {
                    return found
                }
            }
        }
        return nil
    }

    private static func isUsableAweme(_ dict: [String: Any]) -> Bool {
        guard let awemeID = dict["aweme_id"] as? String, !awemeID.isEmpty else {
            return false
        }
        let hasImages = (dict["images"] as? [Any])?.isEmpty == false
        let hasPlayAddr = ((dict["video"] as? [String: Any])?["play_addr"] as? [String: Any]) != nil
        let hasDesc = (dict["desc"] as? String) != nil || (dict["caption"] as? String) != nil
        return hasImages || hasPlayAddr || hasDesc
    }

    static func parseAweme(
        _ aweme: [String: Any],
        sourceURL: String,
        canonicalURL: String,
        extractionSource: String
    ) -> ExtractedPost? {
        let awemeID = (aweme["aweme_id"] as? String) ?? ""
        let rawDesc = (aweme["desc"] as? String)
            ?? (aweme["caption"] as? String)
            ?? (aweme["preview_title"] as? String)
            ?? ""

        let cleaned = LinkSanitizer.cleanDouyinCaption(rawDesc)
        var hashtags = cleaned.hashtags
        var seenTags = Set(hashtags.map { $0.lowercased() })

        if let chaList = aweme["cha_list"] as? [[String: Any]] {
            for cha in chaList {
                if let name = cha["cha_name"] as? String, !name.isEmpty {
                    let lower = name.lowercased()
                    if seenTags.insert(lower).inserted {
                        hashtags.append(name)
                    }
                }
            }
        }
        if let textExtra = aweme["text_extra"] as? [[String: Any]] {
            for extra in textExtra {
                if let name = extra["hashtag_name"] as? String, !name.isEmpty {
                    let lower = name.lowercased()
                    if seenTags.insert(lower).inserted {
                        hashtags.append(name)
                    }
                }
            }
        }

        let author = aweme["author"] as? [String: Any] ?? [:]
        let authorName = (author["nickname"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "抖音用户"
        let uniqueID = (author["unique_id"] as? String) ?? ""
        let shortID = (author["short_id"] as? String) ?? ""
        let authorHandle = !uniqueID.isEmpty ? uniqueID : shortID
        let avatarURL = pickFirstURL(from: (author["avatar_thumb"] as? [String: Any])?["url_list"])
            ?? pickFirstURL(from: (author["avatar_168x168"] as? [String: Any])?["url_list"])
            ?? pickFirstURL(from: (author["avatar_larger"] as? [String: Any])?["url_list"])

        var publishedAt: Date?
        if let ts = aweme["create_time"] as? TimeInterval, ts > 1_000_000_000 {
            publishedAt = Date(timeIntervalSince1970: ts)
        } else if let tsInt = aweme["create_time"] as? Int, tsInt > 1_000_000_000 {
            publishedAt = Date(timeIntervalSince1970: TimeInterval(tsInt))
        }

        let stats = aweme["statistics"] as? [String: Any] ?? [:]
        let likeCount = stats["digg_count"] as? Int
        let collectCount = stats["collect_count"] as? Int
        let commentCount = stats["comment_count"] as? Int

        let music = aweme["music"] as? [String: Any] ?? [:]
        let bgmTitle = music["title"] as? String
        let bgmAuthor = music["author"] as? String
        let bgmURL = normalizeHTTPS(pickFirstURL(from: (music["play_url"] as? [String: Any])?["url_list"]))

        let genreTypes = ((aweme["product_genre_info"] as? [String: Any])?["material_genre_sub_type_set"] as? [Int]) ?? []
        let postHasLiveHint = genreTypes.contains(2)

        var mediaItems: [MediaAsset] = []
        var coverURL: String?
        var coverWidth: Int?
        var coverHeight: Int?

        let rawImages = (aweme["images"] as? [[String: Any]]) ?? (aweme["image_list"] as? [[String: Any]])
        if let images = rawImages, !images.isEmpty {
            for img in images {
                let width = img["width"] as? Int
                let height = img["height"] as? Int
                let clipType = img["clip_type"] as? Int ?? 0

                let imgURL = normalizeHTTPS(
                    pickBestImageURL(from: img["url_list"] as? [String])
                        ?? pickBestImageURL(from: img["urlList"] as? [String])
                        ?? pickBestImageURL(from: img["download_url_list"] as? [String])
                )

                let imgVideo = (img["video"] as? [String: Any]) ?? (img["live_photo"] as? [String: Any])
                var motionURL: String?
                var motionDuration: Double?
                if let imgVideo {
                    motionURL = pickPlayURL(from: imgVideo, removeWatermark: true)
                    if let d = imgVideo["duration"] as? Double {
                        motionDuration = d > 100 ? d / 1000.0 : d
                    } else if let dInt = imgVideo["duration"] as? Int {
                        motionDuration = dInt > 100 ? Double(dInt) / 1000.0 : Double(dInt)
                    }
                }

                let resParam = img["resolution_log_param"] as? [String: Any] ?? [:]
                let hasVideoResParam = resParam["video_publish_height"] != nil || resParam["video_source_height"] != nil
                let isLiveClipType = clipType == 3 || clipType == 4 || clipType == 5
                let likelyLive = (motionURL != nil) || hasVideoResParam || isLiveClipType || (postHasLiveHint && images.count == 1)

                if let motionURL {
                    mediaItems.append(MediaAsset(
                        kind: .livePhoto,
                        remoteImageURL: imgURL,
                        remoteVideoURL: motionURL,
                        width: width,
                        height: height,
                        duration: motionDuration,
                        isLikelyLiveMissingMotion: false
                    ))
                } else {
                    mediaItems.append(MediaAsset(
                        kind: .staticImage,
                        remoteImageURL: imgURL,
                        remoteVideoURL: nil,
                        width: width,
                        height: height,
                        duration: nil,
                        isLikelyLiveMissingMotion: likelyLive
                    ))
                }

                if coverURL == nil {
                    coverURL = imgURL
                    coverWidth = width
                    coverHeight = height
                }
            }
        } else if let video = aweme["video"] as? [String: Any] {
            let playURL = pickPlayURL(from: video, removeWatermark: true)
            let vCover = normalizeHTTPS(
                pickBestImageURL(from: (video["origin_cover"] as? [String: Any])?["url_list"] as? [String])
                    ?? pickBestImageURL(from: (video["cover"] as? [String: Any])?["url_list"] as? [String])
                    ?? pickFirstURL(from: (video["dynamic_cover"] as? [String: Any])?["url_list"])
            )
            let w = video["width"] as? Int
            let h = video["height"] as? Int
            var dur: Double?
            if let d = video["duration"] as? Double {
                dur = d > 100 ? d / 1000.0 : d
            } else if let dInt = video["duration"] as? Int {
                dur = dInt > 100 ? Double(dInt) / 1000.0 : Double(dInt)
            }

            if let playURL, !playURL.lowercased().hasSuffix(".mp3") {
                mediaItems.append(MediaAsset(
                    kind: .video,
                    remoteImageURL: vCover,
                    remoteVideoURL: playURL,
                    width: w,
                    height: h,
                    duration: dur
                ))
            }
            coverURL = vCover
            coverWidth = w
            coverHeight = h
        }

        if coverURL == nil, let video = aweme["video"] as? [String: Any] {
            coverURL = normalizeHTTPS(pickBestImageURL(from: (video["cover"] as? [String: Any])?["url_list"] as? [String]))
            coverWidth = video["width"] as? Int
            coverHeight = video["height"] as? Int
        }

        let bodyText = cleaned.cleanBody
        let titleLine = bodyText.components(separatedBy: .newlines).first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let title = titleLine.isEmpty ? "\(authorName) 的抖音收藏" : String(titleLine.prefix(60))

        return ExtractedPost(
            platform: .douyin,
            sourceURL: sourceURL,
            canonicalURL: canonicalURL,
            externalID: awemeID,
            title: title,
            bodyText: bodyText,
            hashtags: hashtags,
            authorName: authorName,
            authorHandle: authorHandle,
            authorAvatarURL: normalizeHTTPS(avatarURL),
            publishedAt: publishedAt,
            coverURL: coverURL,
            coverWidth: coverWidth,
            coverHeight: coverHeight,
            mediaItems: mediaItems,
            bgmTitle: bgmTitle,
            bgmAuthor: bgmAuthor,
            bgmURL: bgmURL,
            quotedPost: nil,
            likeCount: likeCount,
            collectCount: collectCount,
            commentCount: commentCount,
            extractionSource: extractionSource
        )
    }

    static func merge(primary: ExtractedPost, fallback: ExtractedPost) -> ExtractedPost {
        var merged = primary
        if merged.bodyText.isEmpty && !fallback.bodyText.isEmpty {
            merged.bodyText = fallback.bodyText
            merged.title = fallback.title
        }
        if merged.hashtags.isEmpty && !fallback.hashtags.isEmpty {
            merged.hashtags = fallback.hashtags
        }
        if merged.authorName == "抖音用户" && !fallback.authorName.isEmpty {
            merged.authorName = fallback.authorName
        }
        if merged.authorAvatarURL == nil {
            merged.authorAvatarURL = fallback.authorAvatarURL
        }
        if merged.coverURL == nil {
            merged.coverURL = fallback.coverURL
            merged.coverWidth = fallback.coverWidth
            merged.coverHeight = fallback.coverHeight
        }

        if merged.mediaItems.isEmpty {
            merged.mediaItems = fallback.mediaItems
            merged.extractionSource = fallback.extractionSource
        } else if !fallback.mediaItems.isEmpty {
            for idx in merged.mediaItems.indices {
                if merged.mediaItems[idx].kind == .staticImage,
                   idx < fallback.mediaItems.count,
                   fallback.mediaItems[idx].kind == .livePhoto,
                   let motionURL = fallback.mediaItems[idx].remoteVideoURL {
                    merged.mediaItems[idx].kind = .livePhoto
                    merged.mediaItems[idx].remoteVideoURL = motionURL
                    merged.mediaItems[idx].isLikelyLiveMissingMotion = false
                    if !merged.extractionSource.contains(fallback.extractionSource) {
                        merged.extractionSource = "\(merged.extractionSource)+\(fallback.extractionSource)"
                    }
                }
            }
        }
        return merged
    }

    private static func pickFirstURL(from any: Any?) -> String? {
        guard let list = any as? [String] else { return nil }
        return list.first(where: { !$0.isEmpty })
    }

    private static func pickBestImageURL(from list: [String]?) -> String? {
        guard let list, !list.isEmpty else { return nil }
        let nonWatermark = list.filter { !$0.contains("tplv-dy-water") }
        let pool = nonWatermark.isEmpty ? list : nonWatermark
        if let jpeg = pool.first(where: { $0.contains(".jpeg") || $0.contains(".jpg") }) {
            return jpeg
        }
        if let webp = pool.first(where: { $0.contains(".webp") }) {
            return webp
        }
        return pool.first
    }

    private static func pickPlayURL(from videoDict: [String: Any], removeWatermark: Bool) -> String? {
        var candidates: [String] = []

        // Prefer highest bitrate MP4 stream from bit_rate list if available
        if let bitRates = videoDict["bit_rate"] as? [[String: Any]] {
            let sorted = bitRates.sorted { ($0["bit_rate"] as? Int ?? 0) > ($1["bit_rate"] as? Int ?? 0) }
            for br in sorted {
                if let pa = br["play_addr"] as? [String: Any],
                   let list = pa["url_list"] as? [String] {
                    candidates.append(contentsOf: list)
                }
            }
        }

        if let playAddr = videoDict["play_addr"] as? [String: Any],
           let list = playAddr["url_list"] as? [String] {
            candidates.append(contentsOf: list)
        }

        // Fallback via uri -> snssdk 1080p play endpoint (never watermarked)
        if candidates.isEmpty,
           let playAddr = videoDict["play_addr"] as? [String: Any],
           let uri = playAddr["uri"] as? String, !uri.isEmpty, !uri.contains("/") {
            candidates.append("https://aweme.snssdk.com/aweme/v1/play/?video_id=\(uri)&ratio=1080p&line=0")
        }

        guard var best = candidates.first(where: { !$0.isEmpty }) else { return nil }
        if removeWatermark {
            best = best.replacingOccurrences(of: "playwm", with: "play")
        }
        return normalizeHTTPS(best)
    }

    private static func normalizeHTTPS(_ urlString: String?) -> String? {
        guard let urlString, !urlString.isEmpty else { return nil }
        if urlString.hasPrefix("http://") {
            return "https://" + urlString.dropFirst("http://".count)
        }
        return urlString
    }
}
