import Foundation

struct PendingImportEntry: Codable, Identifiable, Hashable {
    let id: UUID
    let rawInput: String
    let extractedURL: String
    let createdAt: Date

    init(id: UUID = UUID(), rawInput: String, extractedURL: String, createdAt: Date = Date()) {
        self.id = id
        self.rawInput = rawInput
        self.extractedURL = extractedURL
        self.createdAt = createdAt
    }
}

enum AppGroupConfig {
    static let groupID = "group.com.xinyunhang.recallglass"
    static let urlScheme = "recallglass"
    static let importDeepLink = URL(string: "recallglass://import")!
    static let pendingQueueFilename = "pending_imports.json"

    static var isAppGroupAvailable: Bool {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID) != nil
    }

    static var containerURL: URL {
        if let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID) {
            return groupURL
        }
        let fallback = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        try? FileManager.default.createDirectory(at: fallback, withIntermediateDirectories: true)
        return fallback
    }

    static var databaseURL: URL {
        let dir = containerURL.appendingPathComponent("Database", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("RecallGlassV2.store")
    }

    static var mediaRootURL: URL {
        let dir = containerURL.appendingPathComponent("Media", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static var pendingQueueURL: URL {
        containerURL.appendingPathComponent(pendingQueueFilename)
    }

    static func resolveMediaURL(relativePath: String?) -> URL? {
        guard let relativePath, !relativePath.isEmpty else { return nil }
        let url = mediaRootURL.appendingPathComponent(relativePath)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    @discardableResult
    static func enqueuePendingImport(rawInput: String, extractedURL: String) -> Bool {
        let queueURL = pendingQueueURL
        let entry = PendingImportEntry(rawInput: rawInput, extractedURL: extractedURL)
        var success = false
        let coordinator = NSFileCoordinator()
        var coordError: NSError?

        coordinator.coordinate(writingItemAt: queueURL, options: .forMerging, error: &coordError) { url in
            var existing: [PendingImportEntry] = []
            if let data = try? Data(contentsOf: url),
               let decoded = try? JSONDecoder().decode([PendingImportEntry].self, from: data) {
                existing = decoded
            }
            if !existing.contains(where: { $0.extractedURL == extractedURL }) {
                existing.append(entry)
            }
            if let encoded = try? JSONEncoder().encode(existing) {
                try? encoded.write(to: url, options: .atomic)
                success = true
            }
        }
        return success && coordError == nil
    }

    static func drainPendingImports() -> [PendingImportEntry] {
        let queueURL = pendingQueueURL
        guard FileManager.default.fileExists(atPath: queueURL.path) else { return [] }
        var drained: [PendingImportEntry] = []
        let coordinator = NSFileCoordinator()
        var coordError: NSError?

        coordinator.coordinate(writingItemAt: queueURL, options: .forReplacing, error: &coordError) { url in
            if let data = try? Data(contentsOf: url),
               let decoded = try? JSONDecoder().decode([PendingImportEntry].self, from: data) {
                drained = decoded
            }
            try? FileManager.default.removeItem(at: url)
        }
        return drained
    }
}
