import SwiftUI
import SwiftData

enum AppTab: Hashable {
    case feed
    case add
    case sources
}

struct RootTabView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase

    @Query(sort: \CollectedItem.createdAt, order: .reverse)
    private var items: [CollectedItem]

    @State private var selectedTab: AppTab = .feed
    @State private var showingAddSheet = false

    private var tabSelection: Binding<AppTab> {
        Binding(
            get: { selectedTab },
            set: { newValue in
                if newValue == .add {
                    showingAddSheet = true
                } else {
                    selectedTab = newValue
                }
            }
        )
    }

    var body: some View {
        TabView(selection: tabSelection) {
            Tab("瀑布流", systemImage: "square.grid.2x2", value: AppTab.feed) {
                FeedTabView(items: items) {
                    showingAddSheet = true
                }
            }

            Tab("添加", systemImage: "plus.circle.fill", value: AppTab.add) {
                DotGridBackground()
            }

            Tab("分类", systemImage: "square.stack.3d.up", value: AppTab.sources) {
                SourcesTabView(items: items) {
                    showingAddSheet = true
                }
            }
        }
        .sheet(isPresented: $showingAddSheet) {
            AddLinkSheet()
        }
        .task {
            _ = await ContentImportManager.shared.processPendingShareQueue(modelContext: modelContext)
        }
        .onChange(of: scenePhase) { _, newPhase in
            guard newPhase == .active else { return }
            Task {
                _ = await ContentImportManager.shared.processPendingShareQueue(modelContext: modelContext)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .recallProcessPendingQueue)) { _ in
            Task {
                _ = await ContentImportManager.shared.processPendingShareQueue(modelContext: modelContext)
            }
        }
    }
}
