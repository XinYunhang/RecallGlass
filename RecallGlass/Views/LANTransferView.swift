import SwiftUI
import SwiftData
import MultipeerConnectivity

struct LANTransferView: View {
    enum TransferMode: String, CaseIterable, Identifiable {
        case pcWeb = "电脑互传（网页）"
        case iosP2P = "附近 iPhone"
        var id: String { rawValue }
    }

    var preselectedItem: CollectedItem? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \CollectedItem.createdAt, order: .reverse) private var allItems: [CollectedItem]

    @State private var mode: TransferMode = .pcWeb
    @State private var webServer = LANWebServer.shared
    @State private var manager = LANTransferManager.shared
    @State private var selectedItemIDs: Set<UUID> = []
    @State private var copiedAddress = false

    var body: some View {
        NavigationStack {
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

                if mode == .pcWeb {
                    pcWebSections
                } else {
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
            }
            .scrollContentBackground(.hidden)
            .background(LiquidHeaderBackdrop())
            .navigationTitle("局域网资源互传")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        dismiss()
                    }
                }
            }
            .onAppear {
                if let preselectedItem {
                    selectedItemIDs = [preselectedItem.id]
                }
                syncActiveMode(mode)
            }
            .onChange(of: mode) { _, newMode in
                syncActiveMode(newMode)
            }
            .onDisappear {
                webServer.stop()
                manager.stop()
            }
        }
        .presentationDetents([.medium, .fraction(0.88)])
    }

    @ViewBuilder
    private var pcWebSections: some View {
        Section("电脑浏览器直连（零客户端）") {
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

                Text(webServer.statusText.isEmpty ? "同一 Wi-Fi / 热点下用电脑浏览器打开，即可浏览、导出 Obsidian Markdown、下载原图，或把电脑链接反向推送到手机。" : webServer.statusText)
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
            }

            if let prog = manager.transferProgress {
                ProgressView(value: prog)
                    .progressViewStyle(.linear)
                    .tint(.cyan)
            }

            if let err = manager.lastError {
                Text(err)
                    .font(.caption)
                    .foregroundStyle(.red)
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

    private func syncActiveMode(_ newMode: TransferMode) {
        switch newMode {
        case .pcWeb:
            manager.stop()
            webServer.start(modelContext: modelContext, highlightedItemID: preselectedItem?.id)
        case .iosP2P:
            webServer.stop()
            manager.start(modelContext: modelContext)
        }
    }
}
