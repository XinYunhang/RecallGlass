import SwiftUI
import SwiftData
import MultipeerConnectivity
import UniformTypeIdentifiers
import UIKit

struct LANTransferView: View {
    enum TransferMode: String, CaseIterable, Identifiable {
        case pcWeb = "电脑网页"
        case wiredUSB = "有线导入"
        case iosP2P = "附近 iPhone"
        var id: String { rawValue }
    }

    enum ExportScope: String, CaseIterable, Identifiable {
        case all = "全部收藏"
        case selected = "仅已选/当前"
        var id: String { rawValue }
    }

    var preselectedItem: CollectedItem? = nil
    var initialMode: TransferMode = .pcWeb
    var embeddedInTab: Bool = false

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.openURL) private var openURL
    @Query(sort: \CollectedItem.createdAt, order: .reverse) private var allItems: [CollectedItem]
    @Query(sort: \CollectionFolder.sortOrder) private var allFolders: [CollectionFolder]

    @State private var mode: TransferMode = .pcWeb
    @State private var webServer = LANWebServer.shared
    @State private var wired = WiredTransferManager.shared
    @State private var manager = LANTransferManager.shared

    @State private var selectedItemIDs: Set<UUID> = []
    @State private var exportScope: ExportScope = .all
    @State private var copiedAddress = false
    @State private var showFileImporter = false
    @State private var didInitializeMode = false

    var body: some View {
        if embeddedInTab {
            transferList
                .contentMargins(.top, 56, for: .scrollContent)
                .contentMargins(.bottom, 24, for: .scrollContent)
                .overlay(alignment: .top) {
                    ProgressiveBlurTopHeader {
                        HStack {
                            Text("分享导入")
                                .font(.system(size: 18, weight: .bold, design: .rounded))
                                .tracking(-0.3)
                                .foregroundStyle(.primary)
                                .padding(.horizontal, 18)
                                .frame(height: 40)
                                .glassEffect(.regular, in: Capsule())
                            Spacer()
                        }
                    }
                }
        } else {
            NavigationStack {
                transferList
                    .background(LiquidHeaderBackdrop())
                    .navigationTitle("局域网与有线互传")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("完成") {
                                dismiss()
                            }
                        }
                    }
            }
            .presentationDetents([.medium, .fraction(0.88)])
        }
    }

    private var transferList: some View {
        List {
            Section {
                Picker("互传模式", selection: $mode) {
                    ForEach(TransferMode.allCases) { m in
                        Text(m.rawValue).tag(m)
                    }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            }

            switch mode {
            case .pcWeb:
                pcWebSections
            case .wiredUSB:
                wiredUSBSections
            case .iosP2P:
                iosP2PSections
            }
        }
        .scrollContentBackground(.hidden)
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.item],
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result {
                Task {
                    await wired.importSelectedFiles(urls: urls, modelContext: modelContext)
                }
            }
        }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            if !didInitializeMode {
                didInitializeMode = true
                mode = initialMode
                if let preselectedItem {
                    selectedItemIDs = [preselectedItem.id]
                    exportScope = .selected
                }
            }
            wired.refreshLists()
            syncActiveMode(mode)
        }
        .onChange(of: mode) { _, newMode in
            syncActiveMode(newMode)
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            webServer.stop()
            manager.stop()
        }
    }

    // MARK: - 1. 电脑网页

    @ViewBuilder
    private var pcWebSections: some View {
        if webServer.localNetworkPermissionDenied {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Label("未授权「本地网络」权限", systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.orange)
                    Text("iOS 已拦截局域网监听，导致电脑无法访问手机端口。请前往系统设置打开「本地网络」开关，或直接使用「有线导入」。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("打开系统设置授权「本地网络」") {
                        if let settingsURL = URL(string: UIApplication.openSettingsURLString) {
                            openURL(settingsURL)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                .padding(.vertical, 4)
            }
        }

        Section("电脑浏览器直连（零客户端 / 支持 USB 隧道）") {
            VStack(spacing: 12) {
                if let qr = webServer.qrImage {
                    Image(uiImage: qr)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 170, height: 170)
                        .padding(10)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }

                if let urlStr = webServer.serverURLString {
                    HStack {
                        Text(urlStr)
                            .font(.system(size: 14, weight: .semibold, design: .monospaced))
                            .textSelection(.enabled)
                        Spacer()
                        Button(copiedAddress ? "已复制" : "复制地址") {
                            UIPasteboard.general.string = urlStr
                            copiedAddress = true
                            Task {
                                try? await Task.sleep(nanoseconds: 1_500_000_000)
                                copiedAddress = false
                            }
                        }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                }

                HStack {
                    Label(
                        webServer.requestCount > 0
                            ? "已响应电脑请求：\(webServer.requestCount) 次"
                            : "服务监听中（端口 \(webServer.activePort)）",
                        systemImage: webServer.requestCount > 0 ? "checkmark.circle.fill" : "dot.radiowaves.left.and.right"
                    )
                    .font(.caption)
                    .foregroundStyle(webServer.requestCount > 0 ? AnyShapeStyle(Color.green) : AnyShapeStyle(.secondary))
                    Spacer()
                    Button("刷新网络") {
                        webServer.refreshNetwork()
                    }
                    .font(.caption.weight(.medium))
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                Text(webServer.statusText.isEmpty ? "同一 Wi-Fi / 热点下用电脑浏览器打开，即可浏览、上传文件、导出 Obsidian Markdown。" : webServer.statusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                if let err = webServer.lastError {
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        }

        if webServer.availableEndpoints.count > 1 {
            Section("可用连接地址（点击切换二维码）") {
                ForEach(webServer.availableEndpoints) { ep in
                    Button {
                        webServer.selectEndpoint(ep.url)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(ep.label)
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(.primary)
                                Text(ep.url)
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if webServer.selectedEndpointURL == ep.url {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(.cyan)
                            }
                        }
                    }
                }
            }
        }

        Section("排查提示") {
            Text("若校园网/宿舍 Wi-Fi 存在「客户端隔离」，电脑将无法通过局域网 IP 访问手机。此时可：\n1. 开启 iPhone「个人热点」让电脑连接后刷新网络（网页传书不消耗流量）；\n2. 或直接切到顶部「有线导入」，通过数据线文件共享 / USB 隧道（http://127.0.0.1:\(webServer.activePort)）互传。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }

        if let preselectedItem {
            Section("当前置顶分享条目（已在电脑网页置顶）") {
                itemRow(preselectedItem, isFixed: true)
            }
        }

        if !webServer.pcPushedLinks.isEmpty {
            Section("从电脑接收的链接（\(webServer.pcPushedLinks.count)）") {
                ForEach(webServer.pcPushedLinks, id: \.self) { link in
                    Label(link, systemImage: "arrow.down.circle.fill")
                        .font(.caption)
                        .lineLimit(1)
                }
            }
        }
    }

    // MARK: - 2. 有线导入 / 导出

    @ViewBuilder
    private var wiredUSBSections: some View {
        Section("USB 数据线共享目录（零网络依赖）") {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Label("文件 → 我的 iPhone → recall → RecallSync", systemImage: "cable.connector")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Button("刷新") {
                        wired.refreshLists()
                    }
                    .font(.caption.weight(.medium))
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                Text("电脑数据线打开「Apple 设备 / iTunes / 爱思助手 → 文件共享 → recall」，即可与电脑双向拖拽文件。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(spacing: 14) {
                    Label("待导入 Inbox：\(wired.pendingInboxFiles.count) 个", systemImage: "tray.and.arrow.down")
                        .font(.caption)
                        .foregroundStyle(wired.pendingInboxFiles.isEmpty ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color.cyan))
                    Label("已导出 Export：\(wired.exportedEntries.count) 项", systemImage: "tray.and.arrow.up")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
        }

        Section("有线导入（电脑 → 手机）") {
            Button {
                Task {
                    await wired.scanInbox(modelContext: modelContext)
                }
            } label: {
                HStack {
                    Label("扫描有线导入目录（Inbox）", systemImage: "folder.badge.plus")
                    Spacer()
                    if wired.isBusy {
                        ProgressView().controlSize(.small)
                    } else if !wired.pendingInboxFiles.isEmpty {
                        Text("\(wired.pendingInboxFiles.count)")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(.cyan.opacity(0.18), in: Capsule())
                    }
                }
            }
            .disabled(wired.isBusy)

            Button {
                showFileImporter = true
            } label: {
                Label("从系统「文件」/ 外接 U 盘选择导入", systemImage: "externaldrive.badge.plus")
            }
            .disabled(wired.isBusy)

            Text("支持格式：.recallpkg 离线包、.json 备份、.txt 批量链接列表（每行一个 URL 自动采集）、.md Obsidian 笔记，以及本地图片/视频。")
                .font(.caption)
                .foregroundStyle(.secondary)

            if !wired.pendingInboxFiles.isEmpty {
                ForEach(wired.pendingInboxFiles, id: \.path) { file in
                    HStack {
                        Image(systemName: "doc.fill")
                            .foregroundStyle(.cyan)
                        Text(file.lastPathComponent)
                            .font(.caption)
                            .lineLimit(1)
                        Spacer()
                    }
                }
            }
        }

        Section("有线导出（手机 → 电脑）") {
            if preselectedItem == nil && !allItems.isEmpty {
                Picker("导出范围", selection: $exportScope) {
                    Text("全部收藏（\(allItems.count)）").tag(ExportScope.all)
                    Text("仅已选（\(selectedItemIDs.count)）").tag(ExportScope.selected)
                }
                .pickerStyle(.segmented)
            }

            Button {
                wired.exportObsidianBundle(items: wiredExportItems)
            } label: {
                Label("导出 Obsidian Markdown + 媒体到共享目录", systemImage: "doc.richtext")
            }
            .disabled(wired.isBusy || wiredExportItems.isEmpty)

            Button {
                wired.exportJSONBackup(items: wiredExportItems, folders: allFolders)
            } label: {
                Label("导出 JSON 完整备份到共享目录", systemImage: "curlybraces")
            }
            .disabled(wired.isBusy || wiredExportItems.isEmpty)

            Button {
                wired.exportRecallPackages(items: wiredExportItems)
            } label: {
                Label("导出 .recallpkg 离线包到共享目录", systemImage: "shippingbox")
            }
            .disabled(wired.isBusy || wiredExportItems.isEmpty)

            if !wired.exportedEntries.isEmpty {
                ForEach(wired.exportedEntries.prefix(5), id: \.path) { entry in
                    HStack {
                        Image(systemName: "folder.fill")
                            .foregroundStyle(.secondary)
                        Text(entry.lastPathComponent)
                            .font(.caption)
                            .lineLimit(1)
                        Spacer()
                    }
                }
                Button("清空 Export 导出目录", role: .destructive) {
                    wired.clearExports()
                }
                .font(.subheadline)
            }
        }

        Section("USB 线直连电脑网页工作台") {
            Text("保持当前页面打开时，本机服务已在端口 \(webServer.activePort) 就绪。插上数据线后在电脑运行仓库内的 tools/usb-connect.bat（基于 iproxy / pymobiledevice3），浏览器直接打开 http://127.0.0.1:\(webServer.activePort) 即可高速管理收藏与拖拽上传。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }

        if !wired.statusMessage.isEmpty || wired.lastError != nil {
            Section("有线传输状态") {
                if !wired.statusMessage.isEmpty {
                    Text(wired.statusMessage)
                        .font(.footnote)
                        .foregroundStyle(.green)
                }
                if let err = wired.lastError {
                    Text(err)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }
        }

        if !wired.recentLogs.isEmpty {
            Section("最近有线传输记录") {
                ForEach(wired.recentLogs.prefix(8), id: \.self) { line in
                    Text(line)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: - 3. 附近 iPhone

    @ViewBuilder
    private var iosP2PSections: some View {
        localStatusSection
        nearbyPeersSection
        itemsSection

        if !manager.receivedTitles.isEmpty {
            Section("本次已接收（\(manager.receivedTitles.count)）") {
                ForEach(manager.receivedTitles, id: \.self) { title in
                    Label(title, systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.primary)
                }
            }
        }
    }

    private var localStatusSection: some View {
        Section("本机状态") {
            HStack {
                Image(systemName: "wifi.circle.fill")
                    .font(.title2)
                    .foregroundStyle(manager.isActive ? .cyan : .secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(manager.localPeerID.displayName)
                        .font(.system(size: 15, weight: .semibold))
                    Text(manager.transferStatus.isEmpty ? "同一 Wi-Fi / 热点下打开此页面即可互传" : manager.transferStatus)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("重新搜索") {
                    manager.restart(modelContext: modelContext)
                }
                .font(.caption.weight(.medium))
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            if let prog = manager.transferProgress {
                ProgressView(value: prog)
                    .progressViewStyle(.linear)
                    .tint(.cyan)
            }

            if let err = manager.lastError {
                VStack(alignment: .leading, spacing: 6) {
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(.red)
                    Button("前往系统设置检查「本地网络」权限") {
                        if let settingsURL = URL(string: UIApplication.openSettingsURLString) {
                            openURL(settingsURL)
                        }
                    }
                    .font(.caption.weight(.semibold))
                }
            }
        }
    }

    private var nearbyPeersSection: some View {
        Section("附近设备（点击连接或发送）") {
            if manager.connectedPeers.isEmpty && manager.discoveredPeers.isEmpty {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("正在搜索同局域网内打开「附近 iPhone」的设备...")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } else {
                ForEach(manager.connectedPeers, id: \.self) { peer in
                    HStack {
                        Label(peer.displayName, systemImage: "iphone.radiowaves.left.and.right")
                            .foregroundStyle(.primary)
                        Spacer()
                        Text("已连接")
                            .font(.caption)
                            .foregroundStyle(.green)

                        Button("发送(\(itemsToSend.count))") {
                            Task {
                                await manager.send(items: itemsToSend, to: peer)
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(itemsToSend.isEmpty || manager.transferProgress != nil)
                    }
                }

                ForEach(manager.discoveredPeers.filter { !manager.connectedPeers.contains($0) }, id: \.self) { peer in
                    Button {
                        manager.connect(to: peer)
                    } label: {
                        HStack {
                            Label(peer.displayName, systemImage: "iphone")
                                .foregroundStyle(.primary)
                            Spacer()
                            Text("点击连接")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                }
            }
        }
    }

    private var itemsSection: some View {
        Section(preselectedItem != nil ? "待发送资源" : "选择要发送的收藏（不选也可直接接收）") {
            if let preselectedItem {
                itemRow(preselectedItem, isFixed: true)
            } else if allItems.isEmpty {
                Text("暂无收藏，连接对方设备后可直接接收资源")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(allItems) { item in
                    Button {
                        if selectedItemIDs.contains(item.id) {
                            selectedItemIDs.remove(item.id)
                        } else {
                            selectedItemIDs.insert(item.id)
                        }
                    } label: {
                        itemRow(item, isFixed: false)
                    }
                }
            }
        }
    }

    private func itemRow(_ item: CollectedItem, isFixed: Bool) -> some View {
        let checked = isFixed || selectedItemIDs.contains(item.id)
        return HStack(spacing: 10) {
            if !isFixed {
                Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(checked ? Color.accentColor : .secondary)
            }
            PlatformBadge(platform: item.platform)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title.isEmpty ? item.authorName : item.title)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text("\(item.authorName) · \(item.mediaItems.count) 个媒体")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    private var itemsToSend: [CollectedItem] {
        if let preselectedItem { return [preselectedItem] }
        return allItems.filter { selectedItemIDs.contains($0.id) }
    }

    private var wiredExportItems: [CollectedItem] {
        if let preselectedItem { return [preselectedItem] }
        if exportScope == .selected {
            return itemsToSend
        }
        return allItems
    }

    private func syncActiveMode(_ newMode: TransferMode) {
        switch newMode {
        case .pcWeb:
            manager.stop()
            webServer.start(modelContext: modelContext, highlightedItemID: preselectedItem?.id)
        case .wiredUSB:
            manager.stop()
            wired.refreshLists()
            // Keep HTTP server alive on localhost/8765 for USB tunnel bridge too
            webServer.start(modelContext: modelContext, highlightedItemID: preselectedItem?.id)
        case .iosP2P:
            webServer.stop()
            manager.start(modelContext: modelContext)
        }
    }
}
