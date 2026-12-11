import SwiftUI
import SwiftData
import AVFoundation

struct ItemDetailView: View {
    @Bindable var item: CollectedItem
    var onSelectTag: ((String) -> Void)? = nil

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \CollectionFolder.sortOrder) private var folders: [CollectionFolder]

    @State private var showNoteEditor = false
    @State private var noteDraft = ""
    @State private var showHighlightSheet = false
    @State private var highlightQuote = ""
    @State private var highlightNote = ""
    @State private var highlightColor = "#38BDF8"
    @State private var lightboxIndex: Int?
    @State private var isSavingMedia = false
    @State private var toastMessage: String?
    @State private var bgmPlayer: AVPlayer?
    @State private var isPlayingBGM = false
    @State private var showSettings = false
    @State private var showLANTransfer = false

    private let highlightPalette = ["#38BDF8", "#34D399", "#FBBF24", "#F472B6", "#A78BFA"]

    var body: some View {
        ZStack(alignment: .bottom) {
            LiquidHeaderBackdrop()

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    authorHeader

                    reformattedBodySection

                    if !item.hashtags.isEmpty {
                        hashtagFlowSection
                    }

                    if let quote = item.quotedPost {
                        quotedPostCard(quote)
                    }

                    if let bgmTitle = item.bgmTitle, !bgmTitle.isEmpty, hasBGM {
                        bgmPill(title: bgmTitle, author: item.bgmAuthor)
                    }

                    if !item.mediaItems.isEmpty {
                        mediaStackSection
                    }

                    notesAndHighlightsSection

                    ItemChatSectionView(item: item) {
                        showSettings = true
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 44)
            }

            if let toastMessage {
                Text(toastMessage)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .glassEffect(.regular, in: Capsule())
                    .padding(.bottom, 24)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    item.isPinned.toggle()
                    try? modelContext.save()
                } label: {
                    Image(systemName: item.isPinned ? "pin.fill" : "pin")
                }

                Menu {
                    Menu("归类到收藏夹") {
                        Button("未分类") {
                            item.folderID = nil
                            try? modelContext.save()
                        }
                        ForEach(folders) { folder in
                            Button {
                                item.folderID = folder.id
                                try? modelContext.save()
                            } label: {
                                Label(folder.name, systemImage: folder.iconName)
                            }
                        }
                    }

                    if !item.mediaItems.isEmpty {
                        Button {
                            Task { await saveAllMediaToPhotos() }
                        } label: {
                            Label("保存全部媒体到相册", systemImage: "square.and.arrow.down.on.square")
                        }
                    }

                    Button {
                        Task { await refreshItemMedia() }
                    } label: {
                        Label("重新提取媒体（补全实况/视频）", systemImage: "arrow.clockwise")
                    }

                    Button {
                        showLANTransfer = true
                    } label: {
                        Label("局域网发送给附近设备", systemImage: "wifi.circle")
                    }

                    Button {
                        UIPasteboard.general.string = item.sourceURL
                        showToast("已复制原链接")
                    } label: {
                        Label("复制原链接", systemImage: "link")
                    }

                    if let url = URL(string: item.canonicalURL) ?? URL(string: item.sourceURL) {
                        Link(destination: url) {
                            Label("在浏览器打开原文", systemImage: "safari")
                        }
                    }

                    Divider()

                    Button(role: .destructive) {
                        deleteItem()
                    } label: {
                        Label("删除此收藏", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .fullScreenCover(isPresented: Binding(
            get: { lightboxIndex != nil },
            set: { if !$0 { lightboxIndex = nil } }
        )) {
            if let idx = lightboxIndex {
                MediaLightboxView(mediaItems: item.mediaItems, selectedIndex: idx) { asset in
                    await saveSingleAssetMessage(asset)
                }
            }
        }
        .sheet(isPresented: $showHighlightSheet) {
            highlightComposerSheet
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
        .sheet(isPresented: $showLANTransfer) {
            LANTransferView(preselectedItem: item)
        }
        .onDisappear {
            bgmPlayer?.pause()
        }
    }

    private var authorHeader: some View {
        HStack(spacing: 11) {
            CachedLocalImage(
                localPath: item.authorAvatarLocalPath,
                remoteURL: item.authorAvatarRemoteURL,
                contentMode: .fill
            )
            .frame(width: 42, height: 42)
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(.primary.opacity(0.08), lineWidth: 0.5))

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(item.authorName)
                        .font(.system(size: 15.5, weight: .semibold))
                        .lineLimit(1)
                    PlatformBadge(platform: item.platform)
                }

                HStack(spacing: 6) {
                    if !item.authorHandle.isEmpty {
                        Text("@\(item.authorHandle)")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    if let pub = item.publishedAt {
                        Text("· \(pub.formatted(date: .abbreviated, time: .omitted))")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    Text("· \(item.extractionSource)")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
            }

            Spacer()
        }
        .padding(14)
        .background(SwissEditorialPalette.cardSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(SwissEditorialPalette.hairline, lineWidth: 0.6)
        )
    }

    private var reformattedBodySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !item.title.isEmpty {
                Text(item.title)
                    .font(.system(size: 20, weight: .bold))
                    .tracking(-0.3)
                    .textSelection(.enabled)
            }

            if !item.bodyText.isEmpty {
                Text(item.bodyText)
                    .font(.system(size: 16, weight: .regular))
                    .lineSpacing(6)
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(16)
        .background(SwissEditorialPalette.cardSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(SwissEditorialPalette.hairline, lineWidth: 0.6)
        )
    }

    private var hashtagFlowSection: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(item.hashtags, id: \.self) { tag in
                    Button {
                        onSelectTag?(tag)
                        dismiss()
                    } label: {
                        Text("#\(tag)")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(SwissEditorialPalette.klein)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(SwissEditorialPalette.klein.opacity(0.10), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func quotedPostCard(_ quote: QuotedPost) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "quote.opening")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(quote.authorName)
                    .font(.system(size: 13, weight: .semibold))
                if !quote.authorHandle.isEmpty {
                    Text("@\(quote.authorHandle)")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }
            Text(quote.text)
                .font(.system(size: 14))
                .foregroundStyle(.primary.opacity(0.9))
                .textSelection(.enabled)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SwissEditorialPalette.cardSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(SwissEditorialPalette.hairline, lineWidth: 0.6)
        )
    }

    private var hasBGM: Bool {
        AppGroupConfig.resolveMediaURL(relativePath: item.bgmLocalPath) != nil
            || (item.bgmRemoteURL != nil)
    }

    private func bgmPill(title: String, author: String?) -> some View {
        Button {
            toggleBGM()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: isPlayingBGM ? "pause.circle.fill" : "music.note")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                    if let author, !author.isEmpty {
                        Text(author)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
                Text(isPlayingBGM ? "播放中" : "试听原声")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var mediaStackSection: some View {
        VStack(spacing: 14) {
            ForEach(Array(item.mediaItems.enumerated()), id: \.element.id) { idx, asset in
                switch asset.kind {
                case .staticImage:
                    ZStack(alignment: .topTrailing) {
                        CachedLocalImage(
                            localPath: asset.localImagePath,
                            remoteURL: asset.remoteImageURL,
                            contentMode: .fit
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .onTapGesture {
                            lightboxIndex = idx
                        }

                        Button {
                            Task { await saveSingleAsset(asset) }
                        } label: {
                            Image(systemName: "square.and.arrow.down")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 30, height: 30)
                                .glassEffect(.regular.tint(.black.opacity(0.35)).interactive(), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .padding(10)
                    }

                case .livePhoto:
                    LivePhotoMediaView(
                        asset: asset,
                        onSaveLivePhoto: { liveAsset in
                            Task { await saveSingleAsset(liveAsset) }
                        },
                        onOpenLightbox: {
                            lightboxIndex = idx
                        }
                    )

                case .video:
                    VideoMediaView(
                        asset: asset,
                        onSaveVideo: { vidAsset in
                            Task { await saveSingleAsset(vidAsset) }
                        }
                    )
                }
            }
        }
    }

    private var notesAndHighlightsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("笔记与高亮", systemImage: "highlighter")
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
                Button {
                    highlightQuote = ""
                    highlightNote = ""
                    showHighlightSheet = true
                } label: {
                    Label("摘录高亮", systemImage: "plus")
                        .font(.system(size: 12.5, weight: .medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .glassEffect(.regular.interactive(), in: Capsule())
                }
                .buttonStyle(.plain)
            }

            if showNoteEditor {
                TextEditor(text: $noteDraft)
                    .frame(minHeight: 88)
                    .padding(8)
                    .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                HStack {
                    Spacer()
                    Button("取消") { showNoteEditor = false }
                        .font(.subheadline)
                    Button("保存笔记") {
                        item.personalNote = noteDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                        try? modelContext.save()
                        showNoteEditor = false
                        showToast("已保存笔记")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            } else {
                Button {
                    noteDraft = item.personalNote
                    showNoteEditor = true
                } label: {
                    HStack {
                        Text(item.personalNote.isEmpty ? "点击添加私人想法或复盘笔记..." : item.personalNote)
                            .font(.system(size: 14))
                            .foregroundStyle(item.personalNote.isEmpty ? .secondary : .primary)
                            .multilineTextAlignment(.leading)
                        Spacer()
                        Image(systemName: "square.and.pencil")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(12)
                    .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            }

            if !item.highlights.isEmpty {
                ForEach(item.highlights) { hl in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .top, spacing: 8) {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(Color(hex: hl.colorHex))
                                .frame(width: 4)
                            Text(hl.quote)
                                .font(.system(size: 14))
                                .foregroundStyle(.primary)
                                .textSelection(.enabled)
                        }
                        if !hl.note.isEmpty {
                            Text(hl.note)
                                .font(.system(size: 12.5))
                                .foregroundStyle(.secondary)
                                .padding(.leading, 12)
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(hex: hl.colorHex).opacity(0.09), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .contextMenu {
                        Button(role: .destructive) {
                            var current = item.highlights
                            current.removeAll { $0.id == hl.id }
                            item.highlights = current
                            try? modelContext.save()
                        } label: {
                            Label("删除高亮", systemImage: "trash")
                        }
                    }
                }
            }
        }
        .padding(16)
        .background(SwissEditorialPalette.cardSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(SwissEditorialPalette.hairline, lineWidth: 0.6)
        )
    }

    private var highlightComposerSheet: some View {
        NavigationStack {
            Form {
                Section("摘录句子（可从上方正文长按复制）") {
                    TextEditor(text: $highlightQuote)
                        .frame(minHeight: 80)
                    if highlightQuote.isEmpty && !item.bodyText.isEmpty {
                        Button("填入正文首段") {
                            highlightQuote = item.bodyText
                        }
                    }
                }
                Section("批注（可选）") {
                    TextField("写下你的思考...", text: $highlightNote, axis: .vertical)
                }
                Section("高亮颜色") {
                    HStack(spacing: 14) {
                        ForEach(highlightPalette, id: \.self) { hex in
                            Circle()
                                .fill(Color(hex: hex))
                                .frame(width: 28, height: 28)
                                .overlay {
                                    if highlightColor == hex {
                                        Image(systemName: "checkmark")
                                            .font(.caption.bold())
                                            .foregroundStyle(.white)
                                    }
                                }
                                .onTapGesture {
                                    highlightColor = hex
                                }
                        }
                    }
                }
            }
            .navigationTitle("新增高亮")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { showHighlightSheet = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let q = highlightQuote.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !q.isEmpty else { return }
                        var list = item.highlights
                        list.append(TextHighlight(
                            quote: q,
                            note: highlightNote.trimmingCharacters(in: .whitespacesAndNewlines),
                            colorHex: highlightColor
                        ))
                        item.highlights = list
                        try? modelContext.save()
                        showHighlightSheet = false
                    }
                    .disabled(highlightQuote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func toggleBGM() {
        if isPlayingBGM {
            bgmPlayer?.pause()
            isPlayingBGM = false
            return
        }
        let url = AppGroupConfig.resolveMediaURL(relativePath: item.bgmLocalPath)
            ?? item.bgmRemoteURL.flatMap { URL(string: $0) }
        guard let url else { return }
        if bgmPlayer == nil {
            bgmPlayer = AVPlayer(url: url)
        }
        bgmPlayer?.play()
        isPlayingBGM = true
    }

    private func saveSingleAsset(_ asset: MediaAsset) async {
        let msg = await saveSingleAssetMessage(asset)
        if let msg { showToast(msg) }
    }

    private func saveSingleAssetMessage(_ asset: MediaAsset) async -> String? {
        guard !isSavingMedia else { return nil }
        isSavingMedia = true
        defer { isSavingMedia = false }

        do {
            switch asset.kind {
            case .staticImage:
                if let local = AppGroupConfig.resolveMediaURL(relativePath: asset.localImagePath) {
                    try await LivePhotoSaver.saveStaticImage(url: local)
                    return "图片已保存到相册"
                } else {
                    return "图片尚未本地缓存"
                }
            case .livePhoto:
                if let img = AppGroupConfig.resolveMediaURL(relativePath: asset.localImagePath),
                   let vid = AppGroupConfig.resolveMediaURL(relativePath: asset.localVideoPath) {
                    try await LivePhotoSaver.saveAsNativeLivePhoto(stillImageURL: img, motionVideoURL: vid)
                    return "已合成苹果实况照片并存入相册"
                } else if let img = AppGroupConfig.resolveMediaURL(relativePath: asset.localImagePath) {
                    try await LivePhotoSaver.saveStaticImage(url: img)
                    return "已保存静图到相册"
                }
                return "实况媒体尚未本地缓存"
            case .video:
                if let vid = AppGroupConfig.resolveMediaURL(relativePath: asset.localVideoPath) {
                    try await LivePhotoSaver.saveVideo(url: vid)
                    return "视频已保存到相册"
                } else {
                    return "视频尚未本地缓存"
                }
            }
        } catch {
            return error.localizedDescription
        }
    }

    private func saveAllMediaToPhotos() async {
        guard !isSavingMedia else { return }
        isSavingMedia = true
        defer { isSavingMedia = false }

        var count = 0
        for asset in item.mediaItems {
            do {
                switch asset.kind {
                case .staticImage:
                    if let local = AppGroupConfig.resolveMediaURL(relativePath: asset.localImagePath) {
                        try await LivePhotoSaver.saveStaticImage(url: local)
                        count += 1
                    }
                case .livePhoto:
                    if let img = AppGroupConfig.resolveMediaURL(relativePath: asset.localImagePath),
                       let vid = AppGroupConfig.resolveMediaURL(relativePath: asset.localVideoPath) {
                        try await LivePhotoSaver.saveAsNativeLivePhoto(stillImageURL: img, motionVideoURL: vid)
                        count += 1
                    }
                case .video:
                    if let vid = AppGroupConfig.resolveMediaURL(relativePath: asset.localVideoPath) {
                        try await LivePhotoSaver.saveVideo(url: vid)
                        count += 1
                    }
                }
            } catch {
                showToast(error.localizedDescription)
                return
            }
        }
        showToast("已保存 \(count) 个媒体到系统相册")
    }

    private func refreshItemMedia() async {
        showToast("正在重新提取媒体...")
        do {
            try await ContentImportManager.shared.refreshMedia(for: item, modelContext: modelContext)
            let liveCount = item.mediaItems.filter { $0.kind == .livePhoto }.count
            if liveCount > 0 {
                showToast("已更新：含 \(liveCount) 张实况动态图")
            } else {
                showToast("媒体已刷新（\(item.extractionSource)）")
            }
        } catch {
            showToast(error.localizedDescription)
        }
    }

    private func deleteItem() {
        MediaStorageManager.shared.deleteMedia(for: item.id)
        modelContext.delete(item)
        try? modelContext.save()
        dismiss()
    }

    private func showToast(_ msg: String) {
        withAnimation(.spring(response: 0.3)) {
            toastMessage = msg
        }
        Task {
            try? await Task.sleep(nanoseconds: 2_300_000_000)
            withAnimation {
                if toastMessage == msg { toastMessage = nil }
            }
        }
    }
}
