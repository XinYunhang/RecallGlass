import SwiftUI
import SwiftData

extension Notification.Name {
    static let recallProcessPendingQueue = Notification.Name("RecallProcessPendingQueue")
}

@main
struct RecallGlassApp: App {
    let modelContainer: ModelContainer

    init() {
        let schema = Schema([CollectedItem.self])
        let config = ModelConfiguration(
            "RecallGlassV2",
            schema: schema,
            url: AppGroupConfig.databaseURL,
            allowsSave: true,
            cloudKitDatabase: .none
        )
        do {
            self.modelContainer = try ModelContainer(for: schema, configurations: [config])
        } catch {
            let fallback = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
            do {
                self.modelContainer = try ModelContainer(for: schema, configurations: [fallback])
            } catch {
                fatalError("无法初始化数据库: \(error)")
            }
        }
    }

    var body: some Scene {
        WindowGroup {
            RootStageView()
                .tint(AppPalette.inkAccent)
                .onOpenURL { url in
                    if url.scheme?.lowercased() == AppGroupConfig.urlScheme {
                        NotificationCenter.default.post(name: .recallProcessPendingQueue, object: nil)
                    }
                }
        }
        .modelContainer(modelContainer)
    }
}
