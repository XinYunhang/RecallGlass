import SwiftUI

struct MediaLightboxView: View {
    let mediaItems: [MediaAsset]
    @State var selectedIndex: Int
    var onSaveAsset: ((MediaAsset) async -> String?)? = nil

    @Environment(\.dismiss) private var dismiss

    @State private var currentScale: CGFloat = 1.0
    @State private var dismissDragY: CGFloat = 0
    @State private var isLivePaused = false
    @State private var isLiveMuted = true
    @State private var toastMessage: String?

    var body: some View {
        ZStack {
            Color.black
                .opacity(backgroundOpacity)
                .ignoresSafeArea()

            TabView(selection: $selectedIndex) {
                ForEach(Array(mediaItems.enumerated()), id: \.element.id) { index, asset in
                    ZoomableMediaSlide(
                        asset: asset,
                        isActive: selectedIndex == index,
                        isLivePaused: isLivePaused,
                        isLiveMuted: isLiveMuted,
                        onScaleChange: { newScale in
                            if selectedIndex == index {
                                currentScale = newScale
                            }
                        },
                        onVerticalDismissDrag: { deltaY in
                            dismissDragY = max(deltaY, 0)
                        },
                        onVerticalDismissEnd: { deltaY in
                            if deltaY > 95 {
                                dismiss()
                            } else {
                                withAnimation(.spring(response: 0.25)) {
                                    dismissDragY = 0
                                }
                            }
                        }
                    )
                    .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .offset(y: dismissDragY)

            if let toastMessage {
                VStack {
                    Spacer()
                    Text(toastMessage)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .glassEffect(.regular.tint(.black.opacity(0.45)), in: Capsule())
                        .padding(.bottom, 76)
                }
                .transition(.opacity)
                .allowsHitTesting(false)
            }
        }
        .safeAreaInset(edge: .top) {
            topControlBar
        }
        .safeAreaInset(edge: .bottom) {
            bottomControlBar
        }
        .onChange(of: selectedIndex) { _, _ in
            currentScale = 1.0
            dismissDragY = 0
        }
    }

    private var backgroundOpacity: Double {
        let progress = min(Double(dismissDragY) / 260.0, 0.75)
        return max(1.0 - progress, 0.25)
    }

    private var currentAsset: MediaAsset? {
        guard mediaItems.indices.contains(selectedIndex) else { return nil }
        return mediaItems[selectedIndex]
    }

    private var topControlBar: some View {
        HStack {
            Text("\(selectedIndex + 1) / \(max(mediaItems.count, 1))")
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .glassEffect(.regular.tint(.black.opacity(0.42)), in: Capsule())

            Spacer()

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
                    .glassEffect(.regular.tint(.black.opacity(0.42)).interactive(), in: Circle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 18)
        .padding(.top, 8)
    }

    @ViewBuilder
    private var bottomControlBar: some View {
        if let asset = currentAsset {
            GlassEffectContainer(spacing: 12) {
                HStack(spacing: 12) {
                    if asset.kind == .livePhoto {
                        Button {
                            isLivePaused.toggle()
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: isLivePaused ? "livephoto" : "livephoto.play")
                                    .font(.system(size: 13, weight: .semibold))
                                Text(isLivePaused ? "播放实况" : "LIVE")
                                    .font(.system(size: 12.5, weight: .bold))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 9)
                            .glassEffect(.regular.tint(.black.opacity(0.42)).interactive(), in: Capsule())
                        }
                        .buttonStyle(.plain)

                        Button {
                            isLiveMuted.toggle()
                        } label: {
                            Image(systemName: isLiveMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 40, height: 40)
                                .contentShape(Circle())
                                .glassEffect(.regular.tint(.black.opacity(0.42)).interactive(), in: Circle())
                        }
                        .buttonStyle(.plain)
                    }

                    Spacer()

                    if onSaveAsset != nil {
                        Button {
                            Task {
                                if let msg = await onSaveAsset?(asset) {
                                    showToast(msg)
                                }
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "square.and.arrow.down")
                                    .font(.system(size: 13, weight: .semibold))
                                Text(asset.kind == .livePhoto ? "保存实况" : "保存")
                                    .font(.system(size: 12.5, weight: .semibold))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .glassEffect(.regular.tint(.black.opacity(0.42)).interactive(), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 10)
            }
        }
    }

    private func showToast(_ msg: String) {
        withAnimation { toastMessage = msg }
        Task {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            withAnimation {
                if toastMessage == msg { toastMessage = nil }
            }
        }
    }
}

private struct ZoomableMediaSlide: View {
    let asset: MediaAsset
    let isActive: Bool
    let isLivePaused: Bool
    let isLiveMuted: Bool
    let onScaleChange: (CGFloat) -> Void
    let onVerticalDismissDrag: (CGFloat) -> Void
    let onVerticalDismissEnd: (CGFloat) -> Void

    @State private var steadyScale: CGFloat = 1.0
    @State private var pinchDelta: CGFloat = 1.0
    @State private var steadyOffset: CGSize = .zero
    @State private var dragDelta: CGSize = .zero

    private var effectiveScale: CGFloat {
        min(max(steadyScale * pinchDelta, 1.0), 4.0)
    }

    var body: some View {
        GeometryReader { geo in
            Group {
                switch asset.kind {
                case .staticImage:
                    CachedLocalImage(
                        localPath: asset.localImagePath,
                        remoteURL: asset.remoteImageURL,
                        contentMode: .fit
                    )
                case .livePhoto:
                    LivePhotoMediaView(
                        asset: asset,
                        showOverlayControls: false,
                        externalPaused: isActive ? isLivePaused : true,
                        externalMuted: isLiveMuted
                    )
                case .video:
                    VideoMediaView(asset: asset, showOverlayControls: false)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .scaleEffect(effectiveScale)
            .offset(
                x: steadyOffset.width + (effectiveScale > 1.02 ? dragDelta.width : 0),
                y: steadyOffset.height + (effectiveScale > 1.02 ? dragDelta.height : 0)
            )
            .contentShape(Rectangle())
            .onTapGesture(count: 2) {
                guard asset.kind != .video else { return }
                withAnimation(.spring(response: 0.28)) {
                    if steadyScale > 1.05 {
                        steadyScale = 1.0
                        steadyOffset = .zero
                    } else {
                        steadyScale = 2.4
                    }
                    onScaleChange(steadyScale)
                }
            }
            .gesture(
                MagnifyGesture()
                    .onChanged { value in
                        guard asset.kind != .video else { return }
                        pinchDelta = value.magnification
                        onScaleChange(effectiveScale)
                    }
                    .onEnded { _ in
                        guard asset.kind != .video else { return }
                        steadyScale = effectiveScale
                        pinchDelta = 1.0
                        if steadyScale <= 1.02 {
                            withAnimation(.spring(response: 0.25)) {
                                steadyScale = 1.0
                                steadyOffset = .zero
                            }
                        }
                        onScaleChange(steadyScale)
                    }
            )
            .simultaneousGesture(
                DragGesture(minimumDistance: 12)
                    .onChanged { value in
                        if effectiveScale > 1.02 {
                            dragDelta = value.translation
                        } else if value.translation.height > 0 && abs(value.translation.height) > abs(value.translation.width) * 1.2 {
                            onVerticalDismissDrag(value.translation.height)
                        }
                    }
                    .onEnded { value in
                        if effectiveScale > 1.02 {
                            steadyOffset.width += value.translation.width
                            steadyOffset.height += value.translation.height
                            dragDelta = .zero
                        } else {
                            onVerticalDismissEnd(value.translation.height)
                        }
                    }
            )
        }
        .onChange(of: isActive) { _, active in
            if !active {
                steadyScale = 1.0
                pinchDelta = 1.0
                steadyOffset = .zero
                dragDelta = .zero
            }
        }
    }
}
