import SwiftUI

struct FeedCardView: View {
    let item: CollectedItem

    private var hasCover: Bool {
        (item.coverLocalPath?.isEmpty == false) || (item.coverRemoteURL?.isEmpty == false)
    }

    private var displayTitle: String {
        let trimmedTitle = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedTitle.isEmpty { return trimmedTitle }
        return item.displayExcerpt
    }

    private var firstVideoDuration: Double? {
        item.mediaItems.first(where: { $0.kind == .video })?.duration
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if hasCover {
                coverView
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(displayTitle)
                    .font(hasCover ? .subheadline.weight(.semibold) : .callout.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(hasCover ? 2 : 4)
                    .multilineTextAlignment(.leading)

                HStack(spacing: 6) {
                    PlatformBadge(platform: item.platform)
                    Spacer(minLength: 4)
                    Text(Self.shortDateLabel(for: item.createdAt))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 4)
            .padding(.top, hasCover ? 0 : 6)
        }
        .padding(AppMetrics.cardPadding)
        .background(
            AppPalette.cardSurface,
            in: RoundedRectangle(cornerRadius: AppMetrics.cardOuterRadius, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: AppMetrics.cardOuterRadius, style: .continuous)
                .stroke(AppPalette.hairline, lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: AppMetrics.cardOuterRadius, style: .continuous))
    }

    private var coverView: some View {
        Color.clear
            .aspectRatio(item.coverAspectRatio, contentMode: .fit)
            .overlay {
                CachedLocalImage(
                    localPath: item.coverLocalPath,
                    remoteURL: item.coverRemoteURL,
                    contentMode: .fill,
                    maxPixelSize: 640
                )
                .allowsHitTesting(false)
            }
            .clipped()
            .overlay(alignment: .topLeading) {
                mediaKindPill
                    .padding(8)
            }
            .overlay(alignment: .bottomTrailing) {
                if item.mediaItems.count > 1 {
                    mediaCountPill(count: item.mediaItems.count)
                        .padding(8)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: AppMetrics.cardInnerRadius, style: .continuous))
            .contentShape(Rectangle())
    }

    @ViewBuilder
    private var mediaKindPill: some View {
        if item.hasVideo {
            HStack(spacing: 3) {
                Image(systemName: "play.fill")
                    .font(.system(size: 8, weight: .bold))
                if let duration = firstVideoDuration, duration > 0 {
                    Text(Self.formatDuration(duration))
                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                } else {
                    Text("视频")
                        .font(.system(size: 10, weight: .semibold))
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 7)
            .padding(.vertical, 3.5)
            .background(.black.opacity(0.56), in: Capsule())
        } else if item.hasLivePhoto {
            HStack(spacing: 3) {
                Image(systemName: "livephoto")
                    .font(.system(size: 9, weight: .semibold))
                Text("LIVE")
                    .font(.system(size: 9.5, weight: .bold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 7)
            .padding(.vertical, 3.5)
            .background(.black.opacity(0.56), in: Capsule())
        }
    }

    private func mediaCountPill(count: Int) -> some View {
        HStack(spacing: 3) {
            Image(systemName: "photo.on.rectangle")
                .font(.system(size: 9, weight: .semibold))
            Text("\(count)")
                .font(.system(size: 10, weight: .semibold).monospacedDigit())
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 6.5)
        .padding(.vertical, 3)
        .background(.black.opacity(0.52), in: Capsule())
    }

    static func estimatedHeight(for item: CollectedItem) -> CGFloat {
        let hasCover = (item.coverLocalPath?.isEmpty == false) || (item.coverRemoteURL?.isEmpty == false)
        guard hasCover else { return 114 }
        return (172.0 / item.coverAspectRatio) + 74.0
    }

    private static func formatDuration(_ seconds: Double) -> String {
        let total = max(Int(seconds.rounded()), 1)
        let mins = total / 60
        let secs = total % 60
        return String(format: "%d:%02d", mins, secs)
    }

    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.unitsStyle = .abbreviated
        return f
    }()

    private static func shortDateLabel(for date: Date) -> String {
        relativeFormatter.localizedString(for: date, relativeTo: Date())
    }
}
