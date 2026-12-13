import SwiftUI

private struct CarouselScrollMetrics: Equatable {
    let offsetX: CGFloat
    let pageWidth: CGFloat
}

struct DetailMediaCarousel: View {
    let assets: [MediaAsset]
    @Binding var currentIndex: Int
    let onSaveAsset: (MediaAsset) -> Void
    let onOpenLightbox: (Int) -> Void

    @State private var pageWidth: CGFloat = 350
    @State private var scrollProgress: CGFloat = 0

    var body: some View {
        VStack(spacing: 10) {
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    ForEach(Array(assets.enumerated()), id: \.element.id) { index, asset in
                        mediaSlide(for: asset, index: index)
                            .containerRelativeFrame(.horizontal)
                            .frame(height: interpolatedHeight)
                            .clipped()
                    }
                }
                .scrollTargetLayout()
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.paging)
            .scrollDisabled(assets.count <= 1)
            .onScrollGeometryChange(for: CarouselScrollMetrics.self) { geo in
                CarouselScrollMetrics(
                    offsetX: geo.contentOffset.x + geo.contentInsets.leading,
                    pageWidth: max(geo.containerSize.width, 1)
                )
            } action: { _, metrics in
                pageWidth = metrics.pageWidth
                let rawProgress = metrics.offsetX / metrics.pageWidth
                scrollProgress = rawProgress
                let nearest = Int(rawProgress.rounded())
                let clamped = min(max(nearest, 0), max(assets.count - 1, 0))
                if currentIndex != clamped {
                    currentIndex = clamped
                }
            }
            .frame(height: interpolatedHeight)
            .clipShape(RoundedRectangle(cornerRadius: AppMetrics.cardInnerRadius, style: .continuous))
            .overlay(alignment: .topTrailing) {
                if assets.count > 1 {
                    Text("\(currentIndex + 1)/\(assets.count)")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(.black.opacity(0.52), in: Capsule())
                        .padding(10)
                }
            }

            if assets.count > 1 {
                HStack(spacing: 6) {
                    ForEach(0..<assets.count, id: \.self) { idx in
                        Circle()
                            .fill(idx == currentIndex ? AppPalette.inkCapsule : AppPalette.hairline)
                            .frame(width: idx == currentIndex ? 7 : 5.5, height: idx == currentIndex ? 7 : 5.5)
                    }
                }
                .padding(.bottom, 2)
            }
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
    }

    @ViewBuilder
    private func mediaSlide(for asset: MediaAsset, index: Int) -> some View {
        let active = (index == currentIndex)
        switch asset.kind {
        case .livePhoto:
            LivePhotoMediaView(
                asset: asset,
                isActivePage: active,
                showOverlayControls: true,
                onSaveLivePhoto: onSaveAsset,
                onOpenLightbox: { onOpenLightbox(index) }
            )
        case .video:
            VideoMediaView(
                asset: asset,
                isActivePage: active,
                showOverlayControls: true,
                onSaveVideo: onSaveAsset,
                onOpenLightbox: { onOpenLightbox(index) }
            )
        case .staticImage:
            ZStack(alignment: .bottomTrailing) {
                Color.clear
                    .overlay {
                        CachedLocalImage(
                            localPath: asset.localImagePath,
                            remoteURL: asset.remoteImageURL,
                            contentMode: .fill,
                            maxPixelSize: 1400
                        )
                    }
                    .clipped()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        onOpenLightbox(index)
                    }

                Button {
                    onSaveAsset(asset)
                } label: {
                    Label("保存到相册", systemImage: "arrow.down.to.line")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .glassEffect(.regular.tint(.black.opacity(0.42)), in: Capsule())
                }
                .buttonStyle(.plain)
                .padding(10)
            }
        }
    }

    private func pageHeight(at index: Int) -> CGFloat {
        guard assets.indices.contains(index) else { return 320 }
        let raw = pageWidth / assets[index].aspectRatio
        return min(max(raw, 220), 520)
    }

    private var interpolatedHeight: CGFloat {
        guard !assets.isEmpty else { return 280 }
        let maxIdx = assets.count - 1
        let clamped = min(max(scrollProgress, 0), CGFloat(maxIdx))
        let lower = Int(floor(clamped))
        let upper = min(lower + 1, maxIdx)
        let fraction = clamped - CGFloat(lower)
        let h0 = pageHeight(at: lower)
        let h1 = pageHeight(at: upper)
        return h0 + (h1 - h0) * fraction
    }
}
