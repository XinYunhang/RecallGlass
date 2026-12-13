import SwiftUI

struct CollectionCardView: View {
    let item: CollectedItem
    var fixedWidth: CGFloat? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if hasCover {
                if let fixedWidth {
                    let coverHeight = fixedWidth / max(item.coverAspectRatio, 0.45)
                    CachedLocalImage(
                        localPath: item.coverLocalPath ?? item.mediaItems.first?.localImagePath,
                        remoteURL: item.coverRemoteURL ?? item.mediaItems.first?.remoteImageURL,
                        contentMode: .fill,
                        maxPixelSize: 480
                    )
                    .frame(width: fixedWidth, height: coverHeight)
                    .clipped()
                } else {
                    Color.clear
                        .aspectRatio(item.coverAspectRatio, contentMode: .fit)
                        .overlay {
                            GeometryReader { imgGeo in
                                CachedLocalImage(
                                    localPath: item.coverLocalPath ?? item.mediaItems.first?.localImagePath,
                                    remoteURL: item.coverRemoteURL ?? item.mediaItems.first?.remoteImageURL,
                                    contentMode: .fill,
                                    maxPixelSize: 480
                                )
                                .frame(width: imgGeo.size.width, height: imgGeo.size.height)
                                .clipped()
                            }
                        }
                        .clipped()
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
}
