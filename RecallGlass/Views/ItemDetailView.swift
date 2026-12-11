import SwiftUI
import SwiftData
import AVFoundation

struct ItemDetailView: View {
    @Bindable var item: CollectedItem
    var onSelectTag: ((String) -> Void)? = nil

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \CollectionFolder.sortOrder) private var folders: [CollectionFolder]

    @State private var chatController = ItemChatController()
    @State private var heroIndex = 0
    @State private var showNoteEditor = false
    @State private var noteDraft = ""
    @State private var showHighlightSheet = false
    @State private var highlightQuote = ""
    @State private var highlightNote = ""
    @State private var highlightColor = "#EE642E"
    @State private var lightboxIndex: Int?
    @State private var isSavingMedia = false
    @State private var toastMessage: String?
    @State private var bgmPlayer: AVPlayer?
    @State private var isPlayingBGM = false
    @State private var showSettings = false
    @State private var showLANTransfer = false

    private let highlightPalette = ["#EE642E", "#295BF0", "#BAD83E", "#F0B429", "#14171B"]

    private var hasHeroMedia: Bool {
        !item.mediaItems.isEmpty
    }

    private var currentAsset: MediaAsset? {
        if item.mediaItems.indices.contains(heroIndex) {
            return item.mediaItems[heroIndex]
        }
        return item.mediaItems.first
    }

    private var mediaKindSubtitle: String {
        guard let asset = currentAsset else { return "" }
        switch asset.kind {
        case .video: return " · 视频"
        case .livePhoto: return " · 实况"
        case .staticImage: return item.mediaItems.count > 1 ? " · \(item.mediaItems.count) 图" : " · 图文"
        }
    }

    var body: some View {
        GeometryReader { geo in
            let contentWidth = max(geo.size.width - 32, 240)
            let aspect = max(currentAsset?.aspectRatio ?? 1.0, 0.56)
            let showcaseHeight = min(max(contentWidth / aspect, 220), 460)

            ZStack(alignment: .top) {
                LiquidHeaderBackdrop()

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        if hasHeroMedia {
                            adaptiveMediaShowcase(height: showcaseHeight)
                        }

                        // Pure Swiss Editorial Canvas (directly on paper dot-grid, zero boxed wrappers)
                        VStack(alignment: .leading, spacing: 16) {
                            editorialHeadlineSection

                            if !item.bodyText.isEmpty {
                                Text(item.bodyText)
                                    .font(.system(size: 16, weight: .regular))
                                    .lineSpacing(6.5)
                                    .foregroundStyle(.primary.opacity(0.92))
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }

                            if let quote = item.quotedPost {
                                editorialCalloutBlock(
                                    title: "\(quote.authorName)\(quote.authorHandle.isEmpty ? "" : " @\(quote.authorHandle)")",
                                    text: quote.text
                                )
                            }

                            if !item.highlights.isEmpty {
                                highlightsSection
                            }

                            personalNoteSection

                            if !item.hashtags.isEmpty {
                                hashtagFlowSection
                            }

                            if let bgmTitle = item.bgmTitle, !bgmTitle.isEmpty, hasBGM {
                                bgmPill(title: bgmTitle, author: item.bgmAuthor)
                            }

                            Divider()
                                .overlay(SwissEditorialPalette.hairline)
                                .padding(.top, 2)

                            ItemChatSectionView(item: item, controller: chatController) {
                                showSettings = true
                            }
                        }
                        .padding(.horizontal, 20)
                    }
                    .padding(.top, 60)
                    .padding(.bottom, 28)
                }
                .scrollClipDisabled()
                .scrollDismissesKeyboard(.interactively)
                .overlay(alignment: .top) {
                    ProgressiveBlurTopHeader {
                        floatingTopChrome
                    }
                }

                if let toastMessage {
                    VStack {
                        Spacer()
                        Text(toastMessage)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .glassEffect(.regular, in: Capsule())
                            .padding(.bottom, 76)
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .bottom) {
            ItemChatInputDock(item: item, controller: chatController) {
                showSettings = true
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

    // MARK: - Design C Adaptive Uncropped Media Showcase (No Collision, Separated Controls)

    @ViewBuilder
    private func adaptiveMediaShowcase(height: CGFloat) -> some View {
        VStack(spacing: 10) {
            TabView(selection: $heroIndex) {
                ForEach(Array(item.mediaItems.enumerated()), id: \.element.id) { idx, asset in
                    heroSlide(asset: asset, index: idx)
                        .tag(idx)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(height: height)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(SwissEditorialPalette.hairline, lineWidth: 0.6)
            )
            .padding(.horizontal, 16)

            if item.mediaItems.count > 1 {
                HStack(spacing: 8) {
                    Spacer()

                    HStack(spacing: 5) {
                        ForEach(0..<min(item.mediaItems.count, 10), id: \.self) { idx in
                            Circle()
                                .fill(idx == heroIndex ? SwissEditorialPalette.persimmon : Color.primary.opacity(0.2))
                                .frame(width: idx == heroIndex ? 6.5 : 5, height: idx == heroIndex ? 6.5 : 5)
                        }
                    }

                    Text("\(heroIndex + 1) / \(item.mediaItems.count)")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(SwissEditorialPalette.subtleSurface, in: Capsule())

                    Spacer()
                }
                .padding(.horizontal, 16)
            }
        }
    }

    @ViewBuilder
    private func heroSlide(asset: MediaAsset, index: Int) -> some View {
        switch asset.kind {
        case .staticImage:
            ZStack(alignment: .bottomTrailing) {
                Color(red: 0.067, green: 0.075, blue: 0.094)

                CachedLocalImage(
                    localPath: asset.localImagePath,
                    remoteURL: asset.remoteImageURL,
                    contentMode: .fit,
                    maxPixelSize: 1600
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .onTapGesture {
                    lightboxIndex = index
                }

                HStack(spacing: 10) {
                    Button {
                        Task { await saveSingleAsset(asset) }
                    } label: {
                        Image(systemName: "arrow.down.to.line")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 28, height: 28)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)

                    Button {
                        lightboxIndex = index
                    } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 28, height: 28)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .glassEffect(.regular.tint(.black.opacity(0.45)), in: Capsule())
                .padding(10)
            }

        case .livePhoto:
            LivePhotoMediaView(
                asset: asset,
                showOverlayControls: true,
                onSaveLivePhoto: { liveAsset in
                    Task { await saveSingleAsset(liveAsset) }
                },
                onOpenLightbox: {
                    lightboxIndex = index
                }
            )

        case .video:
            VideoMediaView(
                asset: asset,
                showOverlayControls: true,
                onSaveVideo: { vidAsset in
                    Task { await saveSingleAsset(vidAsset) }
                },
                onOpenLightbox: {
                    lightboxIndex = index
                }
            )
        }
    }

    // MARK: - Design C Progressive Blur Top Chrome (`<` + `Platform · Kind` + `...`)

    private var floatingTopChrome: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 8) {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 40, height: 40)
                        .contentShape(Circle())
                        .glassEffect(.regular.interactive(), in: Circle())
                }
                .buttonStyle(.plain)

                Spacer()

                Text("\(item.platform.displayName)\(mediaKindSubtitle)")
                    .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 14)
                    .frame(height: 36)
                    .glassEffect(.regular, in: Capsule())

                Spacer()

                Menu {
                    Button {
                        item.isPinned.toggle()
                        try? modelContext.save()
                    } label: {
                        Label(item.isPinned ? "取消置顶" : "置顶卡片", systemImage: item.isPinned ? "pin.slash" : "pin")
                    }

                    Menu("归类到自定义文件夹") {
                        Button("未分类（回到主页）") {
                            item.folderID = nil
                            try? modelContext.save()
                        }
                        ForEach(folders) { folder in
                            Button {
                                item.folderID = folder.id
                                try? modelContext.save()
                                showToast("已移入「\(folder.name)」")
                            } label: {
                                if item.folderID == folder.id {
                                    Label(folder.name, systemImage: "checkmark")
                                } else {
                                    Text(folder.name)
                                }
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
                        Label("互传或导出到电脑", systemImage: "arrow.up.arrow.down")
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
                    Image(systemName: "ellipsis")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(.primary)
                        .frame(width: 40, height: 40)
                        .contentShape(Circle())
                        .glassEffect(.regular.interactive(), in: Circle())
                }
            }
        }
    }

    // MARK: - Editorial Typography Sections (Design C)

    private var editorialHeadlineSection: some View {
        let displayTitle: String = {
            let trimmed = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
            return item.authorName.isEmpty ? "无标题收藏" : item.authorName
        }()
        let dateStr = (item.publishedAt ?? item.createdAt).formatted(date: .abbreviated, time: .omitted)

        return VStack(alignment: .leading, spacing: 6) {
            Text(displayTitle)
                .font(.system(size: 23, weight: .bold))
                .tracking(-0.4)
                .foregroundStyle(.primary)
                .textSelection(.enabled)

            HStack(spacing: 6) {
                Text("Collected \(dateStr)")
                Text("·")
                Text(item.authorName)
                Text("·")
                Text(item.platform.displayName)
            }
            .font(.system(size: 13, weight: .regular))
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
    }

    private func editorialCalloutBlock(title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
            Text(text)
                .font(.system(size: 16, weight: .semibold))
                .lineSpacing(4)
                .foregroundStyle(.primary)
                .textSelection(.enabled)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SwissEditorialPalette.subtleSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var highlightsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(item.highlights) { hl in
                VStack(alignment: .leading, spacing: 5) {
                    Text(hl.quote)
                        .font(.system(size: 15.5, weight: .semibold))
                        .lineSpacing(3.5)
                        .foregroundStyle(.primary)
                        .textSelection(.enabled)
                    if !hl.note.isEmpty {
                        Text(hl.note)
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(SwissEditorialPalette.subtleSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color(hex: hl.colorHex))
                        .frame(width: 3.5)
                        .padding(.vertical, 10)
                        .padding(.leading, 6)
                }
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

    private var personalNoteSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if showNoteEditor {
                TextEditor(text: $noteDraft)
                    .frame(minHeight: 84)
                    .padding(10)
                    .background(SwissEditorialPalette.subtleSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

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
                HStack(spacing: 8) {
                    Button {
                        noteDraft = item.personalNote
                        showNoteEditor = true
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "square.and.pencil")
                                .font(.caption)
                            Text(item.personalNote.isEmpty ? "添加笔记" : item.personalNote)
                                .font(.system(size: 13.5, weight: item.personalNote.isEmpty ? .medium : .regular))
                                .lineLimit(3)
                        }
                        .foregroundStyle(item.personalNote.isEmpty ? .secondary : .primary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .frame(maxWidth: item.personalNote.isEmpty ? nil : .infinity, alignment: .leading)
                        .background(SwissEditorialPalette.subtleSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    if item.personalNote.isEmpty {
                        Button {
                            highlightQuote = ""
                            highlightNote = ""
                            showHighlightSheet = true
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "highlighter")
                                    .font(.caption)
                                Text("摘录高亮")
                                    .font(.system(size: 13.5, weight: .medium))
                            }
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(SwissEditorialPalette.subtleSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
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
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(SwissEditorialPalette.klein)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 5)
                            .background(SwissEditorialPalette.klein.opacity(0.09), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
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
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(SwissEditorialPalette.persimmon)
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
        withAnimation { toastMessage = msg }
        Task {
            try? await Task.sleep(nanoseconds: 2_400_000_000)
            withAnimation {
                if toastMessage == msg { toastMessage = nil }
            }
        }
    }
}
