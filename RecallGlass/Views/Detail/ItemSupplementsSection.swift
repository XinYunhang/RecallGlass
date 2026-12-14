import SwiftUI
import UIKit

struct ItemSupplementsSection: View {
    let supplements: [PostSupplement]
    let onTapAdd: () -> Void
    let onOpenMedia: ([MediaAsset], Int) -> Void
    let onDelete: (PostSupplement) -> Void

    @Environment(\.openURL) private var openURL

    private var orderedSupplements: [PostSupplement] {
        supplements.sorted { $0.createdAt < $1.createdAt }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !orderedSupplements.isEmpty {
                HStack(spacing: 6) {
                    Text("补充内容")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text("\(orderedSupplements.count)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 4)

                ForEach(orderedSupplements) { supplement in
                    supplementCard(supplement)
                }
            }

            addButton
        }
    }

    private func supplementCard(_ supplement: PostSupplement) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if !supplement.trimmedText.isEmpty {
                textBlock(for: supplement)
            } else if supplement.kind == .comment {
                commentBadge
            }

            if !supplement.mediaAssets.isEmpty {
                mediaStrip(assets: supplement.mediaAssets)
            }

            if let url = supplement.parsedLinkURL, let domain = supplement.linkDomainLabel {
                Link(destination: url) {
                    HStack(spacing: 5) {
                        Image(systemName: "link")
                            .font(.system(size: 11, weight: .semibold))
                        Text(domain)
                            .font(.caption.weight(.medium))
                            .lineLimit(1)
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 9.5, weight: .semibold))
                    }
                    .foregroundStyle(.primary.opacity(0.82))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(AppPalette.subtleSurface, in: Capsule())
                }
            }

            Text(supplement.createdAt.formatted(date: .abbreviated, time: .shortened))
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            AppPalette.cardSurface,
            in: RoundedRectangle(cornerRadius: AppMetrics.cardOuterRadius, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: AppMetrics.cardOuterRadius, style: .continuous)
                .stroke(AppPalette.hairline, lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: AppMetrics.cardOuterRadius, style: .continuous))
        .contextMenu {
            supplementContextMenu(supplement)
        }
    }

    @ViewBuilder
    private func textBlock(for supplement: PostSupplement) -> some View {
        if supplement.kind == .comment {
            HStack(alignment: .top, spacing: 10) {
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(Color.secondary.opacity(0.32))
                    .frame(width: 2.5)

                VStack(alignment: .leading, spacing: 5) {
                    commentBadge
                    Text(supplement.trimmedText)
                        .font(.subheadline)
                        .foregroundStyle(.primary.opacity(0.76))
                        .lineSpacing(3.5)
                        .textSelection(.enabled)
                }
            }
        } else {
            Text(supplement.trimmedText)
                .font(.subheadline)
                .foregroundStyle(.primary)
                .lineSpacing(3.5)
                .textSelection(.enabled)
        }
    }

    private var commentBadge: some View {
        HStack(spacing: 4) {
            Image(systemName: "quote.opening")
                .font(.system(size: 9.5, weight: .semibold))
            Text(SupplementKind.comment.displayName)
                .font(.caption2.weight(.medium))
        }
        .foregroundStyle(.secondary)
    }

    private func mediaStrip(assets: [MediaAsset]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(assets.enumerated()), id: \.element.id) { index, asset in
                    Button {
                        onOpenMedia(assets, index)
                    } label: {
                        Color.clear
                            .aspectRatio(asset.aspectRatio, contentMode: .fit)
                            .frame(height: 112)
                            .overlay {
                                CachedLocalImage(
                                    localPath: asset.localImagePath,
                                    remoteURL: asset.remoteImageURL,
                                    contentMode: .fill,
                                    maxPixelSize: 480
                                )
                                .allowsHitTesting(false)
                            }
                            .overlay {
                                if asset.kind == .video {
                                    Image(systemName: "play.fill")
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundStyle(.white)
                                        .padding(8)
                                        .background(.black.opacity(0.55), in: Circle())
                                }
                            }
                            .clipped()
                            .clipShape(RoundedRectangle(cornerRadius: AppMetrics.cardInnerRadius, style: .continuous))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder
    private func supplementContextMenu(_ supplement: PostSupplement) -> some View {
        if !supplement.trimmedText.isEmpty {
            Button {
                UIPasteboard.general.string = supplement.trimmedText
            } label: {
                Label("复制文字", systemImage: "doc.on.doc")
            }
        }

        if let url = supplement.parsedLinkURL {
            Button {
                openURL(url)
            } label: {
                Label("打开链接", systemImage: "safari")
            }
        }

        Divider()

        Button(role: .destructive) {
            onDelete(supplement)
        } label: {
            Label("删除此条补充", systemImage: "trash")
        }
    }

    private var addButton: some View {
        Button(action: onTapAdd) {
            HStack(spacing: 6) {
                Image(systemName: "plus")
                    .font(.footnote.weight(.semibold))
                Text("添加补充")
                    .font(.subheadline.weight(.medium))
            }
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(
                AppPalette.cardSurface.opacity(0.85),
                in: RoundedRectangle(cornerRadius: AppMetrics.cardOuterRadius, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: AppMetrics.cardOuterRadius, style: .continuous)
                    .stroke(AppPalette.hairline, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}
