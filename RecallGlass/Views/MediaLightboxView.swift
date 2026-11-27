import SwiftUI

struct MediaLightboxView: View {
    let mediaItems: [MediaAsset]
    @State var selectedIndex: Int
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()

            TabView(selection: $selectedIndex) {
                ForEach(Array(mediaItems.enumerated()), id: \.element.id) { index, asset in
                    Group {
                        switch asset.kind {
                        case .staticImage:
                            ZoomableImageSlide(asset: asset)
                        case .livePhoto:
                            LivePhotoMediaView(asset: asset)
                                .padding(.horizontal, 8)
                        case .video:
                            VideoMediaView(asset: asset)
                                .padding(.horizontal, 8)
                        }
                    }
                    .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .automatic))

            HStack {
                Text("\(selectedIndex + 1) / \(mediaItems.count)")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .glassEffect(.regular.tint(.black.opacity(0.35)), in: Capsule())

                Spacer()

                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .glassEffect(.regular.tint(.black.opacity(0.35)).interactive(), in: Circle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)
        }
    }
}

private struct ZoomableImageSlide: View {
    let asset: MediaAsset
    @State private var scale: CGFloat = 1.0

    var body: some View {
        CachedLocalImage(
            localPath: asset.localImagePath,
            remoteURL: asset.remoteImageURL,
            contentMode: .fit
        )
        .scaleEffect(scale)
        .gesture(
            MagnificationGesture()
                .onChanged { value in
                    scale = min(max(value, 1.0), 4.0)
                }
                .onEnded { _ in
                    withAnimation(.spring(response: 0.25)) {
                        scale = 1.0
                    }
                }
        )
    }
}
