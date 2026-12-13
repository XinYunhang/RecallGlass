import Foundation

final class LinkBackupService {
    static let shared = LinkBackupService()

    private let filename = "RecallLinksBackup.md"
    private let header = """
    # RecallGlass Links Backup

    > 轻量级纯文本链接账本（不含本地媒体文件，支持在设置页随时导出或恢复导入）。

    """

    private init() {}

    var backupFileURL: URL {
        let url = AppGroupConfig.containerURL.appendingPathComponent(filename)
        if !FileManager.default.fileExists(atPath: url.path) {
            try? header.write(to: url, atomically: true, encoding: .utf8)
        }
        return url
    }

    @discardableResult
    func syncAll(items: [CollectedItem]) -> Int {
        var seen = Set<String>()
        var lines: [String] = []

        let sorted = items.sorted { $0.createdAt > $1.createdAt }
        for item in sorted {
            let link = primaryLink(for: item)
            guard !link.isEmpty else { continue }
            let key = link.lowercased()
            guard seen.insert(key).inserted else { continue }
            lines.append(formatEntry(item: item, link: link))
        }

        let content = header + lines.joined(separator: "\n") + (lines.isEmpty ? "" : "\n")
        try? content.write(to: backupFileURL, atomically: true, encoding: .utf8)
        return lines.count
    }

    func appendIfNeeded(item: CollectedItem) {
        let link = primaryLink(for: item)
        guard !link.isEmpty else { return }

        let fileURL = backupFileURL
        let existing = (try? String(contentsOf: fileURL, encoding: .utf8)) ?? header
        if existing.lowercased().contains("(\(link.lowercased()))") {
            return
        }

        let entry = formatEntry(item: item, link: link)
        let separator = existing.hasSuffix("\n") ? "" : "\n"
        let updated = existing + separator + entry + "\n"
        try? updated.write(to: fileURL, atomically: true, encoding: .utf8)
    }

    func backupStats() -> (entryCount: Int, byteSize: Int64) {
        let fileURL = backupFileURL
        let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path)
        let bytes = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        let text = (try? String(contentsOf: fileURL, encoding: .utf8)) ?? ""
        let count = text
            .components(separatedBy: .newlines)
            .filter { $0.trimmingCharacters(in: .whitespaces).hasPrefix("- [") }
            .count
        return (count, bytes)
    }

    func extractURLs(fromMarkdownURL fileURL: URL) throws -> [URL] {
        let accessed = fileURL.startAccessingSecurityScopedResource()
        defer {
            if accessed {
                fileURL.stopAccessingSecurityScopedResource()
            }
        }
        let text = try String(contentsOf: fileURL, encoding: .utf8)
        return LinkSanitizer.extractAllURLs(from: text)
    }

    private func primaryLink(for item: CollectedItem) -> String {
        let raw = item.canonicalURL.isEmpty ? item.sourceURL : item.canonicalURL
        return raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func formatEntry(item: CollectedItem, link: String) -> String {
        let rawTitle = item.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? item.displayExcerpt
            : item.title
        let cleanTitle = rawTitle
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "[", with: "【")
            .replacingOccurrences(of: "]", with: "】")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let shortTitle = cleanTitle.isEmpty ? item.platform.displayName : String(cleanTitle.prefix(60))
        let dateStr = Self.dateFormatter.string(from: item.createdAt)
        return "- [\(shortTitle)](\(link)) · \(item.platform.displayName) · \(dateStr)"
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()
}
