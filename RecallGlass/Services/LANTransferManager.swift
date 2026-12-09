import Foundation
import MultipeerConnectivity
import SwiftData
import Observation
import UIKit

enum LANTransferError: LocalizedError {
    case invalidPacket
    case noPeerConnected
    case missingData

    var errorDescription: String? {
        switch self {
        case .invalidPacket: return "收到的数据包格式无效或已损坏"
        case .noPeerConnected: return "请先连接一台附近设备"
        case .missingData: return "文件写入或读取失败"
        }
    }
}

enum RecallTransferPacket {
    private static let magic = Data("RCL1".utf8)

    struct FileDescriptor: Codable {
        let relativePath: String
        let filename: String
        let byteLength: Int
    }

    struct Manifest: Codable {
        var sourceURL: String
        var canonicalURL: String
        var platformRaw: String
        var externalID: String
        var title: String
        var bodyText: String
        var authorName: String
        var authorHandle: String
        var authorAvatarLocalPath: String?
        var authorAvatarRemoteURL: String?
        var coverLocalPath: String?
        var coverRemoteURL: String?
        var coverWidth: Double
        var coverHeight: Double
        var bgmTitle: String?
        var bgmAuthor: String?
        var bgmLocalPath: String?
        var bgmRemoteURL: String?
        var personalNote: String
        var extractionSource: String
        var createdAt: Date
        var publishedAt: Date?
        var mediaItems: [MediaAsset]
        var hashtags: [String]
        var highlights: [TextHighlight]
        var quotedPost: QuotedPost?
        var aiMessages: [ChatMessage]
        var files: [FileDescriptor]
    }

    static func pack(item: CollectedItem) throws -> URL {
        var collectedRelativePaths: [String] = []
        func appendPath(_ rel: String?) {
            guard let rel, !rel.isEmpty, !collectedRelativePaths.contains(rel) else { return }
            collectedRelativePaths.append(rel)
        }

        appendPath(item.authorAvatarLocalPath)
        appendPath(item.coverLocalPath)
        appendPath(item.bgmLocalPath)
        for asset in item.mediaItems {
            appendPath(asset.localImagePath)
            appendPath(asset.localVideoPath)
        }

        var descriptors: [FileDescriptor] = []
        var fileBlobs: [Data] = []
        for rel in collectedRelativePaths {
            if let url = AppGroupConfig.resolveMediaURL(relativePath: rel),
               let data = try? Data(contentsOf: url), !data.isEmpty {
                let fname = URL(fileURLWithPath: rel).lastPathComponent
                descriptors.append(FileDescriptor(relativePath: rel, filename: fname, byteLength: data.count))
                fileBlobs.append(data)
            }
        }

        let manifest = Manifest(
            sourceURL: item.sourceURL,
            canonicalURL: item.canonicalURL,
            platformRaw: item.platformRaw,
            externalID: item.externalID,
            title: item.title,
            bodyText: item.bodyText,
            authorName: item.authorName,
            authorHandle: item.authorHandle,
            authorAvatarLocalPath: item.authorAvatarLocalPath,
            authorAvatarRemoteURL: item.authorAvatarRemoteURL,
            coverLocalPath: item.coverLocalPath,
            coverRemoteURL: item.coverRemoteURL,
            coverWidth: item.coverWidth,
            coverHeight: item.coverHeight,
            bgmTitle: item.bgmTitle,
            bgmAuthor: item.bgmAuthor,
            bgmLocalPath: item.bgmLocalPath,
            bgmRemoteURL: item.bgmRemoteURL,
            personalNote: item.personalNote,
            extractionSource: item.extractionSource,
            createdAt: item.createdAt,
            publishedAt: item.publishedAt,
            mediaItems: item.mediaItems,
            hashtags: item.hashtags,
            highlights: item.highlights,
            quotedPost: item.quotedPost,
            aiMessages: item.aiMessages,
            files: descriptors
        )

        let encoder = JSONEncoder()
        let manifestData = try encoder.encode(manifest)

        let outURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("recall_\(UUID().uuidString).recallpkg")
        FileManager.default.createFile(atPath: outURL.path, contents: nil)
        let handle = try FileHandle(forWritingTo: outURL)
        defer { try? handle.close() }

        var lenBE = UInt64(manifestData.count).bigEndian
        let lenData = Data(bytes: &lenBE, count: 8)
        try handle.write(contentsOf: magic)
        try handle.write(contentsOf: lenData)
        try handle.write(contentsOf: manifestData)
        for blob in fileBlobs {
            try handle.write(contentsOf: blob)
        }

        return outURL
    }

