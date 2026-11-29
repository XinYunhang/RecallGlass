import SwiftUI
import SwiftData
import MultipeerConnectivity

struct LANTransferView: View {
    var preselectedItem: CollectedItem? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \CollectedItem.createdAt, order: .reverse) private var allItems: [CollectedItem]

    @State private var manager = LANTransferManager.shared
    @State private var selectedItemIDs: Set<UUID> = []

    var body: some View {
        NavigationStack {
            List {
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
                manager.start(modelContext: modelContext)
            }
            .onDisappear {
                manager.stop()
            }
        }
        .presentationDetents([.medium, .fraction(0.88)])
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
                    Text("正在搜索同局域网内打开「局域网资源互传」的设备...")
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
}
