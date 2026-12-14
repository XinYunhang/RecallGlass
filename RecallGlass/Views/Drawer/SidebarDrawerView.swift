import SwiftUI

struct SidebarDrawerView: View {
    let items: [CollectedItem]
    @Binding var activeFilter: FeedFilter
    let onClose: () -> Void
    let onRandomWalk: () -> Void
    let onOpenSettings: () -> Void

    private var platformCounts: [(platform: SourcePlatform, count: Int)] {
        let grouped = Dictionary(grouping: items, by: \.platform)
        return SourcePlatform.allCases
            .compactMap { platform -> (SourcePlatform, Int)? in
                let count = grouped[platform]?.count ?? 0
                return count > 0 ? (platform, count) : nil
            }
            .sorted { $0.1 > $1.1 }
    }

    private var tagCounts: [(tag: String, count: Int)] {
        var displayMap: [String: String] = [:]
        var counts: [String: Int] = [:]
        for item in items {
            for raw in item.hashtags {
                let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { continue }
                let key = trimmed.lowercased()
                if displayMap[key] == nil { displayMap[key] = trimmed }
                counts[key, default: 0] += 1
            }
        }
        return counts
            .map { (displayMap[$0.key] ?? $0.key, $0.value) }
            .sorted { lhs, rhs in
                if lhs.1 != rhs.1 { return lhs.1 > rhs.1 }
                return lhs.0.localizedCaseInsensitiveCompare(rhs.0) == .orderedAscending
            }
    }

    var body: some View {
        ZStack(alignment: .leading) {
            Color.black.opacity(0.30)
                .ignoresSafeArea()
                .onTapGesture(perform: onClose)

            drawerPanel
                .containerRelativeFrame(.horizontal) { width, _ in
                    min(width * 0.78, 336)
                }
                .transition(.move(edge: .leading))
                .gesture(
                    DragGesture(minimumDistance: 28)
                        .onEnded { value in
                            if value.translation.width < -48 {
                                onClose()
                            }
                        }
                )
        }
    }

    private var drawerPanel: some View {
        VStack(spacing: 0) {
            topHeader
                .padding(.horizontal, 18)
                .padding(.top, 14)
                .padding(.bottom, 10)

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    ActivityHeatmapView(items: items)

                    primarySection

                    if !platformCounts.isEmpty {
                        platformsSection
                    }

                    if !tagCounts.isEmpty {
                        tagsSection
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 32)
            }
        }
        .frame(maxHeight: .infinity)
        .background(AppPalette.canvas.ignoresSafeArea())
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(AppPalette.hairline)
                .frame(width: 0.5)
                .ignoresSafeArea()
        }
        .shadow(color: .black.opacity(0.14), radius: 20, x: 6, y: 0)
    }

    private var topHeader: some View {
        HStack(spacing: 8) {
            Image(systemName: "bookmark.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(AppPalette.inkCapsuleText)
                .frame(width: 26, height: 26)
                .background(AppPalette.inkAccent, in: RoundedRectangle(cornerRadius: 7, style: .continuous))

            Text("Recall")
                .font(.title3.weight(.bold))
                .foregroundStyle(.primary)

            Spacer()

            Button {
                onOpenSettings()
            } label: {
                Image(systemName: "gearshape")
                    .font(.body.weight(.medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 34, height: 34)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("设置")
        }
    }

    private var primarySection: some View {
        VStack(spacing: 4) {
            drawerRow(
                icon: "square.grid.2x2",
                title: "全部收藏",
                count: items.count,
                isSelected: activeFilter == .all
            ) {
                activeFilter = .all
                onClose()
            }

            drawerRow(
                icon: "shuffle",
                title: "随机漫步",
                count: nil,
                isSelected: false
            ) {
                onRandomWalk()
            }
            .disabled(items.isEmpty)
            .opacity(items.isEmpty ? 0.45 : 1)
        }
    }

    private var platformsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("来源平台")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)

            VStack(spacing: 2) {
                ForEach(platformCounts, id: \.platform) { entry in
                    drawerRow(
                        icon: entry.platform.systemIcon,
                        iconTint: AppPalette.platformTint(for: entry.platform),
                        title: entry.platform.displayName,
                        count: entry.count,
                        isSelected: activeFilter == .platform(entry.platform)
                    ) {
                        activeFilter = .platform(entry.platform)
                        onClose()
                    }
                }
            }
        }
    }

    private var tagsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("标签")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)

            VStack(spacing: 2) {
                ForEach(tagCounts, id: \.tag) { entry in
                    drawerRow(
                        icon: "number",
                        title: entry.tag,
                        count: entry.count,
                        isSelected: activeFilter == .tag(entry.tag)
                    ) {
                        activeFilter = .tag(entry.tag)
                        onClose()
                    }
                }
            }
        }
    }

    private func drawerRow(
        icon: String,
        iconTint: Color = .secondary,
        title: String,
        count: Int?,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isSelected ? AppPalette.inkCapsuleText : iconTint)
                    .frame(width: 20)

                Text(title)
                    .font(.subheadline.weight(isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? AppPalette.inkCapsuleText : .primary)
                    .lineLimit(1)

                Spacer(minLength: 6)

                if let count {
                    Text("\(count)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(isSelected ? AppPalette.inkCapsuleText.opacity(0.85) : .secondary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .background(
                isSelected ? AppPalette.inkAccent : Color.clear,
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