    @MainActor
    static func unpack(fileURL: URL, into modelContext: ModelContext) throws -> CollectedItem {
        let data = try Data(contentsOf: fileURL)
        guard data.count >= 12, data.prefix(4) == magic else {
            throw LANTransferError.invalidPacket
        }

        var manifestLen: UInt64 = 0
        for b in data[4..<12] {
            manifestLen = (manifestLen << 8) | UInt64(b)
        }
        let manifestEnd = 12 + Int(manifestLen)
        guard manifestLen > 0, manifestEnd <= data.count else {
            throw LANTransferError.invalidPacket
        }

        let manifestData = data.subdata(in: 12..<manifestEnd)
        let manifest = try JSONDecoder().decode(Manifest.self, from: manifestData)

        let newID = UUID()
        let targetDir = AppGroupConfig.mediaRootURL.appendingPathComponent(newID.uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: targetDir, withIntermediateDirectories: true)

        var offset = manifestEnd
        var pathMap: [String: String] = [:]
        for fd in manifest.files {
            let end = offset + fd.byteLength
            guard fd.byteLength >= 0, end <= data.count else {
                throw LANTransferError.invalidPacket
            }
            let blob = data.subdata(in: offset..<end)
            offset = end
            let destFile = targetDir.appendingPathComponent(fd.filename)
            try blob.write(to: destFile, options: .atomic)
            pathMap[fd.relativePath] = "\(newID.uuidString)/\(fd.filename)"
        }

        let remappedAssets = manifest.mediaItems.map { asset -> MediaAsset in
            var copy = asset
            copy.id = UUID()
            if let oldImg = copy.localImagePath { copy.localImagePath = pathMap[oldImg] }
            if let oldVid = copy.localVideoPath { copy.localVideoPath = pathMap[oldVid] }
            return copy
        }

        let newItem = CollectedItem(
            id: newID,
            sourceURL: manifest.sourceURL,
            canonicalURL: manifest.canonicalURL,
            platform: SourcePlatform(rawValue: manifest.platformRaw) ?? .web,
            externalID: manifest.externalID,
            title: manifest.title,
            bodyText: manifest.bodyText,
            authorName: manifest.authorName,
            authorHandle: manifest.authorHandle,
            authorAvatarLocalPath: manifest.authorAvatarLocalPath.flatMap { pathMap[$0] },
            authorAvatarRemoteURL: manifest.authorAvatarRemoteURL,
            coverLocalPath: manifest.coverLocalPath.flatMap { pathMap[$0] },
            coverRemoteURL: manifest.coverRemoteURL,
            coverWidth: manifest.coverWidth,
            coverHeight: manifest.coverHeight,
            bgmTitle: manifest.bgmTitle,
            bgmAuthor: manifest.bgmAuthor,
            bgmLocalPath: manifest.bgmLocalPath.flatMap { pathMap[$0] },
            bgmRemoteURL: manifest.bgmRemoteURL,
            folderID: nil,
            personalNote: manifest.personalNote,
            isPinned: false,
            isFavorite: false,
            extractionSource: "\(manifest.extractionSource)·LAN",
            createdAt: Date(),
            publishedAt: manifest.publishedAt,
            mediaItems: remappedAssets,
            hashtags: manifest.hashtags,
            highlights: manifest.highlights,
            quotedPost: manifest.quotedPost,
            aiMessages: manifest.aiMessages
        )

        modelContext.insert(newItem)
        try modelContext.save()
        return newItem
    }
}

@MainActor
@Observable
final class LANTransferManager: NSObject {
    static let shared = LANTransferManager()

    private let serviceType = "recallglass"
    let localPeerID: MCPeerID

    private var session: MCSession?
    private var advertiser: MCNearbyServiceAdvertiser?
    private var browser: MCNearbyServiceBrowser?
    private var activeContext: ModelContext?
    private var progressObservation: NSKeyValueObservation?
    private var connectingPeerNames: Set<String> = []

    var isActive = false
    var discoveredPeers: [MCPeerID] = []
    var connectedPeers: [MCPeerID] = []
    var transferProgress: Double?
    var transferStatus = ""
    var receivedTitles: [String] = []
    var lastError: String?

