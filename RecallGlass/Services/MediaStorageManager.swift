import Foundation
import SwiftUI
import UIKit
import AVFoundation
import PhotosUI
import CoreTransferable
import UniformTypeIdentifiers

struct MediaArchiveResult {
    var avatarLocalPath: String?
    var coverLocalPath: String?
    var bgmLocalPath: String?
    var mediaItems: [MediaAsset]
}

struct DraftMediaAttachment: Identifiable {
    let id = UUID()
    let isVideo: Bool
    let imageData: Data?
    let videoTempURL: URL?
    let previewImage: UIImage?
}

struct PickedVideoFile: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { file in
            SentTransferredFile(file.url)
        } importing: { received in
            let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let dest = FileManager.default.temporaryDirectory
                .appendingPathComponent("recall_pick_\(UUID().uuidString).\(ext)")
            try FileManager.default.copyItem(at: received.file, to: dest)
            return Self(url: dest)
        }
    }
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

    func saveSupplementImage(
        data: Data,
        itemID: UUID,
        supplementID: UUID,
        index: Int
    ) -> MediaAsset? {
        let itemDir = AppGroupConfig.mediaRootURL.appendingPathComponent(itemID.uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: itemDir, withIntermediateDirectories: true)

        let ext = detectExtension(
            data: data,
            mimeType: nil,
            url: URL(fileURLWithPath: "img.jpg"),
            fallback: "jpg"
        )
        let filename = "supp_\(supplementID.uuidString)_\(index).\(ext)"
        let fileURL = itemDir.appendingPathComponent(filename)
        do {
            try data.write(to: fileURL, options: .atomic)
        } catch {
            return nil
        }

        var width: Int?
        var height: Int?
        if let image = UIImage(data: data) {
            if let cg = image.cgImage {
                width = cg.width
                height = cg.height
            } else {
                width = Int((image.size.width * image.scale).rounded())
                height = Int((image.size.height * image.scale).rounded())
            }
        }

        return MediaAsset(
            kind: .staticImage,
            localImagePath: "\(itemID.uuidString)/\(filename)",
            width: width,
            height: height
        )
    }

    func saveSupplementVideo(
        tempFileURL: URL,
        itemID: UUID,
        supplementID: UUID,
        index: Int
    ) async -> MediaAsset? {
        let itemDir = AppGroupConfig.mediaRootURL.appendingPathComponent(itemID.uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: itemDir, withIntermediateDirectories: true)

        let rawExt = tempFileURL.pathExtension.lowercased()
        let ext = rawExt.isEmpty ? "mp4" : rawExt
        let filename = "supp_\(supplementID.uuidString)_\(index).\(ext)"
        let destURL = itemDir.appendingPathComponent(filename)
        try? FileManager.default.removeItem(at: destURL)
        do {
            try FileManager.default.copyItem(at: tempFileURL, to: destURL)
        } catch {
            return nil
        }

        let avAsset = AVURLAsset(url: destURL)
        var duration: Double?
        if let loadedDur = try? await avAsset.load(.duration), loadedDur.seconds.isFinite, loadedDur.seconds > 0 {
            duration = loadedDur.seconds
        }

        var width: Int?
        var height: Int?
        if let track = (try? await avAsset.loadTracks(withMediaType: .video))?.first,
           let naturalSize = try? await track.load(.naturalSize),
           let transform = try? await track.load(.preferredTransform) {
            let transformed = naturalSize.applying(transform)
            width = max(Int(abs(transformed.width).rounded()), 1)
            height = max(Int(abs(transformed.height).rounded()), 1)
        }

        var thumbRelPath: String?
        let generator = AVAssetImageGenerator(asset: avAsset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 960, height: 960)
        if let cgImage = try? await generator.image(at: .zero).image,
           let jpegData = UIImage(cgImage: cgImage).jpegData(compressionQuality: 0.85) {
            let thumbName = "supp_\(supplementID.uuidString)_\(index)_thumb.jpg"
            let thumbURL = itemDir.appendingPathComponent(thumbName)
            if (try? jpegData.write(to: thumbURL, options: .atomic)) != nil {
                thumbRelPath = "\(itemID.uuidString)/\(thumbName)"
            }
        }

        return MediaAsset(
            kind: .video,
            localImagePath: thumbRelPath,
            localVideoPath: "\(itemID.uuidString)/\(filename)",
            width: width,
            height: height,
            duration: duration
        )
    }

    func deleteSupplementMedia(_ supplement: PostSupplement) {
        for asset in supplement.mediaAssets {
            if let imgRel = asset.localImagePath, !imgRel.isEmpty {
                let imgURL = AppGroupConfig.mediaRootURL.appendingPathComponent(imgRel)
                try? FileManager.default.removeItem(at: imgURL)
            }
            if let vidRel = asset.localVideoPath, !vidRel.isEmpty {
                let vidURL = AppGroupConfig.mediaRootURL.appendingPathComponent(vidRel)
                try? FileManager.default.removeItem(at: vidURL)
            }
        }
    }

    func loadSupplementDrafts(from items: [PhotosPickerItem]) async -> [DraftMediaAttachment] {
        var loaded: [DraftMediaAttachment] = []
        for item in items {
            if let video = try? await item.loadTransferable(type: PickedVideoFile.self) {
                let thumb = await generateVideoThumbnail(url: video.url)
                loaded.append(
                    DraftMediaAttachment(isVideo: true, imageData: nil, videoTempURL: video.url, previewImage: thumb)
                )
            } else if let data = try? await item.loadTransferable(type: Data.self) {
                loaded.append(
                    DraftMediaAttachment(isVideo: false, imageData: data, videoTempURL: nil, previewImage: UIImage(data: data))
                )
            }
        }
        return loaded
    }

    func persistSupplementDrafts(
        _ drafts: [DraftMediaAttachment],
        itemID: UUID,
        supplementID: UUID
    ) async -> [MediaAsset] {
        var saved: [MediaAsset] = []
        for (idx, att) in drafts.enumerated() {
            if att.isVideo, let tempURL = att.videoTempURL {
                if let asset = await saveSupplementVideo(
                    tempFileURL: tempURL,
                    itemID: itemID,
                    supplementID: supplementID,
                    index: idx
                ) {
                    saved.append(asset)
                }
                try? FileManager.default.removeItem(at: tempURL)
            } else if let data = att.imageData,
                      let asset = saveSupplementImage(
                        data: data,
                        itemID: itemID,
                        supplementID: supplementID,
                        index: idx
                      ) {
                saved.append(asset)
            }
        }
        return saved
    }

    func cleanupDraftVideos(_ drafts: [DraftMediaAttachment]) {
        for att in drafts {
            if let url = att.videoTempURL {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }

    private func generateVideoThumbnail(url: URL) async -> UIImage? {
        let gen = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 240, height: 240)
        if let cg = try? await gen.image(at: .zero).image {
            return UIImage(cgImage: cg)
        }
        return nil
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
