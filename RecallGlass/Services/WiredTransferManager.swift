import Foundation
import SwiftData
import Observation
import UIKit
import AVFoundation

@MainActor
@Observable
final class WiredTransferManager {
    static let shared = WiredTransferManager()

    var pendingInboxFiles: [URL] = []
    var exportedEntries: [URL] = []
    var isBusy = false
    var statusMessage = ""
    var lastError: String?
    var recentLogs: [String] = []

    private let fm = FileManager.default

    private init() {
        ensureDirectoriesExist()
    }

    var documentsURL: URL {
        fm.urls(for: .documentDirectory, in: .userDomainMask).first ?? fm.temporaryDirectory
    }

    var syncRootURL: URL {
        documentsURL.appendingPathComponent("RecallSync", isDirectory: true)
    }

    var inboxURL: URL {
        syncRootURL.appendingPathComponent("Inbox", isDirectory: true)
    }

    var exportURL: URL {
        syncRootURL.appendingPathComponent("Export", isDirectory: true)
    }

    var importedURL: URL {
        syncRootURL.appendingPathComponent("Imported", isDirectory: true)
    }

    func ensureDirectoriesExist() {
        for dir in [syncRootURL, inboxURL, exportURL, importedURL] {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        let readmeURL = syncRootURL.appendingPathComponent("使用说明.txt")
        if !fm.fileExists(atPath: readmeURL.path) {
            let guide = """
            recall（RecallGlass）有线共享目录说明
            ======================================

            1. 有线导入（电脑 → 手机）
               通过数据线连接电脑（Windows「Apple 设备」/ iTunes / 爱思助手 或 macOS Finder → 文件共享 → recall → RecallSync），
               将以下任意文件拖入「Inbox」文件夹：
               - .recallpkg：recall 离线数据包（含图文/实况视频/对话）
               - .json：RecallBackup 备份文件
               - .txt：每行一个链接的批量导入列表（或纯文本笔记）
               - .md / .markdown：Obsidian / Markdown 笔记
               - .jpg / .png / .webp / .heic / .gif：本地图片
               - .mp4 / .mov / .m4v：本地视频

               拖入完成后，在手机 recall 的「局域网与有线互传 → 有线导入」点击「扫描有线导入目录」即可批量入库。
               导入成功的文件会自动归档到「Imported」目录防止重复。

            2. 有线导出（手机 → 电脑）
               在手机 App 内点击「导出 Obsidian Markdown + 媒体」、「导出 JSON 备份」或「导出 .recallpkg 离线包」，
               结果会保存到「Export」目录，通过数据线直接拖回电脑（例如 Obsidian 仓库目录）即可。
            """
            try? Data(guide.utf8).write(to: readmeURL, options: .atomic)
        }
    }

    func refreshLists() {
        ensureDirectoriesExist()
        pendingInboxFiles = listVisibleEntries(in: inboxURL, filesOnly: true)
        exportedEntries = listVisibleEntries(in: exportURL, filesOnly: false)
    }

    func scanInbox(modelContext: ModelContext) async {
        ensureDirectoriesExist()
        refreshLists()
        let files = pendingInboxFiles
        guard !files.isEmpty else {
            statusMessage = "Inbox 目录暂无待导入文件"
            return
        }

        isBusy = true
        lastError = nil
        defer {
            isBusy = false
            refreshLists()
        }

        var importedCount = 0
        var queuedLinksCount = 0

        for url in files {
            do {
                let outcome = try await importSingleFile(at: url, modelContext: modelContext)
                importedCount += outcome.itemsCreated
                queuedLinksCount += outcome.linksQueued
                moveToImported(url)
                appendLog("已导入 \(url.lastPathComponent)：\(outcome.summary)")
            } catch {
                lastError = "导入 \(url.lastPathComponent) 失败：\(error.localizedDescription)"
                appendLog("失败 \(url.lastPathComponent)：\(error.localizedDescription)")
            }
        }

        var parts: [String] = []
        if importedCount > 0 { parts.append("直接入库 \(importedCount) 条") }
        if queuedLinksCount > 0 { parts.append("后台采集 \(queuedLinksCount) 条链接") }
        statusMessage = parts.isEmpty ? "扫描完成" : "有线导入完成：" + parts.joined(separator: "，")
    }

    func importSelectedFiles(urls: [URL], modelContext: ModelContext) async {
        guard !urls.isEmpty else { return }
        ensureDirectoriesExist()
        isBusy = true
        lastError = nil
        defer {
            isBusy = false
            refreshLists()
        }

        var importedCount = 0
        var queuedLinksCount = 0

        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer {
                if scoped { url.stopAccessingSecurityScopedResource() }
            }
            do {
                let outcome = try await importSingleFile(at: url, modelContext: modelContext)
                importedCount += outcome.itemsCreated
                queuedLinksCount += outcome.linksQueued
                appendLog("已选择导入 \(url.lastPathComponent)：\(outcome.summary)")
            } catch {
                lastError = "导入 \(url.lastPathComponent) 失败：\(error.localizedDescription)"
                appendLog("失败 \(url.lastPathComponent)：\(error.localizedDescription)")
            }
        }

        var parts: [String] = []
        if importedCount > 0 { parts.append("直接入库 \(importedCount) 条") }
        if queuedLinksCount > 0 { parts.append("后台采集 \(queuedLinksCount) 条链接") }
        statusMessage = parts.isEmpty ? "未新增条目" : "导入完成：" + parts.joined(separator: "，")
    }

