import SwiftUI
import UIKit

struct MediaLightboxView: View {
    let assets: [MediaAsset]
    @State private var currentIndex: Int

    @Environment(\.dismiss) private var dismiss
    @State private var isSaving = false
    @State private var feedbackMessage: String?
    @State private var successTick = 0
    @State private var errorTick = 0

    init(assets: [MediaAsset], initialIndex: Int) {
        self.assets = assets
        let clamped = min(max(initialIndex, 0), max(assets.count - 1, 0))
        _currentIndex = State(initialValue: clamped)
    }

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.ignoresSafeArea()

            TabView(selection: $currentIndex) {
                ForEach(Array(assets.enumerated()), id: \.element.id) { index, asset in
                    lightboxSlide(for: asset, index: index)
                        .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .ignoresSafeArea()

            topBar
                .padding(.horizontal, 16)
                .padding(.top, 12)
        }
        .statusBarHidden(false)
        .sensoryFeedback(.success, trigger: successTick)
        .sensoryFeedback(.error, trigger: errorTick)
        .alert("相册保存", isPresented: Binding(
            get: { feedbackMessage != nil },
            set: { if !$0 { feedbackMessage = nil } }
        )) {
            Button("好的", role: .cancel) { feedbackMessage = nil }
        } message: {
            Text(feedbackMessage ?? "")
        }
    }

    private var topBar: some View {
        HStack {
            if assets.count > 1 {
                Text("\(currentIndex + 1) / \(assets.count)")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .glassEffect(.regular.tint(.black.opacity(0.45)), in: Capsule())
            }

            Spacer()

            if assets.indices.contains(currentIndex) {
                Button {
                    saveAsset(assets[currentIndex])
                } label: {
                    Group {
                        if isSaving {
                            ProgressView().tint(.white)
                        } else {
                            Image(systemName: "arrow.down.to.line")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(.white)
                        }
                    }
                    .frame(width: 38, height: 38)
                    .glassEffect(.regular.tint(.black.opacity(0.45)).interactive(), in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(isSaving)
                .accessibilityLabel("保存到相册")
            }

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .glassEffect(.regular.tint(.black.opacity(0.45)).interactive(), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭")
        }
    }

    @ViewBuilder
    private func lightboxSlide(for asset: MediaAsset, index: Int) -> some View {
        let active = (index == currentIndex)
        switch asset.kind {
        case .livePhoto:
            LivePhotoMediaView(asset: asset, isActivePage: active, showOverlayControls: false)
        case .video:
            VideoMediaView(asset: asset, isActivePage: active, showOverlayControls: false)
        case .staticImage:
            ZoomableAssetImage(asset: asset)
        }
    }

    private func saveAsset(_ asset: MediaAsset) {
        guard !isSaving else { return }
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                let message = try await LivePhotoSaver.save(asset: asset)
                successTick += 1
                feedbackMessage = message
            } catch {
                errorTick += 1
                feedbackMessage = error.localizedDescription
            }
        }
    }
}

private struct ZoomableAssetImage: View {
    let asset: MediaAsset
    @State private var uiImage: UIImage?

    var body: some View {
        Group {
            if let uiImage {
                ZoomableImageScrollView(image: uiImage)
            } else {
                ProgressView().tint(.white)
            }
        }
        .task(id: "\(asset.id)|\(asset.localImagePath ?? "")|\(asset.remoteImageURL ?? "")") {
            await loadFullImage()
        }
    }

    private func loadFullImage() async {
        if let localURL = AppGroupConfig.resolveMediaURL(relativePath: asset.localImagePath) {
            let decoded = await Task.detached(priority: .userInitiated) {
                ImageMemoryCache.decodeDownsampled(url: localURL, maxPixelSize: 2400)
            }.value
            if let decoded {
                uiImage = decoded
                return
            }
        }
        if let remote = asset.remoteImageURL, let url = URL(string: remote),
           let (data, _) = try? await URLSession.shared.data(from: url),
           let img = UIImage(data: data) {
            uiImage = img
        }
    }
}

private struct ZoomableImageScrollView: UIViewRepresentable {
    let image: UIImage

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> UIScrollView {
        let scrollView = UIScrollView()
        scrollView.delegate = context.coordinator
        scrollView.minimumZoomScale = 1.0
        scrollView.maximumZoomScale = 4.0
        scrollView.bouncesZoom = true
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.backgroundColor = .clear

        let imageView = UIImageView(image: image)
        imageView.contentMode = .scaleAspectFit
        imageView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(imageView)

        NSLayoutConstraint.activate([
            imageView.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            imageView.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            imageView.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            imageView.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),
            imageView.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor)
        ])

        context.coordinator.imageView = imageView
        context.coordinator.scrollView = scrollView

        let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        scrollView.addGestureRecognizer(doubleTap)
        return scrollView
    }

    func updateUIView(_ uiView: UIScrollView, context: Context) {
        if context.coordinator.imageView?.image !== image {
            context.coordinator.imageView?.image = image
            uiView.setZoomScale(1.0, animated: false)
        }
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        weak var imageView: UIImageView?
        weak var scrollView: UIScrollView?

        func viewForZooming(in scrollView: UIScrollView) -> UIView? {
            imageView
        }

        @objc func handleDoubleTap(_ recognizer: UITapGestureRecognizer) {
            guard let scrollView else { return }
            if scrollView.zoomScale > 1.05 {
                scrollView.setZoomScale(1.0, animated: true)
            } else {
                let point = recognizer.location(in: imageView)
                let size = CGSize(
                    width: scrollView.bounds.width / 2.5,
                    height: scrollView.bounds.height / 2.5
                )
                let rect = CGRect(
                    x: point.x - size.width / 2,
                    y: point.y - size.height / 2,
                    width: size.width,
                    height: size.height
                )
                scrollView.zoom(to: rect, animated: true)
            }
        }
    }
}
