import Foundation

struct MediaArchiveResult {
    var avatarLocalPath: String?
    var coverLocalPath: String?
    var bgmLocalPath: String?
    var mediaItems: [MediaAsset]
}

final class MediaStorageManager {
    static let shared = MediaStorageManager()

    private let session: URLSession

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 25
        config.timeoutIntervalForResource = 90
        self.session = URLSession(configuration: config)
    }

    func archiveMedia(
        for post: ExtractedPost,
        itemID: UUID,
        onProgress: (@MainActor (Double) -> Void)? = nil
    ) async -> MediaArchiveResult {
        let itemDir = AppGroupConfig.mediaRootURL.appendingPathComponent(itemID.uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: itemDir, withIntermediateDirectories: true)

        let referer = refererHeader(for: post.platform)

        // Compute total download steps for accurate silent progress feedback
        var totalSteps = 0
        if post.authorAvatarURL != nil { totalSteps += 1 }
        for asset in post.mediaItems {
            if asset.remoteImageURL != nil { totalSteps += 1 }
            if asset.remoteVideoURL != nil { totalSteps += 1 }
        }
        if post.bgmURL != nil { totalSteps += 1 }
        let safeTotal = max(totalSteps, 1)
        var completedSteps = 0

        func reportStep() async {
            completedSteps += 1
            let fraction = min(Double(completedSteps) / Double(safeTotal), 1.0)
            await onProgress?(fraction)
        }

        // Avatar
        var avatarPath: String?
        if let avatarURL = post.authorAvatarURL {
            avatarPath = await downloadResource(
                urlString: avatarURL,
                toDirectory: itemDir,
                relativePrefix: itemID.uuidString,
                baseName: "avatar",
                fallbackExt: "jpg",
                referer: referer
            )
            await reportStep()
        }

        // Media items
        var archivedItems = post.mediaItems
        var coverPath: String?

        for idx in archivedItems.indices {
            var asset = archivedItems[idx]

            if let imgURL = asset.remoteImageURL {
                let rel = await downloadResource(
                    urlString: imgURL,
                    toDirectory: itemDir,
                    relativePrefix: itemID.uuidString,
                    baseName: "media_\(idx)_img",
                    fallbackExt: "jpg",
                    referer: referer
                )
                asset.localImagePath = rel
                if coverPath == nil { coverPath = rel }
                await reportStep()
            }

            if let vidURL = asset.remoteVideoURL {
                let rel = await downloadResource(
                    urlString: vidURL,
                    toDirectory: itemDir,
                    relativePrefix: itemID.uuidString,
                    baseName: "media_\(idx)_vid",
                    fallbackExt: "mp4",
                    referer: referer
                )
                asset.localVideoPath = rel
                await reportStep()
            }

            archivedItems[idx] = asset
        }

        if coverPath == nil, let coverURL = post.coverURL {
            coverPath = await downloadResource(
                urlString: coverURL,
                toDirectory: itemDir,
                relativePrefix: itemID.uuidString,
                baseName: "cover",
                fallbackExt: "jpg",
                referer: referer
            )
        }

        // BGM (slides background music)
        var bgmPath: String?
        if let bgmURL = post.bgmURL {
            bgmPath = await downloadResource(
                urlString: bgmURL,
                toDirectory: itemDir,
                relativePrefix: itemID.uuidString,
                baseName: "bgm",
                fallbackExt: "mp3",
                referer: referer
            )
            await reportStep()
        }

        return MediaArchiveResult(
            avatarLocalPath: avatarPath,
            coverLocalPath: coverPath,
            bgmLocalPath: bgmPath,
            mediaItems: archivedItems
        )
    }

    func deleteMedia(for itemID: UUID) {
        let dir = AppGroupConfig.mediaRootURL.appendingPathComponent(itemID.uuidString, isDirectory: true)
        try? FileManager.default.removeItem(at: dir)
    }

    func totalCacheSizeBytes() -> Int64 {
        let root = AppGroupConfig.mediaRootURL
        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return 0 }

        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            if let size = try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                total += Int64(size)
            }
        }
        return total
    }

    private func refererHeader(for platform: SourcePlatform) -> String? {
        switch platform {
        case .douyin: return "https://www.iesdouyin.com/"
        case .x: return "https://x.com/"
        case .xiaohongshu: return "https://www.xiaohongshu.com/"
        case .bilibili: return "https://www.bilibili.com/"
        case .github: return nil
        case .heybox: return "https://www.xiaoheihe.cn/"
        case .coolapk: return "https://www.coolapk.com/"
        case .web: return nil
        }
    }

    private func downloadResource(
        urlString: String,
        toDirectory dir: URL,
        relativePrefix: String,
        baseName: String,
        fallbackExt: String,
        referer: String?
    ) async -> String? {
        let normalizedStr: String
        if urlString.hasPrefix("//") {
            normalizedStr = "https:" + urlString
        } else {
            normalizedStr = urlString
        }
        guard let url = URL(string: normalizedStr) else { return nil }

        let refererCandidates: [String?]
        if referer == "https://www.iesdouyin.com/" {
            refererCandidates = ["https://www.iesdouyin.com/", "https://www.douyin.com/", nil]
        } else if referer == "https://www.xiaoheihe.cn/" {
            refererCandidates = [nil, "https://www.xiaoheihe.cn/"]
        } else if let referer {
            refererCandidates = [referer, nil]
        } else {
            refererCandidates = [nil]
        }

        // For CoolApk original image URLs, also allow fallback to `.m.jpg` thumbnail if full-res is absent
        var urlCandidates = [url]
        if referer == "https://www.coolapk.com/",
           !normalizedStr.hasSuffix(".m.jpg"),
           let thumbURL = URL(string: normalizedStr + ".m.jpg") {
            urlCandidates.append(thumbURL)
        }

        var downloaded: (Data, HTTPURLResponse, URL)?
        outer: for targetURL in urlCandidates {
            for ref in refererCandidates {
                var req = URLRequest(url: targetURL)
                let ua = (referer == "https://www.iesdouyin.com/")
                    ? DouyinParserHelper.androidMobileUA
                    : DouyinParserHelper.mobileSafariUA
                req.setValue(ua, forHTTPHeaderField: "User-Agent")
                if let ref {
                    req.setValue(ref, forHTTPHeaderField: "Referer")
                }

                if let (data, response) = try? await session.data(for: req),
                   let http = response as? HTTPURLResponse,
                   (200..<300).contains(http.statusCode),
                   !data.isEmpty {
                    downloaded = (data, http, targetURL)
                    break outer
                }
            }
        }

        guard let (data, http, finalURL) = downloaded else {
            return nil
        }

        let ext = detectExtension(data: data, mimeType: http.mimeType, url: finalURL, fallback: fallbackExt)
        let filename = "\(baseName).\(ext)"
        let fileURL = dir.appendingPathComponent(filename)
        do {
            try data.write(to: fileURL, options: .atomic)
            return "\(relativePrefix)/\(filename)"
        } catch {
            return nil
        }
    }

    private func detectExtension(data: Data, mimeType: String?, url: URL, fallback: String) -> String {
        if data.count >= 12 {
            let head = [UInt8](data.prefix(12))
            if head[0] == 0x52 && head[1] == 0x49 && head[2] == 0x46 && head[3] == 0x46 &&
               head[8] == 0x57 && head[9] == 0x45 && head[10] == 0x42 && head[11] == 0x50 {
                return "webp"
            }
            if head[0] == 0xFF && head[1] == 0xD8 && head[2] == 0xFF {
                return "jpg"
            }
            if head[0] == 0x89 && head[1] == 0x50 && head[2] == 0x4E && head[3] == 0x47 {
                return "png"
            }
            if head[0] == 0x47 && head[1] == 0x49 && head[2] == 0x46 {
                return "gif"
            }
            if head[4] == 0x66 && head[5] == 0x74 && head[6] == 0x79 && head[7] == 0x70 {
                return "mp4"
            }
        }
        if let mime = mimeType?.lowercased() {
            if mime.contains("webp") { return "webp" }
            if mime.contains("jpeg") || mime.contains("jpg") { return "jpg" }
            if mime.contains("png") { return "png" }
            if mime.contains("gif") { return "gif" }
            if mime.contains("mp4") || mime.contains("quicktime") { return "mp4" }
            if mime.contains("mpeg") || mime.contains("mp3") || mime.contains("audio") { return "mp3" }
        }
        let pathExt = url.pathExtension.lowercased()
        return pathExt.isEmpty ? fallback : pathExt
    }
}
