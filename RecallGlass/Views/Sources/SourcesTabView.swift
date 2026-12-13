import SwiftUI

struct SourcesTabView: View {
    let items: [CollectedItem]
    let onTapAdd: () -> Void

    @Namespace private var sourceCardZoomNamespace

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    private var groupedByPlatform: [SourcePlatform: [CollectedItem]] {
        Dictionary(grouping: items, by: \.platform)
    }

    private var activePlatforms: [SourcePlatform] {
        let grouped = groupedByPlatform
        return SourcePlatform.allCases
            .filter { !(grouped[$0]?.isEmpty ?? true) }
            .sorted { lhs, rhs in
                let leftItems = grouped[lhs] ?? []
                let rightItems = grouped[rhs] ?? []
                if leftItems.count != rightItems.count {
                    return leftItems.count > rightItems.count
                }
                let leftDate = leftItems.first?.createdAt ?? .distantPast
                let rightDate = rightItems.first?.createdAt ?? .distantPast
                return leftDate > rightDate
            }
    }

    var body: some View {
        let grouped = groupedByPlatform
        let platforms = activePlatforms

        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    ImportProgressBanner()

                    if platforms.isEmpty {
                        emptySourcesView
                    } else {
                        LazyVGrid(columns: columns, spacing: 12) {
                            ForEach(platforms, id: \.self) { platform in
                                let platformItems = grouped[platform] ?? []
                                NavigationLink(value: platform) {
                                    SourceBentoCard(platform: platform, items: platformItems)
                                }
                                .buttonStyle(.plain)
                                .matchedTransitionSource(id: platform, in: sourceCardZoomNamespace) { source in
                                    source.clipShape(
                                        RoundedRectangle(cornerRadius: AppMetrics.bentoOuterRadius, style: .continuous)
                                    )
                                }
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.top, 4)
                        .padding(.bottom, 24)
                    }
                }
            }
            .background(DotGridBackground())
            .navigationTitle("分类")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(action: onTapAdd) {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("新建收藏")
                }
            }
            .navigationDestination(for: SourcePlatform.self) { platform in
                let platformItems = items.filter { $0.platform == platform }
                SourceFeedView(
                    platform: platform,
                    items: platformItems,
                    onTapAdd: onTapAdd
                )
                .navigationTransition(.zoom(sourceID: platform, in: sourceCardZoomNamespace))
            }
        }
    }

    private var emptySourcesView: some View {
        ContentUnavailableView {
            Label("暂无来源分类", systemImage: "square.stack.3d.up")
        } description: {
            Text("导入内容后会自动按抖音、X、小红书、B站、网页等来源生成拼图卡片。")
        } actions: {
            Button(action: onTapAdd) {
                Text("新建收藏")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppPalette.inkCapsuleText)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(AppPalette.inkCapsule, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.top, 64)
    }
}
