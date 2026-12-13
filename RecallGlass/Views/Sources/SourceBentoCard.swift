import SwiftUI

struct SourceBentoCard: View {
    let platform: SourcePlatform
    let items: [CollectedItem]

    private var previewItems: [CollectedItem] {
        let withCovers = items.filter {
            ($0.coverLocalPath?.isEmpty == false) || ($0.coverRemoteURL?.isEmpty == false)
        }
        let withoutCovers = items.filter {
            ($0.coverLocalPath?.isEmpty != false) && ($0.coverRemoteURL?.isEmpty != false)
        }
        return Array((withCovers + withoutCovers).prefix(3))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            collageStage
                .aspectRatio(1.08, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: AppMetrics.bentoInnerRadius, style: .continuous))

            HStack(spacing: 8) {
                platformIconChip

                Text(platform.displayName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Spacer(minLength: 4)

                Text("\(items.count)")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 2)
        }
        .padding(AppMetrics.bentoPadding)
        .background(
            AppPalette.cardSurface,
            in: RoundedRectangle(cornerRadius: AppMetrics.bentoOuterRadius, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: AppMetrics.bentoOuterRadius, style: .continuous)
                .stroke(AppPalette.hairline, lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: AppMetrics.bentoOuterRadius, style: .continuous))
    }

    @ViewBuilder
    private var collageStage: some View {
        let previews = previewItems
        switch previews.count {
        case 0:
            Rectangle()
                .fill(AppPalette.subtleSurface)
        case 1:
            bentoTile(for: previews[0], maxPixelSize: 640)
        case 2:
            HStack(spacing: 4) {
                bentoTile(for: previews[0], maxPixelSize: 480)
                bentoTile(for: previews[1], maxPixelSize: 480)
            }
        default:
            HStack(spacing: 4) {
                bentoTile(for: previews[0], maxPixelSize: 520)
                VStack(spacing: 4) {
                    bentoTile(for: previews[1], maxPixelSize: 360)
                    bentoTile(for: previews[2], maxPixelSize: 360)
                }
            }
        }
    }

    private func bentoTile(for item: CollectedItem, maxPixelSize: CGFloat) -> some View {
        let hasCover = (item.coverLocalPath?.isEmpty == false) || (item.coverRemoteURL?.isEmpty == false)

        return Color.clear
            .overlay {
                if hasCover {
                    CachedLocalImage(
                        localPath: item.coverLocalPath,
                        remoteURL: item.coverRemoteURL,
                        contentMode: .fill,
                        maxPixelSize: maxPixelSize
                    )
                    .allowsHitTesting(false)
                } else {
                    textFallbackTile(for: item)
                }
            }
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .contentShape(Rectangle())
    }

    private func textFallbackTile(for item: CollectedItem) -> some View {
        ZStack(alignment: .topLeading) {
            AppPalette.subtleSurface
            Text(item.displayExcerpt)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(4)
                .multilineTextAlignment(.leading)
                .padding(8)
        }
    }

    private var platformIconChip: some View {
        Image(systemName: platform.systemIcon)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(platformTint)
            .frame(width: 24, height: 24)
            .background(
                platformTint.opacity(0.13),
                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
            )
    }

    private var platformTint: Color {
        switch platform {
        case .douyin: return .cyan
        case .x: return .primary
        case .xiaohongshu: return .red
        case .bilibili: return .pink
        case .github: return .primary
        case .heybox: return .indigo
        case .coolapk: return .green
        case .web: return .blue
        }
    }
}