    private override init() {
        self.localPeerID = Self.loadOrCreatePeerID()
        super.init()
    }

    private static func loadOrCreatePeerID() -> MCPeerID {
        let nameKey = "recall.lan.peerDisplayName"
        let dataKey = "recall.lan.peerid"
        let currentName = UIDevice.current.name
        let defaults = UserDefaults.standard

        if defaults.string(forKey: nameKey) == currentName,
           let savedData = defaults.data(forKey: dataKey),
           let unarchived = try? NSKeyedUnarchiver.unarchivedObject(ofClass: MCPeerID.self, from: savedData) {
            return unarchived
        }

        let peer = MCPeerID(displayName: currentName)
        if let encoded = try? NSKeyedArchiver.archivedData(withRootObject: peer, requiringSecureCoding: true) {
            defaults.set(currentName, forKey: nameKey)
            defaults.set(encoded, forKey: dataKey)
        }
        return peer
    }

    func restart(modelContext: ModelContext) {
        stop()
        start(modelContext: modelContext)
    }

    func start(modelContext: ModelContext) {
        self.activeContext = modelContext
        guard !isActive else { return }

        lastError = nil
        discoveredPeers = []
        connectedPeers = []
        connectingPeerNames = []

        let sess = MCSession(peer: localPeerID, securityIdentity: nil, encryptionPreference: .optional)
        sess.delegate = self
        self.session = sess

        let adv = MCNearbyServiceAdvertiser(peer: localPeerID, discoveryInfo: nil, serviceType: serviceType)
        adv.delegate = self
        adv.startAdvertisingPeer()
        self.advertiser = adv

        let br = MCNearbyServiceBrowser(peer: localPeerID, serviceType: serviceType)
        br.delegate = self
        br.startBrowsingForPeers()
        self.browser = br

        isActive = true
        transferStatus = "正在局域网内广播与搜索附近设备..."
    }

    func stop() {
        progressObservation?.invalidate()
        progressObservation = nil
        advertiser?.stopAdvertisingPeer()
        advertiser?.delegate = nil
        advertiser = nil
        browser?.stopBrowsingForPeers()
        browser?.delegate = nil
        browser = nil
        session?.disconnect()
        session?.delegate = nil
        session = nil
        isActive = false
        discoveredPeers = []
        connectedPeers = []
        transferProgress = nil
        transferStatus = ""
    }

    func connect(to peer: MCPeerID) {
        guard let session, let browser else { return }
        lastError = nil
        transferStatus = "正在连接 \(peer.displayName)..."
        browser.invitePeer(peer, to: session, withContext: nil, timeout: 25)
    }

    func send(items: [CollectedItem], to peer: MCPeerID) async {
        guard let session, session.connectedPeers.contains(peer) else {
            lastError = LANTransferError.noPeerConnected.localizedDescription
            return
        }
        guard !items.isEmpty else { return }

        lastError = nil
        for (idx, item) in items.enumerated() {
            do {
                transferStatus = "正在打包（\(idx + 1)/\(items.count)）：\(item.title)"
                transferProgress = 0.05
                let pkgURL = try RecallTransferPacket.pack(item: item)

                try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                    self.transferStatus = "正在发送到 \(peer.displayName)（\(idx + 1)/\(items.count)）..."
                    let prog = session.sendResource(at: pkgURL, withName: "recall_\(item.id.uuidString).recallpkg", toPeer: peer) { err in
                        try? FileManager.default.removeItem(at: pkgURL)
                        if let err {
                            cont.resume(throwing: err)
                        } else {
                            cont.resume()
                        }
                    }
                    if let prog {
                        self.progressObservation = prog.observe(\.fractionCompleted, options: [.new]) { p, _ in
                            Task { @MainActor in
                                self.transferProgress = p.fractionCompleted
                            }
                        }
                    }
                }
            } catch {
                lastError = error.localizedDescription
                transferProgress = nil
                transferStatus = "发送失败"
                return
            }
        }

        progressObservation?.invalidate()
        progressObservation = nil
        transferProgress = nil
        transferStatus = "已成功发送 \(items.count) 条收藏到 \(peer.displayName)"
    }
}