    func importUploadedData(data: Data, filename: String, modelContext: ModelContext) async throws -> String {
        let cleanName = URL(fileURLWithPath: filename).lastPathComponent
        let safeName = cleanName.isEmpty ? "upload_\(UUID().uuidString.prefix(6)).dat" : cleanName
        let tempURL = fm.temporaryDirectory.appendingPathComponent("upload_\(UUID().uuidString.prefix(6))_\(safeName)")
        try data.write(to: tempURL, options: .atomic)
        defer { try? fm.removeItem(at: tempURL) }

        let outcome = try await importSingleFile(at: tempURL, modelContext: modelContext)
        appendLog("网页上传 \(safeName)：\(outcome.summary)")
        refreshLists()
        return outcome.summary
    }

    // MARK: - Single File Dispatch

    private struct ImportOutcome {
        var itemsCreated: Int = 0
        var linksQueued: Int = 0
        var summary: String
    }

    private func importSingleFile(at url: URL, modelContext: ModelContext) async throws -> ImportOutcome {
        let ext = url.pathExtension.lowercased()

        switch ext {
        case "recallpkg":
            let item = try RecallTransferPacket.unpack(fileURL: url, into: modelContext)
            return ImportOutcome(itemsCreated: 1, summary: "离线包《\(item.title)》")

        case "json":
            let count = try restoreJSONBackup(from: url, modelContext: modelContext)
            return ImportOutcome(itemsCreated: count, summary: "JSON 备份新增 \(count) 条")

        case "txt":
            let text = try readUTF8Text(from: url)
            let urls = LinkSanitizer.extractAllURLs(from: text)
            if !urls.isEmpty {
                for link in urls {
                    ContentImportManager.shared.startSilentImport(
                        rawText: link.absoluteString,
                        folderID: nil,
                        modelContext: modelContext
                    )
                }
                return ImportOutcome(linksQueued: urls.count, summary: "已入队 \(urls.count) 条链接静默解析")
            } else {
                let item = createLocalTextItem(
                    title: url.deletingPathExtension().lastPathComponent,
                    body: text,
                    sourceURL: "",
                    author: "有线文本",
                    tags: [],
                    sourceTag: "有线导入·TXT",
                    modelContext: modelContext
                )
                return ImportOutcome(itemsCreated: 1, summary: "纯文本笔记《\(item.title)》")
            }

        case "md", "markdown":
            let raw = try readUTF8Text(from: url)
            let parsed = parseMarkdownFrontmatter(raw, fallbackTitle: url.deletingPathExtension().lastPathComponent)
            let platform: SourcePlatform
            if let srcURL = LinkSanitizer.extractURL(from: parsed.source) {
                platform = LinkSanitizer.classify(srcURL)
            } else {
                platform = .web
            }
            let item = CollectedItem(
                sourceURL: parsed.source,
                canonicalURL: parsed.source,
                platform: platform,
                externalID: UUID().uuidString,
                title: parsed.title,
                bodyText: parsed.body,
                authorName: parsed.author.isEmpty ? "Markdown 导入" : parsed.author,
                extractionSource: "有线导入·MD",
                hashtags: parsed.tags
            )
            modelContext.insert(item)
            try modelContext.save()
            return ImportOutcome(itemsCreated: 1, summary: "Markdown《\(item.title)》")

        case "jpg", "jpeg", "png", "webp", "heic", "gif":
            let data = try Data(contentsOf: url)
            let itemID = UUID()
            let targetDir = AppGroupConfig.mediaRootURL.appendingPathComponent(itemID.uuidString, isDirectory: true)
            try fm.createDirectory(at: targetDir, withIntermediateDirectories: true)
            let destName = "media_0.\(ext)"
            let destURL = targetDir.appendingPathComponent(destName)
            try data.write(to: destURL, options: .atomic)

            let image = UIImage(data: data)
            let w = Int(image?.size.width ?? 1080)
            let h = Int(image?.size.height ?? 1440)
            let relPath = "\(itemID.uuidString)/\(destName)"
            let asset = MediaAsset(
                kind: .staticImage,
                localImagePath: relPath,
                width: w > 0 ? w : nil,
                height: h > 0 ? h : nil
            )
            let title = url.deletingPathExtension().lastPathComponent
            let item = CollectedItem(
                id: itemID,
                sourceURL: "",
                canonicalURL: "",
                platform: .web,
                externalID: itemID.uuidString,
                title: title,
                bodyText: "通过本地/有线导入的图片（\(url.lastPathComponent)）",
                authorName: "本地图片",
                coverLocalPath: relPath,
                coverWidth: Double(max(w, 1)),
                coverHeight: Double(max(h, 1)),
                extractionSource: "有线导入·图片",
                mediaItems: [asset]
            )
            modelContext.insert(item)
            try modelContext.save()
            return ImportOutcome(itemsCreated: 1, summary: "图片《\(title)》")

        case "mp4", "mov", "m4v":
            let data = try Data(contentsOf: url)
            let itemID = UUID()
            let targetDir = AppGroupConfig.mediaRootURL.appendingPathComponent(itemID.uuidString, isDirectory: true)
            try fm.createDirectory(at: targetDir, withIntermediateDirectories: true)
            let destName = "media_0.\(ext)"
            let destURL = targetDir.appendingPathComponent(destName)
            try data.write(to: destURL, options: .atomic)

            var coverRel: String?
            var coverW = 9.0
            var coverH = 16.0
            if let thumb = await generateVideoThumbnail(for: destURL) {
                coverW = Double(max(thumb.width, 1))
                coverH = Double(max(thumb.height, 1))
                let coverURL = targetDir.appendingPathComponent("cover.jpg")
                if (try? thumb.jpegData.write(to: coverURL, options: .atomic)) != nil {
                    coverRel = "\(itemID.uuidString)/cover.jpg"
                }
            }

            let videoRel = "\(itemID.uuidString)/\(destName)"
            let asset = MediaAsset(
                kind: .video,
                localImagePath: coverRel,
                localVideoPath: videoRel,
                width: Int(coverW),
                height: Int(coverH)
            )
            let title = url.deletingPathExtension().lastPathComponent
            let item = CollectedItem(
                id: itemID,
                sourceURL: "",
                canonicalURL: "",
                platform: .web,
                externalID: itemID.uuidString,
                title: title,
                bodyText: "通过本地/有线导入的视频（\(url.lastPathComponent)）",
                authorName: "本地视频",
                coverLocalPath: coverRel,
                coverWidth: coverW,
                coverHeight: coverH,
                extractionSource: "有线导入·视频",
                mediaItems: [asset]
            )
            modelContext.insert(item)
            try modelContext.save()
            return ImportOutcome(itemsCreated: 1, summary: "视频《\(title)》")

        default:
            if let text = try? readUTF8Text(from: url), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let urls = LinkSanitizer.extractAllURLs(from: text)
                if !urls.isEmpty {
                    for link in urls {
                        ContentImportManager.shared.startSilentImport(
                            rawText: link.absoluteString,
                            folderID: nil,
                            modelContext: modelContext
                        )
                    }
                    return ImportOutcome(linksQueued: urls.count, summary: "提取并入队 \(urls.count) 条链接")
                }
            }
            throw NSError(
                domain: "WiredTransfer",
                code: -2,
                userInfo: [NSLocalizedDescriptionKey: "暂不支持 .\(ext.isEmpty ? "unknown" : ext) 格式"]
            )
        }
    }

    private func restoreJSONBackup(from url: URL, modelContext: ModelContext) throws -> Int {
        let data = try Data(contentsOf: url)
        let doc = try JSONDecoder().decode(RecallBackupDocument.self, from: data)

        let existingFolders = (try? modelContext.fetch(FetchDescriptor<CollectionFolder>())) ?? []
        let existingFolderIDs = Set(existingFolders.map(\.id))
        for f in doc.folders where !existingFolderIDs.contains(f.id) {
            modelContext.insert(CollectionFolder(
                id: f.id,
                name: f.name,
                iconName: f.iconName,
                colorHex: f.colorHex,
                sortOrder: f.sortOrder
            ))
        }

        let existingItems = (try? modelContext.fetch(FetchDescriptor<CollectedItem>())) ?? []
        let existingItemIDs = Set(existingItems.map(\.id))
        var restored = 0
        for b in doc.items where !existingItemIDs.contains(b.id) {
            let newItem = CollectedItem(
                id: b.id,
                sourceURL: b.sourceURL,
                canonicalURL: b.canonicalURL,
                platform: SourcePlatform(rawValue: b.platformRaw) ?? .web,
                externalID: b.externalID,
                title: b.title,
                bodyText: b.bodyText,
                authorName: b.authorName,
                authorHandle: b.authorHandle,
                coverRemoteURL: b.coverRemoteURL,
                coverWidth: b.coverWidth,
                coverHeight: b.coverHeight,
                bgmTitle: b.bgmTitle,
                bgmAuthor: b.bgmAuthor,
                bgmRemoteURL: b.bgmRemoteURL,
                folderID: b.folderID,
                personalNote: b.personalNote,
                isPinned: b.isPinned,
                extractionSource: "\(b.extractionSource)·有线",
                createdAt: b.createdAt,
                publishedAt: b.publishedAt,
                mediaItems: b.mediaItems,
                hashtags: b.hashtags,
                highlights: b.highlights,
                quotedPost: b.quotedPost,
                aiMessages: b.aiMessages ?? []
            )
            modelContext.insert(newItem)
            restored += 1
        }
        try modelContext.save()
        return restored
    }

    private func createLocalTextItem(
        title: String,
        body: String,
        sourceURL: String,
        author: String,
        tags: [String],
        sourceTag: String,
        modelContext: ModelContext
    ) -> CollectedItem {
        let item = CollectedItem(
            sourceURL: sourceURL,
            canonicalURL: sourceURL,
            platform: .web,
            externalID: UUID().uuidString,
            title: title.isEmpty ? "本地文本" : title,
            bodyText: body,
            authorName: author,
            extractionSource: sourceTag,
            hashtags: tags
        )
        modelContext.insert(item)
        try? modelContext.save()
        return item
    }

    // MARK: - Wired Export (to Documents/RecallSync/Export)

    func exportObsidianBundle(items: [CollectedItem]) {
        guard !items.isEmpty else {
            statusMessage = "暂无可导出的收藏"
            return
        }
        ensureDirectoriesExist()
        isBusy = true
        lastError = nil
        defer {
            isBusy = false
            refreshLists()
        }

        let stamp = Self.timestampString()
        let bundleDir = exportURL.appendingPathComponent("Obsidian-\(stamp)", isDirectory: true)
        let assetsDir = bundleDir.appendingPathComponent("assets", isDirectory: true)

        do {
            try fm.createDirectory(at: assetsDir, withIntermediateDirectories: true)
            var usedNames = Set<String>()

            for item in items {
                var relAssetPaths: [String] = []
                let shortPrefix = String(item.id.uuidString.prefix(8))

                func copyMedia(_ rel: String?) -> String? {
                    guard let rel, let src = AppGroupConfig.resolveMediaURL(relativePath: rel) else { return nil }
                    let assetName = "\(shortPrefix)_\(src.lastPathComponent)"
                    let dest = assetsDir.appendingPathComponent(assetName)
                    if !fm.fileExists(atPath: dest.path) {
                        try? fm.copyItem(at: src, to: dest)
                    }
                    return "assets/\(assetName)"
                }

                for asset in item.mediaItems {
                    if let imgPath = copyMedia(asset.localImagePath) {
                        relAssetPaths.append(imgPath)
                    }
                    if let vidPath = copyMedia(asset.localVideoPath) {
                        relAssetPaths.append(vidPath)
                    }
                }
                if relAssetPaths.isEmpty, let coverRel = copyMedia(item.coverLocalPath) {
                    relAssetPaths.append(coverRel)
                }

                let md = Self.buildObsidianMarkdown(for: item, mediaRelativePaths: relAssetPaths)
                var filename = md.filename
                var counter = 2
                while usedNames.contains(filename.lowercased()) {
                    let base = URL(fileURLWithPath: md.filename).deletingPathExtension().lastPathComponent
                    filename = "\(base)-\(counter).md"
                    counter += 1
                }
                usedNames.insert(filename.lowercased())

                let mdURL = bundleDir.appendingPathComponent(filename)
                try Data(md.markdown.utf8).write(to: mdURL, options: .atomic)
            }

            statusMessage = "已导出 \(items.count) 篇 Obsidian Markdown 到 Export/\(bundleDir.lastPathComponent)"
            appendLog("导出 Obsidian 集合：\(items.count) 篇 → \(bundleDir.lastPathComponent)")
        } catch {
            lastError = "导出失败：\(error.localizedDescription)"
        }
    }

    func exportJSONBackup(items: [CollectedItem], folders: [CollectionFolder]) {
        ensureDirectoriesExist()
        isBusy = true
        lastError = nil
        defer {
            isBusy = false
            refreshLists()
        }

        let folderBackups = folders.map {
            RecallBackupDocument.FolderBackup(
                id: $0.id,
                name: $0.name,
                iconName: $0.iconName,
                colorHex: $0.colorHex,
                sortOrder: $0.sortOrder
            )
        }
        let itemBackups = items.map {
            RecallBackupDocument.ItemBackup(
                id: $0.id,
                sourceURL: $0.sourceURL,
                canonicalURL: $0.canonicalURL,
                platformRaw: $0.platformRaw,
                externalID: $0.externalID,
                title: $0.title,
                bodyText: $0.bodyText,
                authorName: $0.authorName,
                authorHandle: $0.authorHandle,
                coverRemoteURL: $0.coverRemoteURL,
                coverWidth: $0.coverWidth,
                coverHeight: $0.coverHeight,
                bgmTitle: $0.bgmTitle,
                bgmAuthor: $0.bgmAuthor,
                bgmRemoteURL: $0.bgmRemoteURL,
                folderID: $0.folderID,
                personalNote: $0.personalNote,
                isPinned: $0.isPinned,
                extractionSource: $0.extractionSource,
                createdAt: $0.createdAt,
                publishedAt: $0.publishedAt,
                mediaItems: $0.mediaItems,
                hashtags: $0.hashtags,
                highlights: $0.highlights,
                quotedPost: $0.quotedPost,
                aiMessages: $0.aiMessages
            )
        }

        do {
            let doc = RecallBackupDocument(exportedAt: Date(), folders: folderBackups, items: itemBackups)
            let data = try JSONEncoder().encode(doc)
            let outName = "RecallBackup-\(Self.timestampString()).json"
            let outURL = exportURL.appendingPathComponent(outName)
            try data.write(to: outURL, options: .atomic)
            statusMessage = "已导出 JSON 备份到 Export/\(outName)"
            appendLog("导出 JSON 备份：\(items.count) 条 → \(outName)")
        } catch {
            lastError = "导出 JSON 失败：\(error.localizedDescription)"
        }
    }

    func exportRecallPackages(items: [CollectedItem]) {
        guard !items.isEmpty else {
            statusMessage = "暂无可导出的收藏"
            return
        }
        ensureDirectoriesExist()
        isBusy = true
        lastError = nil
        defer {
            isBusy = false
            refreshLists()
        }

        let stamp = Self.timestampString()
        let pkgDir = exportURL.appendingPathComponent("Packages-\(stamp)", isDirectory: true)

        do {
            try fm.createDirectory(at: pkgDir, withIntermediateDirectories: true)
            var exported = 0
            for item in items {
                let tmpURL = try RecallTransferPacket.pack(item: item)
                let base = Self.sanitizeFilename(item.title.isEmpty ? item.authorName : item.title)
                let destName = "\(base)_\(item.id.uuidString.prefix(6)).recallpkg"
                let destURL = pkgDir.appendingPathComponent(destName)
                if fm.fileExists(atPath: destURL.path) {
                    try? fm.removeItem(at: destURL)
                }
                try fm.moveItem(at: tmpURL, to: destURL)
                exported += 1
            }
            statusMessage = "已导出 \(exported) 个 .recallpkg 离线包到 Export/\(pkgDir.lastPathComponent)"
            appendLog("导出离线包：\(exported) 个 → \(pkgDir.lastPathComponent)")
        } catch {
            lastError = "导出 .recallpkg 失败：\(error.localizedDescription)"
        }
    }

    func clearExports() {
        ensureDirectoriesExist()
        for entry in exportedEntries {
            try? fm.removeItem(at: entry)
        }
        refreshLists()
        statusMessage = "已清空 Export 导出目录"
    }

    // MARK: - Shared Obsidian Markdown Builder

    nonisolated static func buildObsidianMarkdown(
        for item: CollectedItem,
        mediaRelativePaths: [String] = []
    ) -> (filename: String, markdown: String) {
        var lines: [String] = []
        let sourceLink = item.canonicalURL.isEmpty ? item.sourceURL : item.canonicalURL
        lines.append("---")
        lines.append("title: \"\(item.title.replacingOccurrences(of: "\"", with: "\\\""))\"")
        lines.append("platform: \(item.platform.displayName)")
        lines.append("author: \"\(item.authorName.replacingOccurrences(of: "\"", with: "\\\""))\"")
        if !sourceLink.isEmpty {
            lines.append("source: \(sourceLink)")
        }
        lines.append("created: \(item.createdAt.formatted(.iso8601))")
        if !item.hashtags.isEmpty {
            lines.append("tags: [\(item.hashtags.joined(separator: ", "))]")
        }
        lines.append("---")
        lines.append("")
        lines.append("# \(item.title.isEmpty ? "无标题收藏" : item.title)")
        lines.append("")
        if !sourceLink.isEmpty {
            lines.append("> 来源：\(item.platform.displayName) · 作者：**\(item.authorName)** · [原链接](\(sourceLink))")
        } else {
            lines.append("> 来源：\(item.platform.displayName) · 作者：**\(item.authorName)**")
        }
        lines.append("")

        if !item.bodyText.isEmpty {
            lines.append(item.bodyText)
            lines.append("")
        }

        if !mediaRelativePaths.isEmpty {
            lines.append("## 本地媒体")
            for rel in mediaRelativePaths {
                lines.append("![[\(rel)]]")
            }
            lines.append("")
        }

        if let quote = item.quotedPost {
            lines.append("## 引用内容（\(quote.authorName)）")
            lines.append("> \(quote.text.replacingOccurrences(of: "\n", with: "\n> "))")
            lines.append("")
        }

        if !item.personalNote.isEmpty {
            lines.append("## 个人笔记")
            lines.append(item.personalNote)
            lines.append("")
        }

        if !item.highlights.isEmpty {
            lines.append("## 高亮摘录")
            for hl in item.highlights {
                lines.append("- 「\(hl.quote)」\(hl.note.isEmpty ? "" : " —— \(hl.note)")")
            }
            lines.append("")
        }

        if !item.aiMessages.isEmpty {
            lines.append("## AI 对话总结")
            for msg in item.aiMessages {
                let speaker = msg.role == .user ? "**我**" : "**AI**"
                lines.append("- \(speaker)：\(msg.content)")
            }
            lines.append("")
        }

        let safeBase = sanitizeFilename(item.title)
        return ("\(safeBase).md", lines.joined(separator: "\n"))
    }

    // MARK: - Helpers

    private func listVisibleEntries(in dir: URL, filesOnly: Bool) -> [URL] {
        guard let urls = try? fm.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        return urls
            .filter { url in
                let name = url.lastPathComponent
                if name.hasPrefix(".") || name == "使用说明.txt" { return false }
                if filesOnly {
                    let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                    return !isDir
                }
                return true
            }
            .sorted { a, b in
                let da = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let db = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return da > db
            }
    }

    private func moveToImported(_ url: URL) {
        let dest = importedURL.appendingPathComponent(url.lastPathComponent)
        if fm.fileExists(atPath: dest.path) {
            let base = url.deletingPathExtension().lastPathComponent
            let ext = url.pathExtension
            let stampedName = ext.isEmpty
                ? "\(base)_\(Self.timestampString())"
                : "\(base)_\(Self.timestampString()).\(ext)"
            try? fm.moveItem(at: url, to: importedURL.appendingPathComponent(stampedName))
        } else {
            try? fm.moveItem(at: url, to: dest)
        }
    }

    private func readUTF8Text(from url: URL) throws -> String {
        let data = try Data(contentsOf: url)
        if let str = String(data: data, encoding: .utf8) { return str }
        let gb18030 = String.Encoding(
            rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
        )
        if let str = String(data: data, encoding: gb18030) { return str }
        throw NSError(domain: "WiredTransfer", code: -3, userInfo: [NSLocalizedDescriptionKey: "无法识别文本编码"])
    }

    private func parseMarkdownFrontmatter(
        _ raw: String,
        fallbackTitle: String
    ) -> (title: String, author: String, source: String, tags: [String], body: String) {
        let normalized = raw.replacingOccurrences(of: "\r\n", with: "\n")
        var title = fallbackTitle
        var author = ""
        var source = ""
        var tags: [String] = []
        var body = normalized

        if normalized.hasPrefix("---\n"),
           let endRange = normalized.range(of: "\n---\n", range: normalized.index(normalized.startIndex, offsetBy: 4)..<normalized.endIndex) {
            let fmBlock = String(normalized[normalized.index(normalized.startIndex, offsetBy: 4)..<endRange.lowerBound])
            body = String(normalized[endRange.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)

            for line in fmBlock.components(separatedBy: "\n") {
                let parts = line.split(separator: ":", maxSplits: 1)
                guard parts.count == 2 else { continue }
                let key = parts[0].trimmingCharacters(in: .whitespaces).lowercased()
                var val = parts[1].trimmingCharacters(in: .whitespaces)
                if val.hasPrefix("\""), val.hasSuffix("\""), val.count >= 2 {
                    val = String(val.dropFirst().dropLast())
                }
                switch key {
                case "title":
                    if !val.isEmpty { title = val }
                case "author":
                    author = val
                case "source", "url":
                    source = val
                case "tags":
                    let inner = val.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
                    tags = inner.split(separator: ",")
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { !$0.isEmpty }
                default:
                    break
                }
            }
        }

        if title == fallbackTitle {
            for line in body.components(separatedBy: "\n") {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("# ") {
                    title = String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                    break
                }
            }
        }

        return (title.isEmpty ? "Markdown 笔记" : title, author, source, tags, body)
    }

    private func generateVideoThumbnail(for videoURL: URL) async -> (jpegData: Data, width: Int, height: Int)? {
        let asset = AVURLAsset(url: videoURL)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1200, height: 1200)
        do {
            let result = try await generator.image(at: .zero)
            let cgImage = result.image
            let uiImage = UIImage(cgImage: cgImage)
            guard let jpeg = uiImage.jpegData(compressionQuality: 0.85) else { return nil }
            return (jpeg, cgImage.width, cgImage.height)
        } catch {
            return nil
        }
    }

    private func appendLog(_ message: String) {
        let time = Date().formatted(date: .omitted, time: .standard)
        recentLogs.insert("[\(time)] \(message)", at: 0)
        if recentLogs.count > 20 {
            recentLogs = Array(recentLogs.prefix(20))
        }
    }

    private nonisolated static func sanitizeFilename(_ raw: String) -> String {
        let bad = CharacterSet(charactersIn: "/\\:*?\"<>|\n\r")
        let cleaned = raw.components(separatedBy: bad).joined(separator: "-").trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.isEmpty { return "recall" }
        return String(cleaned.prefix(40))
    }

    private static func timestampString() -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyyMMdd-HHmmss"
        return fmt.string(from: Date())
    }
}
