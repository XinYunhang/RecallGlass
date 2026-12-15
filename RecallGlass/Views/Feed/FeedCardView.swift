import SwiftUI

struct FeedCardView: View {
    let item: CollectedItem

    @Environment(\.colorScheme) private var colorScheme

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

    /// Prevents ultrawide banners (e.g. GitHub OG social previews) from cropping edge text.
    private var usesFitForWideBanner: Bool {
        if item.platform == .github { return true }
        return item.coverAspectRatio >= 1.55
    }

    private var displayAspectRatio: CGFloat {
        if item.platform == .github && item.coverWidth == 3 && item.coverHeight == 4 {
            return 1.85
        }
        return item.coverAspectRatio
    }

    var body: some View {
        let outerShape = RoundedRectangle(cornerRadius: AppMetrics.cardOuterRadius, style: .continuous)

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
        .background(AppPalette.cardSurface, in: outerShape)
        .overlay(
            outerShape
                .inset(by: 0.5)
                .stroke(AppPalette.innerHighlight, lineWidth: 0.5)
        )
        .overlay(
            outerShape
                .stroke(AppPalette.hairline, lineWidth: 0.75)
        )
        .shadow(
            color: Color.black.opacity(colorScheme == .dark ? 0.22 : 0.035),
            radius: 2,
            y: 1
        )
        .shadow(
            color: Color.black.opacity(colorScheme == .dark ? 0.28 : 0.055),
            radius: 10,
            y: 4
        )
        .contentShape(outerShape)
    }

    private var coverView: some View {
        let innerShape = RoundedRectangle(cornerRadius: AppMetrics.cardInnerRadius, style: .continuous)
        return Color.clear
            .aspectRatio(displayAspectRatio, contentMode: .fit)
            .background(AppPalette.subtleSurface)
            .overlay {
                CachedLocalImage(
                    localPath: item.coverLocalPath,
                    remoteURL: item.coverRemoteURL,
                    contentMode: usesFitForWideBanner ? .fit : .fill,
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
            .clipShape(innerShape)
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
        let ratio = (item.platform == .github && item.coverWidth == 3 && item.coverHeight == 4)
            ? 1.85
            : item.coverAspectRatio
        return (172.0 / ratio) + 74.0
    }

    private static func formatDuration(_ seconds: Double) -> String {
        let total = max(Int(seconds.rounded()), 1)
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.unitsStyle = .abbreviated
        return f
    }()

    private static func shortDateLabel(for date: Date) -> String {
        let delta = Date().timeIntervalSince(date)
        if delta < 60 {
            return "刚刚"
        }
        return relativeFormatter.localizedString(for: date, relativeTo: Date())
    }
}