extension LANTransferManager: MCSessionDelegate {
    nonisolated func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        let peers = session.connectedPeers
        Task { @MainActor in
            self.connectedPeers = peers
            switch state {
            case .connected:
                self.connectingPeerNames.remove(peerID.displayName)
                self.lastError = nil
                self.transferStatus = "已连接到 \(peerID.displayName)"
            case .connecting:
                self.connectingPeerNames.insert(peerID.displayName)
                self.transferStatus = "正在与 \(peerID.displayName) 建立连接..."
            case .notConnected:
                let wasConnecting = self.connectingPeerNames.remove(peerID.displayName) != nil
                if self.isActive {
                    self.transferStatus = "\(peerID.displayName) 已断开连接"
                    if wasConnecting {
                        self.lastError = "与 \(peerID.displayName) 连接握手失败，请确认双方已开启「本地网络」权限且未处于校园网客户端隔离环境"
                    }
                }
            @unknown default:
                break
            }
        }
    }

    nonisolated func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {}

    nonisolated func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String, fromPeer peerID: MCPeerID) {}

    nonisolated func session(
        _ session: MCSession,
        didStartReceivingResourceWithName resourceName: String,
        fromPeer peerID: MCPeerID,
        with progress: Progress
    ) {
        Task { @MainActor in
            self.lastError = nil
            self.transferProgress = 0.05
            self.transferStatus = "正在接收来自 \(peerID.displayName) 的资源..."
            self.progressObservation = progress.observe(\.fractionCompleted, options: [.new]) { p, _ in
                Task { @MainActor in
                    self.transferProgress = p.fractionCompleted
                }
            }
        }
    }

    nonisolated func session(
        _ session: MCSession,
        didFinishReceivingResourceWithName resourceName: String,
        fromPeer peerID: MCPeerID,
        at localURL: URL?,
        withError error: Error?
    ) {
        // Must synchronously copy localURL before this delegate callback returns!
        var copiedURL: URL?
        if error == nil, let localURL {
            let dest = FileManager.default.temporaryDirectory
                .appendingPathComponent("recv_\(UUID().uuidString).recallpkg")
            if (try? FileManager.default.copyItem(at: localURL, to: dest)) != nil {
                copiedURL = dest
            }
        }

        Task { @MainActor in
            self.progressObservation?.invalidate()
            self.progressObservation = nil
            self.transferProgress = nil

            if let error {
                self.lastError = error.localizedDescription
                self.transferStatus = "接收失败"
                return
            }
            guard let copiedURL, let ctx = self.activeContext else {
                self.lastError = LANTransferError.missingData.localizedDescription
                return
            }
            defer { try? FileManager.default.removeItem(at: copiedURL) }

            do {
                let imported = try RecallTransferPacket.unpack(fileURL: copiedURL, into: ctx)
                self.receivedTitles.insert(imported.title, at: 0)
                self.transferStatus = "已接收并入库：\(imported.title)"
            } catch {
                self.lastError = error.localizedDescription
                self.transferStatus = "解包失败"
            }
        }
    }
}

extension LANTransferManager: MCNearbyServiceAdvertiserDelegate {
    nonisolated func advertiser(
        _ advertiser: MCNearbyServiceAdvertiser,
        didReceiveInvitationFromPeer peerID: MCPeerID,
        withContext context: Data?,
        invitationHandler: @escaping (Bool, MCSession?) -> Void
    ) {
        Task { @MainActor in
            invitationHandler(self.isActive, self.session)
        }
    }

    nonisolated func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didNotStartAdvertisingPeer error: Error) {
        Task { @MainActor in
            self.lastError = "局域网广播启动失败：\(error.localizedDescription)"
        }
    }
}

extension LANTransferManager: MCNearbyServiceBrowserDelegate {
    nonisolated func browser(
        _ browser: MCNearbyServiceBrowser,
        foundPeer peerID: MCPeerID,
        withDiscoveryInfo info: [String: String]?
    ) {
        Task { @MainActor in
            if peerID != self.localPeerID && !self.discoveredPeers.contains(peerID) {
                self.discoveredPeers.append(peerID)
            }
        }
    }

    nonisolated func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {
        Task { @MainActor in
            self.discoveredPeers.removeAll { $0 == peerID }
        }
    }

    nonisolated func browser(_ browser: MCNearbyServiceBrowser, didNotStartBrowsingForPeers error: Error) {
        Task { @MainActor in
            self.lastError = "局域网搜索失败：\(error.localizedDescription)"
        }
    }
}
