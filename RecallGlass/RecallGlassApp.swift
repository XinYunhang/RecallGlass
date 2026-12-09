import SwiftUI
import SwiftData

extension Notification.Name {
    static let recallProcessPendingQueue = Notification.Name("RecallProcessPendingQueue")
}

@main
struct RecallGlassApp: App {
    let modelContainer: ModelContainer

    init() {
        WiredTransferManager.shared.ensureDirectoriesExist()
        let schema = Schema([
            CollectedItem.self,
            CollectionFolder.self
        ])
        let dbURL = AppGroupConfig.databaseURL
        let config = ModelConfiguration(
            "RecallGlass",
            schema: schema,
            url: dbURL,
            allowsSave: true,
            cloudKitDatabase: .none
        )
        do {
            self.modelContainer = try ModelContainer(for: schema, configurations: [config])
        } catch {
            // Fallback to default SwiftData container if App Group path cannot be opened
            let fallbackConfig = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
            do {
                self.modelContainer = try ModelContainer(for: schema, configurations: [fallbackConfig])
            } catch {
                fatalError("无法初始化数据库: \(error)")
            }
        }
    }

    var body: some Scene {
        WindowGroup {
            HomeFeedView()
                .onOpenURL { url in
                    if url.scheme?.lowercased() == AppGroupConfig.urlScheme {
                        NotificationCenter.default.post(name: .recallProcessPendingQueue, object: nil)
                    }
                }
        }
        .modelContainer(modelContainer)
    }
}
