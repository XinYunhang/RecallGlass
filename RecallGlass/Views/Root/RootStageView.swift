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
    @State private var drawerHapticTick = 0

    private let drawerWidth: CGFloat = 296

    private var isAtRootStage: Bool {
        path.isEmpty && !isDrawerOpen && !isComposerOpen
    }

    var body: some View {
        ZStack(alignment: .leading) {
            if isDrawerOpen {
                SidebarDrawerView(
                    items: items,
                    activeFilter: $activeFilter,
                    onClose: closeDrawer,
                    onOpenSettings: openSettingsFromDrawer
                )
                .frame(width: drawerWidth)
                .transition(.offset(x: -44))
            }

            mainStageLayer
                .mask {
                    RoundedRectangle(cornerRadius: isDrawerOpen ? 44 : 0, style: .continuous)
                        .ignoresSafeArea()
                }
                .background {
                    RoundedRectangle(cornerRadius: isDrawerOpen ? 44 : 0, style: .continuous)
                        .fill(AppPalette.canvas)
                        .ignoresSafeArea()
                        .shadow(
                            color: .black.opacity(isDrawerOpen ? 0.14 : 0),
                            radius: isDrawerOpen ? 24 : 0,
                            x: -8,
                            y: 0
                        )
                }
                .offset(x: isDrawerOpen ? drawerWidth : 0)

            if isComposerOpen {
                KeyboardFloatingComposer(onDismiss: closeComposer)
                    .transition(.opacity)
                    .zIndex(20)
            }
        }
        .background(AppPalette.drawerCanvas.ignoresSafeArea())
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.7), trigger: drawerHapticTick)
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

    private var mainStageLayer: some View {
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
                floatingAddCapsule
            }

            if isDrawerOpen {
                Color.clear
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture(perform: closeDrawer)
                    .gesture(
                        DragGesture(minimumDistance: 20)
                            .onEnded { value in
                                if value.translation.width < -36 {
                                    closeDrawer()
                                }
                            }
                    )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppPalette.canvas.ignoresSafeArea())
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

    private var floatingAddCapsule: some View {
        VStack {
            Spacer()
            Button(action: openComposer) {
                HStack(spacing: 6) {
                    Image(systemName: "plus")
                        .font(.system(size: 16, weight: .semibold))
                    Text("添加")
                        .font(.subheadline.weight(.semibold))
                }
                .foregroundStyle(AppPalette.inkAccent)
                .padding(.horizontal, 22)
                .padding(.vertical, 13)
                .background(AppPalette.cardSurface.opacity(0.01), in: Capsule())
                .glassEffect(.regular.interactive(), in: Capsule())
                .overlay(
                    Capsule()
                        .stroke(AppPalette.hairline, lineWidth: 0.75)
                )
                .shadow(color: .black.opacity(0.10), radius: 14, y: 6)
                .contentShape(Capsule())
            }
            .buttonStyle(CardPressButtonStyle())
            .contentShape(Capsule())
            .accessibilityLabel("新建收藏")
            .padding(.bottom, 16)
        }
    }

    private func openDrawer() {
        guard !isDrawerOpen else { return }
        drawerHapticTick += 1
        withAnimation(.spring(response: 0.32, dampingFraction: 0.88)) {
            isDrawerOpen = true
        }
    }

    private func closeDrawer() {
        guard isDrawerOpen else { return }
        drawerHapticTick += 1
        withAnimation(.spring(response: 0.30, dampingFraction: 0.90)) {
            isDrawerOpen = false
        }
    }

    private func openComposer() {
        withAnimation(.spring(response: 0.30, dampingFraction: 0.88)) {
            isComposerOpen = true
        }
    }

    private func closeComposer() {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.90)) {
            isComposerOpen = false
        }
    }

    private func openSettingsFromDrawer() {
        closeDrawer()
        showingSettings = true
    }
}
