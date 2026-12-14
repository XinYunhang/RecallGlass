import SwiftUI
import SwiftData

struct RootStageView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase

    @Query(sort: \CollectedItem.createdAt, order: .reverse)
    private var items: [CollectedItem]

    @State private var path = NavigationPath()
    @State private var activeFilter: FeedFilter = .all
    @State private var isDrawerOpen = false
    @State private var isComposerOpen = false
    @State private var showingSettings = false

    private var isAtRootStage: Bool {
        path.isEmpty && !isDrawerOpen && !isComposerOpen
    }

    var body: some View {
        ZStack {
            MainFeedStageView(
                items: items,
                path: $path,
                activeFilter: $activeFilter,
                onOpenDrawer: openDrawer,
                onOpenComposer: openComposer
            )

            if isAtRootStage {
                leftEdgeSwipeZone
                floatingAddButton
            }

            if isDrawerOpen {
                SidebarDrawerView(
                    items: items,
                    activeFilter: $activeFilter,
                    onClose: closeDrawer,
                    onRandomWalk: triggerRandomWalk,
                    onOpenSettings: openSettingsFromDrawer
                )
                .zIndex(10)
            }

            if isComposerOpen {
                KeyboardFloatingComposer(onDismiss: closeComposer)
                    .zIndex(20)
            }
        }
        .sheet(isPresented: $showingSettings) {
            SettingsSheet(items: items)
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

    private var leftEdgeSwipeZone: some View {
        HStack {
            Color.clear
                .frame(width: 22)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 20)
                        .onEnded { value in
                            if value.translation.width > 42 && abs(value.translation.height) < 80 {
                                openDrawer()
                            }
                        }
                )
            Spacer()
        }
        .ignoresSafeArea()
    }

    private var floatingAddButton: some View {
        VStack {
            Spacer()
            Button(action: openComposer) {
                Image(systemName: "plus")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(AppPalette.inkAccent)
                    .frame(width: 56, height: 56)
                    .glassEffect(.regular.interactive(), in: Circle())
                    .shadow(color: .black.opacity(0.12), radius: 14, y: 6)
            }
            .buttonStyle(CardPressButtonStyle())
            .accessibilityLabel("新建收藏")
            .padding(.bottom, 16)
        }
    }

    private func openDrawer() {
        withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
            isDrawerOpen = true
        }
    }

    private func closeDrawer() {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.88)) {
            isDrawerOpen = false
        }
    }

    private func openComposer() {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
            isComposerOpen = true
        }
    }

    private func closeComposer() {
        withAnimation(.spring(response: 0.24, dampingFraction: 0.90)) {
            isComposerOpen = false
        }
    }

    private func openSettingsFromDrawer() {
        closeDrawer()
        showingSettings = true
    }

    private func triggerRandomWalk() {
        guard let randomItem = items.randomElement() else { return }
        closeDrawer()
        path.append(randomItem.id)
    }
}
