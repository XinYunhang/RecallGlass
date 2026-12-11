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
                                contentMode: .fill,
                                maxPixelSize: 480
                            )
                        }
                        .clipped()

                    mediaOverlayBadge
                        .padding(8)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                if !hasCover {
                    HStack {
                        PlatformBadge(platform: item.platform)
                        Spacer()
                        if item.isPinned {
                            Circle()
                                .fill(SwissEditorialPalette.persimmon)
                                .frame(width: 6, height: 6)
                        }
                    }
                }

                Text(primaryTitle)
                    .font(.system(size: 13.5, weight: .semibold))
                    .tracking(-0.15)
                    .lineSpacing(2)
                    .foregroundStyle(.primary)
                    .lineLimit(hasCover ? 2 : 5)
                    .multilineTextAlignment(.leading)

                if !item.hashtags.isEmpty {
                    Text(item.hashtags.prefix(2).map { "#\($0)" }.joined(separator: " "))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(SwissEditorialPalette.klein)
                        .lineLimit(1)
                }

                HStack(spacing: 6) {
                    CachedLocalImage(
                        localPath: item.authorAvatarLocalPath,
                        remoteURL: item.authorAvatarRemoteURL,
                        contentMode: .fill,
                        maxPixelSize: 96
                    )
                    .frame(width: 16, height: 16)
                    .clipShape(Circle())

                    Text(item.authorName)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    Spacer(minLength: 2)

                    if item.isPinned && hasCover {
                        Circle()
                            .fill(SwissEditorialPalette.persimmon)
                            .frame(width: 5.5, height: 5.5)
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
        .background(SwissEditorialPalette.cardSurface)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(SwissEditorialPalette.hairline, lineWidth: 0.6)
        )
        .shadow(color: .black.opacity(0.045), radius: 6, x: 0, y: 2)
    }

    private var primaryTitle: String {
        let t = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? item.displayExcerpt : t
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
                .background(.black.opacity(0.46), in: Circle())
                .overlay(Circle().stroke(Color.white.opacity(0.22), lineWidth: 0.5))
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
            .background(.black.opacity(0.46), in: Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(0.22), lineWidth: 0.5))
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
            .background(.black.opacity(0.46), in: Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(0.22), lineWidth: 0.5))
        }
    }
}
