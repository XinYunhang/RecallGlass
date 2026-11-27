import SwiftUI

struct CollectionCardView: View {
    let item: CollectedItem

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if hasCover {
                ZStack(alignment: .topTrailing) {
                    Color.clear
                        .aspectRatio(item.coverAspectRatio, contentMode: .fit)
                        .overlay {
                            CachedLocalImage(
                                localPath: item.coverLocalPath ?? item.mediaItems.first?.localImagePath,
                                remoteURL: item.coverRemoteURL ?? item.mediaItems.first?.remoteImageURL,
                                contentMode: .fill
                            )
                        }
                        .clipped()

                    mediaOverlayBadge
                        .padding(8)
                }
            }

            VStack(alignment: .leading, spacing: 7) {
                if !hasCover {
                    HStack {
                        PlatformBadge(platform: item.platform)
                        Spacer()
                        if item.isPinned {
                            Image(systemName: "pin.fill")
                                .font(.caption2)
                                .foregroundStyle(.orange)
                        }
                    }
                }

                Text(item.displayExcerpt)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(hasCover ? 2 : 5)
                    .multilineTextAlignment(.leading)

                if !item.hashtags.isEmpty {
                    Text(item.hashtags.prefix(3).map { "#\($0)" }.joined(separator: " "))
                        .font(.system(size: 11, weight: .regular))
                        .foregroundStyle(Color.accentColor)
                        .lineLimit(1)
                }

                HStack(spacing: 6) {
                    CachedLocalImage(
                        localPath: item.authorAvatarLocalPath,
                        remoteURL: item.authorAvatarRemoteURL,
                        contentMode: .fill
                    )
                    .frame(width: 18, height: 18)
                    .clipShape(Circle())

                    Text(item.authorName)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    Spacer(minLength: 2)

                    if item.isPinned && hasCover {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(.orange)
                    } else if hasCover {
                        Text(item.platform.displayName)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
        }
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(.primary.opacity(0.06), lineWidth: 0.5)
        )
        .shadow(color: .black.opacity(0.05), radius: 8, x: 0, y: 3)
    }

    private var hasCover: Bool {
        item.coverLocalPath != nil
            || item.coverRemoteURL != nil
            || item.mediaItems.first?.localImagePath != nil
            || item.mediaItems.first?.remoteImageURL != nil
    }

    @ViewBuilder
    private var mediaOverlayBadge: some View {
        if item.hasVideo {
            Image(systemName: "play.fill")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .glassEffect(.regular.tint(.black.opacity(0.35)), in: Circle())
        } else if item.hasLivePhoto {
            HStack(spacing: 3) {
                Image(systemName: "livephoto")
                    .font(.system(size: 10, weight: .semibold))
                Text("LIVE")
                    .font(.system(size: 9.5, weight: .bold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .glassEffect(.regular.tint(.black.opacity(0.35)), in: Capsule())
        } else if item.mediaItems.count > 1 {
            HStack(spacing: 3) {
                Image(systemName: "square.stack.fill")
                    .font(.system(size: 9))
                Text("\(item.mediaItems.count)")
                    .font(.system(size: 10, weight: .semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 7)
            .padding(.vertical, 3.5)
            .glassEffect(.regular.tint(.black.opacity(0.35)), in: Capsule())
        }
    }
}
