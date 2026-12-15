import Foundation
import Observation

@MainActor
@Observable
final class DebugLogStore {
    enum Level: String {
        case info = "INFO"
        case warning = "WARN"
        case error = "ERROR"
    }

    struct Entry: Identifiable, Hashable {
        let id = UUID()
        let timestamp: Date
        let level: Level
        let category: String
        let message: String
    }

    static let shared = DebugLogStore()

    private(set) var entries: [Entry] = []
    private let maxEntries = 200

    private init() {}

    func log(_ message: String, category: String = "App", level: Level = .info) {
        let entry = Entry(
            timestamp: Date(),
            level: level,
            category: category,
            message: message
        )
        entries.insert(entry, at: 0)
        if entries.count > maxEntries {
            entries.removeLast(entries.count - maxEntries)
        }
    }

    func clear() {
        entries.removeAll()
    }

    func formattedExportText() -> String {
        entries.map { entry in
            "[\(Self.exportFormatter.string(from: entry.timestamp))] [\(entry.level.rawValue)] [\(entry.category)] \(entry.message)"
        }
        .joined(separator: "\n")
    }

    private static let exportFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()
}
