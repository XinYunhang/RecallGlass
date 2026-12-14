import SwiftUI

struct DetailMetadataCard: View {
    let item: CollectedItem
    let openableURL: URL?
    let onOpenOriginal: (URL) -> Void
    let onEditTags: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !item.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(item.title)
                    .font(.title3.weight(.semibold))
                    .textSelection(.enabled)
            }

            if !item.bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(item.bodyText)
                    .font(.body)
                    .foregroundStyle(.primary.opacity(0.88))
                    .lineSpacing(4)
                    .textSelection(.enabled)
            }

            if let quoted = item.quotedPost {
                quotedPostBlock(quoted)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(item.hashtags, id: \.self) { tag in
                        Text("#\(tag)")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(AppPalette.subtleSurface, in: Capsule())
                    }

                    Button(action: onEditTags) {
                        HStack(spacing: 3) {
                            Image(systemName: "plus")
                                .font(.system(size: 10, weight: .semibold))
                            Text("标签")
                                .font(.caption.weight(.medium))
                        }
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(AppPalette.subtleSurface, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider()

            authorInfoRow

            if let url = openableURL {
                Button {
                    onOpenOriginal(url)
                } label: {
                    HStack {
                        Text("在浏览器中打开原文")
                            .font(.subheadline.weight(.medium))
                        Spacer()
                        Image(systemName: "arrow.up.right.square")
                    }
                    .foregroundStyle(.primary)
                    .padding(12)
                    .background(
                        AppPalette.subtleSurface,
                        in: RoundedRectangle(cornerRadius: AppMetrics.cardInnerRadius, style: .continuous)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .background(
            AppPalette.cardSurface,
            in: RoundedRectangle(cornerRadius: AppMetrics.cardOuterRadius, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: AppMetrics.cardOuterRadius, style: .continuous)
                .stroke(AppPalette.hairline, lineWidth: 1)
        )
    }

    private func quotedPostBlock(_ quoted: QuotedPost) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(quoted.authorName)
                    .font(.caption.weight(.semibold))
                if !quoted.authorHandle.isEmpty {
                    Text(quoted.authorHandle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Text(quoted.text)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            AppPalette.subtleSurface,
            in: RoundedRectangle(cornerRadius: AppMetrics.cardInnerRadius, style: .continuous)
        )
    }

    private var authorInfoRow: some View {
        HStack(spacing: 10) {
            CachedLocalImage(
                localPath: item.authorAvatarLocalPath,
                remoteURL: item.authorAvatarRemoteURL,
                contentMode: .fill,
                maxPixelSize: 160
            )
            .frame(width: 36, height: 36)
            .clipShape(Circle())

            VStack(alignment: .leading, spacing: 2) {
                Text(item.authorName.isEmpty ? item.platform.displayName : item.authorName)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                HStack(spacing: 6) {
                    if !item.authorHandle.isEmpty {
                        Text(item.authorHandle)
                            .lineLimit(1)
                    }
                    Text((item.publishedAt ?? item.createdAt).formatted(date: .abbreviated, time: .shortened))
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)
            PlatformBadge(platform: item.platform)
        }
    }
}
