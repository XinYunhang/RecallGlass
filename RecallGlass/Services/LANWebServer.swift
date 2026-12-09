import Foundation
import Network
import Darwin
import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftData
import UIKit
import Observation

struct LANEndpoint: Identifiable, Hashable {
    let id: String
    let label: String
    let url: String
}

@MainActor
@Observable
final class LANWebServer {
    static let shared = LANWebServer()

    var isRunning = false
    var serverURLString: String?
    var qrImage: UIImage?
    var availableEndpoints: [LANEndpoint] = []
    var selectedEndpointURL: String?
    var localNetworkPermissionDenied = false
    var activePort: UInt16 = 8765
    var requestCount = 0
    var statusText = ""
    var highlightedItemID: UUID?
    var pcPushedLinks: [String] = []
    var lastError: String?

    private var listener: NWListener?
    private var bonjourProbe: NWListener?
    private var modelContext: ModelContext?
    private let queue = DispatchQueue(label: "recall.lan.webserver", qos: .userInitiated)
    private let connectionStore = ConnectionStore()

    private final class ConnectionStore: @unchecked Sendable {
        var items: [ObjectIdentifier: NWConnection] = [:]
    }

    private init() {}

    func start(modelContext: ModelContext, highlightedItemID: UUID? = nil) {
        self.modelContext = modelContext
        self.highlightedItemID = highlightedItemID
        guard !isRunning else { return }

        lastError = nil
        localNetworkPermissionDenied = false
        pcPushedLinks = []
        requestCount = 0

        do {
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            let preferredPort = NWEndpoint.Port(rawValue: 8765)
            let nwListener: NWListener
            if let preferredPort, let fixed = try? NWListener(using: params, on: preferredPort) {
                nwListener = fixed
            } else {
                nwListener = try NWListener(using: params)
            }

            nwListener.stateUpdateHandler = { [weak self] state in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    switch state {
                    case .ready:
                        let port = nwListener.port?.rawValue ?? 8765
                        self.activePort = port
                        self.isRunning = true
                        self.lastError = nil
                        self.updateDetectedEndpoints(port: port)
                    case .waiting(let err):
                        self.lastError = "本地端口等待中：\(err.localizedDescription)"
                        self.statusText = "正在等待本地网络就绪..."
                    case .failed(let err):
                        self.isRunning = false
                        self.lastError = "本地服务启动失败：\(err.localizedDescription)"
                    case .cancelled:
                        self.isRunning = false
                    default:
                        break
                    }
                }
            }

            nwListener.newConnectionHandler = { [weak self] conn in
                self?.acceptConnection(conn)
            }

            self.listener = nwListener
            nwListener.start(queue: queue)
            startBonjourPermissionProbe()
        } catch {
            self.lastError = "无法启动本地 HTTP 服务：\(error.localizedDescription)"
        }
    }

    func refreshNetwork() {
        guard let ctx = modelContext else { return }
        let highlighted = highlightedItemID
        stop()
        start(modelContext: ctx, highlightedItemID: highlighted)
    }

    func selectEndpoint(_ url: String) {
        selectedEndpointURL = url
        serverURLString = url
        qrImage = Self.makeQRCode(for: url)
    }

    func stop() {
        listener?.cancel()
        listener = nil
        bonjourProbe?.cancel()
        bonjourProbe = nil
        queue.async { [connectionStore] in
            for (_, conn) in connectionStore.items {
                conn.cancel()
            }
            connectionStore.items.removeAll()
        }
        isRunning = false
        serverURLString = nil
        selectedEndpointURL = nil
        availableEndpoints = []
        qrImage = nil
        statusText = ""
    }

    private func startBonjourPermissionProbe() {
        bonjourProbe?.cancel()
        bonjourProbe = nil

        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        guard let probe = try? NWListener(using: params) else { return }
        probe.service = NWListener.Service(name: UIDevice.current.name, type: "_recallglass._tcp")
        probe.newConnectionHandler = { conn in
            conn.cancel()
        }
        probe.stateUpdateHandler = { [weak self] state in
            Task { @MainActor [weak self] in
                guard let self else { return }
                switch state {
                case .ready:
                    self.localNetworkPermissionDenied = false
                case .waiting(let err), .failed(let err):
                    if Self.isLocalNetworkDeniedError(err) {
                        self.localNetworkPermissionDenied = true
                    }
                default:
                    break
                }
            }
        }
        self.bonjourProbe = probe
        probe.start(queue: queue)
    }

    private func updateDetectedEndpoints(port: UInt16) {
        let detected = Self.detectEndpoints(port: port)
        availableEndpoints = detected

        let preferred: LANEndpoint?
        if let current = selectedEndpointURL,
           let match = detected.first(where: { $0.url == current }) {
            preferred = match
        } else {
            preferred = detected.first
        }

        if let preferred {
            selectEndpoint(preferred.url)
            let hasLANIP = detected.contains { $0.id != "usb-tunnel" }
            if hasLANIP {
                statusText = "服务已就绪，电脑浏览器打开下方地址或扫码即可互传"
            } else {
                statusText = "未检测到 Wi-Fi / 热点 IP，当前可通过 USB 隧道直连或开启个人热点"
            }
        }
    }

    private nonisolated func acceptConnection(_ connection: NWConnection) {
        let connID = ObjectIdentifier(connection)
        let store = connectionStore
        store.items[connID] = connection
        connection.stateUpdateHandler = { state in
            switch state {
            case .failed, .cancelled:
                store.items.removeValue(forKey: connID)
            default:
                break
            }
        }
        connection.start(queue: queue)
        receiveHTTPRequest(on: connection, connID: connID, buffer: Data(), sentContinue: false)
    }

    private nonisolated func receiveHTTPRequest(
        on connection: NWConnection,
        connID: ObjectIdentifier,
        buffer: Data,
        sentContinue: Bool
    ) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 262_144) { [weak self] data, _, isComplete, error in
            guard let self else {
                connection.cancel()
                return
            }
            var accumulated = buffer
            if let data, !data.isEmpty {
                accumulated.append(data)
            }

            if !sentContinue && Self.needsExpectContinue(in: accumulated) {
                let contData = Data("HTTP/1.1 100 Continue\r\n\r\n".utf8)
                connection.send(content: contData, completion: .contentProcessed { _ in })
                self.receiveHTTPRequest(on: connection, connID: connID, buffer: accumulated, sentContinue: true)
                return
            }

            if let parsed = Self.tryParseHTTPRequest(from: accumulated) {
                let store = self.connectionStore
                Task {
                    let responseData = await self.handleRequest(
                        method: parsed.method,
                        path: parsed.path,
                        headers: parsed.headers,
                        body: parsed.body
                    )
                    self.queue.async {
                        connection.send(
                            content: responseData,
                            contentContext: .finalMessage,
                            isComplete: true,
                            completion: .contentProcessed { _ in
                                self.queue.asyncAfter(deadline: .now() + 0.45) {
                                    store.items.removeValue(forKey: connID)?.cancel()
                                }
                            }
                        )
                    }
                }
                return
            }

            if isComplete || error != nil || accumulated.count > 50_000_000 {
                self.connectionStore.items.removeValue(forKey: connID)?.cancel()
                return
            }

            self.receiveHTTPRequest(on: connection, connID: connID, buffer: accumulated, sentContinue: sentContinue)
        }
    }

    private nonisolated static func needsExpectContinue(in data: Data) -> Bool {
        let separator = Data("\r\n\r\n".utf8)
        guard let headerEnd = data.range(of: separator) else { return false }
        let headerData = data[..<headerEnd.lowerBound]
        guard let headerStr = String(data: headerData, encoding: .utf8) else { return false }
        return headerStr.lowercased().contains("expect: 100-continue")
    }

    private nonisolated static func tryParseHTTPRequest(
        from data: Data
    ) -> (method: String, path: String, headers: [String: String], body: Data)? {
        let separator = Data("\r\n\r\n".utf8)
        guard let headerEnd = data.range(of: separator) else { return nil }
        let headerData = data[..<headerEnd.lowerBound]
        guard let headerStr = String(data: headerData, encoding: .utf8) else { return nil }

        let lines = headerStr.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { return nil }
        let parts = requestLine.split(separator: " ", maxSplits: 2)
        guard parts.count >= 2 else { return nil }
        let method = String(parts[0]).uppercased()
        let rawTarget = String(parts[1])
        let rawPath = rawTarget.split(separator: "?", maxSplits: 1).first.map(String.init) ?? rawTarget
        let path = rawPath.removingPercentEncoding ?? rawPath

        var headers: [String: String] = [:]
        var contentLength = 0
        for line in lines.dropFirst() {
            if let colonIdx = line.firstIndex(of: ":") {
                let k = line[..<colonIdx].trimmingCharacters(in: .whitespaces).lowercased()
                let v = line[line.index(after: colonIdx)...].trimmingCharacters(in: .whitespaces)
                headers[k] = v
                if k == "content-length" {
                    contentLength = Int(v) ?? 0
                }
            }
        }

        let bodyStart = headerEnd.upperBound
        let availableBody = data.count - bodyStart
        guard availableBody >= contentLength else { return nil }

        let bodyEnd = min(data.count, bodyStart + contentLength)
        let body = data.subdata(in: bodyStart..<bodyEnd)
        return (method, path, headers, body)
    }

    private func handleRequest(
        method: String,
        path: String,
        headers: [String: String],
        body: Data
    ) async -> Data {
        requestCount += 1

        if method == "OPTIONS" {
            return Self.httpResponse(status: "204 No Content", contentType: "text/plain", body: Data())
        }

        if method == "GET" && (path == "/" || path == "/index.html") {
            return Self.httpResponse(
                status: "200 OK",
                contentType: "text/html; charset=utf-8",
                body: Data(Self.webUIHTML.utf8)
            )
        }

        if method == "GET" && path == "/api/ping" {
            let json = #"{"ok":true,"port":\#(activePort)}"#
            return Self.httpResponse(status: "200 OK", contentType: "application/json; charset=utf-8", body: Data(json.utf8))
        }

        if method == "GET" && path == "/api/items" {
            let payload = buildItemsJSON()
            return Self.httpResponse(status: "200 OK", contentType: "application/json; charset=utf-8", body: payload)
        }

        if method == "GET" && path == "/api/export-backup" {
            let backup = buildFullBackupJSON()
            let stamp = Date().formatted(.iso8601.year().month().day())
            return Self.httpResponse(
                status: "200 OK",
                contentType: "application/json; charset=utf-8",
                extraHeaders: ["Content-Disposition": "attachment; filename=\"RecallBackup-\(stamp).json\""],
                body: backup
            )
        }

        if method == "GET" && path.hasPrefix("/api/item/") && path.hasSuffix("/markdown") {
            let trimmed = String(path.dropFirst("/api/item/".count).dropLast("/markdown".count))
            if let uuid = UUID(uuidString: trimmed),
               let result = buildMarkdown(for: uuid) {
                let encodedName = result.filename.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "recall.md"
                return Self.httpResponse(
                    status: "200 OK",
                    contentType: "text/markdown; charset=utf-8",
                    extraHeaders: ["Content-Disposition": "attachment; filename*=UTF-8''\(encodedName)"],
                    body: Data(result.markdown.utf8)
                )
            }
            return Self.httpResponse(status: "404 Not Found", contentType: "text/plain; charset=utf-8", body: Data("Not Found".utf8))
        }

        if method == "GET" && path.hasPrefix("/media/") {
            let sub = String(path.dropFirst("/media/".count))
            let comps = sub.split(separator: "/").map(String.init)
            if comps.count == 2,
               let uuid = UUID(uuidString: comps[0]),
               !comps[1].isEmpty,
               !comps[1].contains("..") {
                let rel = "\(uuid.uuidString)/\(comps[1])"
                if let fileURL = AppGroupConfig.resolveMediaURL(relativePath: rel),
                   let data = try? Data(contentsOf: fileURL) {
                    return Self.httpResponse(
                        status: "200 OK",
                        contentType: Self.mimeType(for: fileURL.pathExtension),
                        body: data
                    )
                }
            }
            return Self.httpResponse(status: "404 Not Found", contentType: "text/plain", body: Data("Not Found".utf8))
        }

        if method == "POST" && path == "/api/push-link" {
            return handlePushLink(body: body)
        }

        if method == "POST" && path == "/api/upload-file" {
            return await handleUploadFile(headers: headers, body: body)
        }

        return Self.httpResponse(status: "404 Not Found", contentType: "text/plain; charset=utf-8", body: Data("Not Found".utf8))
    }

    private func handlePushLink(body: Data) -> Data {
        guard let obj = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let text = obj["text"] as? String,
              let url = LinkSanitizer.extractURL(from: text) else {
            let err = #"{"ok":false,"error":"未检测到有效链接"}"#
            return Self.httpResponse(status: "400 Bad Request", contentType: "application/json; charset=utf-8", body: Data(err.utf8))
        }
        guard let ctx = modelContext else {
            let err = #"{"ok":false,"error":"手机端数据库未就绪"}"#
            return Self.httpResponse(status: "500 Internal Server Error", contentType: "application/json; charset=utf-8", body: Data(err.utf8))
        }

        ContentImportManager.shared.startSilentImport(rawText: text, folderID: nil, modelContext: ctx)
        pcPushedLinks.insert(url.absoluteString, at: 0)
        statusText = "已收到电脑推送的链接，手机后台静默采集中"

        let respObj: [String: Any] = ["ok": true, "url": url.absoluteString]
        let respData = (try? JSONSerialization.data(withJSONObject: respObj)) ?? Data(#"{"ok":true}"#.utf8)
        return Self.httpResponse(status: "200 OK", contentType: "application/json; charset=utf-8", body: respData)
    }

    private func handleUploadFile(headers: [String: String], body: Data) async -> Data {
        guard !body.isEmpty else {
            let err = #"{"ok":false,"error":"上传文件为空"}"#
            return Self.httpResponse(status: "400 Bad Request", contentType: "application/json; charset=utf-8", body: Data(err.utf8))
        }
        guard let ctx = modelContext else {
            let err = #"{"ok":false,"error":"手机端数据库未就绪"}"#
            return Self.httpResponse(status: "500 Internal Server Error", contentType: "application/json; charset=utf-8", body: Data(err.utf8))
        }

        let rawHeaderName = headers["x-filename"] ?? "upload.dat"
        let filename = rawHeaderName.removingPercentEncoding ?? rawHeaderName

        do {
            let summary = try await WiredTransferManager.shared.importUploadedData(
                data: body,
                filename: filename,
                modelContext: ctx
            )
            statusText = "已接收电脑上传文件：\(summary)"
            let respObj: [String: Any] = ["ok": true, "message": summary]
            let respData = (try? JSONSerialization.data(withJSONObject: respObj)) ?? Data(#"{"ok":true}"#.utf8)
            return Self.httpResponse(status: "200 OK", contentType: "application/json; charset=utf-8", body: respData)
        } catch {
            let respObj: [String: Any] = ["ok": false, "error": error.localizedDescription]
            let respData = (try? JSONSerialization.data(withJSONObject: respObj)) ?? Data(#"{"ok":false}"#.utf8)
            return Self.httpResponse(status: "400 Bad Request", contentType: "application/json; charset=utf-8", body: respData)
        }
    }

    private func buildItemsJSON() -> Data {
        guard let ctx = modelContext else { return Data(#"{"items":[]}"#.utf8) }
        let desc = FetchDescriptor<CollectedItem>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        let items = (try? ctx.fetch(desc)) ?? []

        let dtoList: [[String: Any]] = items.map { item in
            let mediaList: [[String: Any]] = item.mediaItems.map { m in
                var d: [String: Any] = ["kind": m.kind.rawValue]
                if let img = m.localImagePath, AppGroupConfig.resolveMediaURL(relativePath: img) != nil {
                    d["imageURL"] = "/media/\(img)"
                } else if let remoteImg = m.remoteImageURL {
                    d["imageURL"] = remoteImg
                }
                if let vid = m.localVideoPath, AppGroupConfig.resolveMediaURL(relativePath: vid) != nil {
                    d["videoURL"] = "/media/\(vid)"
                } else if let remoteVid = m.remoteVideoURL {
                    d["videoURL"] = remoteVid
                }
                return d
            }

            let coverURL: String
            if let cover = item.coverLocalPath, AppGroupConfig.resolveMediaURL(relativePath: cover) != nil {
                coverURL = "/media/\(cover)"
            } else {
                coverURL = item.coverRemoteURL ?? ""
            }

            let chatArr: [[String: Any]] = item.aiMessages.map { msg in
                [
                    "role": msg.role.rawValue,
                    "content": msg.content,
                    "time": msg.createdAt.formatted(date: .omitted, time: .shortened)
                ]
            }

            let highlightsArr: [[String: Any]] = item.highlights.map { hl in
                ["quote": hl.quote, "note": hl.note]
            }

            return [
                "id": item.id.uuidString,
                "platform": item.platform.displayName,
                "title": item.title,
                "body": item.bodyText,
                "author": item.authorName,
                "sourceURL": item.canonicalURL.isEmpty ? item.sourceURL : item.canonicalURL,
                "coverURL": coverURL,
                "hashtags": item.hashtags,
                "personalNote": item.personalNote,
                "highlights": highlightsArr,
                "aiMessages": chatArr,
                "media": mediaList,
                "createdAt": item.createdAt.formatted(date: .abbreviated, time: .shortened)
            ]
        }

        let payload: [String: Any] = [
            "highlightedID": highlightedItemID?.uuidString ?? "",
            "items": dtoList
        ]
        return (try? JSONSerialization.data(withJSONObject: payload)) ?? Data(#"{"items":[]}"#.utf8)
    }

    private func buildFullBackupJSON() -> Data {
        guard let ctx = modelContext else { return Data("{}".utf8) }
        let items = (try? ctx.fetch(FetchDescriptor<CollectedItem>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))) ?? []
        let folders = (try? ctx.fetch(FetchDescriptor<CollectionFolder>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []

        let folderBackups = folders.map {
            RecallBackupDocument.FolderBackup(
                id: $0.id,
                name: $0.name,
                iconName: $0.iconName,
                colorHex: $0.colorHex,
                sortOrder: $0.sortOrder
            )
        }
        let itemBackups = items.map {
            RecallBackupDocument.ItemBackup(
                id: $0.id,
                sourceURL: $0.sourceURL,
                canonicalURL: $0.canonicalURL,
                platformRaw: $0.platformRaw,
                externalID: $0.externalID,
                title: $0.title,
                bodyText: $0.bodyText,
                authorName: $0.authorName,
                authorHandle: $0.authorHandle,
                coverRemoteURL: $0.coverRemoteURL,
                coverWidth: $0.coverWidth,
                coverHeight: $0.coverHeight,
                bgmTitle: $0.bgmTitle,
                bgmAuthor: $0.bgmAuthor,
                bgmRemoteURL: $0.bgmRemoteURL,
                folderID: $0.folderID,
                personalNote: $0.personalNote,
                isPinned: $0.isPinned,
                extractionSource: $0.extractionSource,
                createdAt: $0.createdAt,
                publishedAt: $0.publishedAt,
                mediaItems: $0.mediaItems,
                hashtags: $0.hashtags,
                highlights: $0.highlights,
                quotedPost: $0.quotedPost,
                aiMessages: $0.aiMessages
            )
        }
        let doc = RecallBackupDocument(exportedAt: Date(), folders: folderBackups, items: itemBackups)
        return (try? JSONEncoder().encode(doc)) ?? Data("{}".utf8)
    }

    private func buildMarkdown(for id: UUID) -> (filename: String, markdown: String)? {
        guard let ctx = modelContext else { return nil }
        let desc = FetchDescriptor<CollectedItem>()
        guard let item = ((try? ctx.fetch(desc)) ?? []).first(where: { $0.id == id }) else { return nil }
        return WiredTransferManager.buildObsidianMarkdown(for: item)
    }

    private nonisolated static func httpResponse(
        status: String,
        contentType: String,
        extraHeaders: [String: String] = [:],
        body: Data
    ) -> Data {
        var headerLines = [
            "HTTP/1.1 \(status)",
            "Content-Type: \(contentType)",
            "Content-Length: \(body.count)",
            "Access-Control-Allow-Origin: *",
            "Access-Control-Allow-Methods: GET, POST, OPTIONS",
            "Access-Control-Allow-Headers: Content-Type, X-Filename",
            "Connection: close"
        ]
        for (k, v) in extraHeaders {
            headerLines.append("\(k): \(v)")
        }
        var out = Data((headerLines.joined(separator: "\r\n") + "\r\n\r\n").utf8)
        out.append(body)
        return out
    }

    private nonisolated static func mimeType(for ext: String) -> String {
        switch ext.lowercased() {
        case "jpg", "jpeg": return "image/jpeg"
        case "webp": return "image/webp"
        case "png": return "image/png"
        case "gif": return "image/gif"
        case "heic": return "image/heic"
        case "mp4", "mov", "m4v": return "video/mp4"
        case "mp3": return "audio/mpeg"
        default: return "application/octet-stream"
        }
    }

    private nonisolated static func isLocalNetworkDeniedError(_ error: NWError) -> Bool {
        switch error {
        case .dns(let code):
            let val = Int32(code)
            return val == -65570 || val == -65555
        case .posix(let code):
            return code == .EACCES || code == .EPERM
        default:
            return error.localizedDescription.lowercased().contains("policy")
        }
    }

    private nonisolated static func detectEndpoints(port: UInt16) -> [LANEndpoint] {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        var candidates: [(priority: Int, endpoint: LANEndpoint)] = []
        var seenURLs = Set<String>()

        if getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr {
            defer { freeifaddrs(ifaddr) }
            for ptr in sequence(first: firstAddr, next: { $0.pointee.ifa_next }) {
                let interface = ptr.pointee
                guard let sa = interface.ifa_addr else { continue }
                guard sa.pointee.sa_family == UInt8(AF_INET) else { continue }
                let flags = Int32(interface.ifa_flags)
                guard (flags & IFF_UP) != 0, (flags & IFF_LOOPBACK) == 0 else { continue }

                let name = String(cString: interface.ifa_name)
                if name.hasPrefix("pdp_ip")
                    || name.hasPrefix("utun")
                    || name.hasPrefix("ipsec")
                    || name.hasPrefix("llw")
                    || name.hasPrefix("awdl")
                    || name.hasPrefix("anpi") {
                    continue
                }

                var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                getnameinfo(
                    sa,
                    socklen_t(sa.pointee.sa_len),
                    &hostname,
                    socklen_t(hostname.count),
                    nil,
                    0,
                    NI_NUMERICHOST
                )
                let ip = String(cString: hostname)
                if ip.isEmpty
                    || ip.hasPrefix("169.254.")
                    || ip.hasPrefix("198.18.")
                    || ip.hasPrefix("198.19.") {
                    continue
                }

                let url = "http://\(ip):\(port)"
                guard seenURLs.insert(url).inserted else { continue }

                let label: String
                let priority: Int
                if name == "en0" {
                    label = "Wi-Fi"
                    priority = 0
                } else if name == "bridge100" {
                    label = "个人热点"
                    priority = 1
                } else if name.hasPrefix("en") {
                    label = "有线网卡 (\(name))"
                    priority = 2
                } else {
                    label = "局域网 (\(name))"
                    priority = 3
                }

                candidates.append((priority, LANEndpoint(id: name, label: label, url: url)))
            }
        }

        candidates.sort { $0.priority < $1.priority }
        var result = candidates.map(\.endpoint)
        result.append(LANEndpoint(
            id: "usb-tunnel",
            label: "USB 线直连（本机隧道）",
            url: "http://127.0.0.1:\(port)"
        ))
        return result
    }

    private static func makeQRCode(for string: String) -> UIImage? {
        let context = CIContext()
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        guard let cg = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cg)
    }

    private nonisolated static let webUIHTML = """
    <!doctype html>
    <html lang="zh-CN">
    <head>
      <meta charset="utf-8" />
      <meta name="viewport" content="width=device-width,initial-scale=1" />
      <title>recall · 电脑端互传工作台</title>
      <style>
        :root {
          --bg: #f3f7fa;
          --card: rgba(255,255,255,0.88);
          --text: #111827;
          --muted: #6b7280;
          --accent: #0891b2;
          --border: rgba(15,23,42,0.08);
        }
        @media (prefers-color-scheme: dark) {
          :root {
            --bg: #0b1219;
            --card: rgba(22,32,44,0.88);
            --text: #f3f4f6;
            --muted: #9ca3af;
            --accent: #22d3ee;
            --border: rgba(255,255,255,0.1);
          }
        }
        * { box-sizing: border-box; }
        body {
          margin: 0; font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif;
          background: radial-gradient(circle at top, rgba(34,211,238,0.18), transparent 42%), var(--bg);
          color: var(--text); padding: 20px;
        }
        .wrap { max-width: 980px; margin: 0 auto; }
        header { display: flex; flex-wrap: wrap; align-items: center; justify-content: space-between; gap: 12px; margin-bottom: 18px; }
        h1 { margin: 0; font-size: 24px; letter-spacing: 0.4px; }
        .sub { color: var(--muted); font-size: 13px; }
        .panel {
          background: var(--card); border: 1px solid var(--border); border-radius: 18px;
          padding: 16px; margin-bottom: 16px; backdrop-filter: blur(14px);
        }
        .row { display: flex; gap: 10px; flex-wrap: wrap; align-items: center; }
        input[type="text"] {
          flex: 1; min-width: 220px; padding: 10px 14px; border-radius: 999px;
          border: 1px solid var(--border); background: transparent; color: var(--text); font-size: 14px; outline: none;
        }
        button, .btn {
          border: none; border-radius: 999px; padding: 9px 16px; font-size: 13px; font-weight: 600;
          cursor: pointer; text-decoration: none; display: inline-flex; align-items: center; gap: 6px;
        }
        .btn-primary { background: var(--accent); color: #fff; }
        .btn-ghost { background: rgba(125,125,125,0.12); color: var(--text); }
        .dropzone {
          border: 1.5px dashed rgba(8,145,178,0.45); border-radius: 14px; padding: 14px;
          text-align: center; cursor: pointer; font-size: 13px; color: var(--muted);
          transition: background 0.15s ease;
        }
        .dropzone.dragover { background: rgba(8,145,178,0.1); color: var(--text); }
        .chips { display: flex; gap: 8px; flex-wrap: wrap; margin-top: 10px; }
        .chip { padding: 5px 12px; border-radius: 999px; font-size: 12px; background: rgba(125,125,125,0.12); color: var(--text); border: none; cursor: pointer; }
        .chip.active { background: var(--accent); color: #fff; }
        .grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(290px, 1fr)); gap: 14px; }
        .card {
          background: var(--card); border: 1px solid var(--border); border-radius: 18px;
          overflow: hidden; display: flex; flex-direction: column;
        }
        .card.pinned { border: 2px solid var(--accent); }
        .cover { width: 100%; max-height: 240px; object-fit: cover; background: rgba(0,0,0,0.08); }
        .card-body { padding: 14px; display: flex; flex-direction: column; gap: 8px; flex: 1; }
        .meta { display: flex; justify-content: space-between; font-size: 12px; color: var(--muted); }
        .badge { background: rgba(8,145,178,0.14); color: var(--accent); padding: 2px 8px; border-radius: 999px; font-weight: 600; }
        .title { font-weight: 700; font-size: 15px; line-height: 1.35; }
        .excerpt { font-size: 13px; color: var(--muted); white-space: pre-wrap; max-height: 120px; overflow: auto; line-height: 1.5; }
        .tags { display: flex; gap: 6px; flex-wrap: wrap; font-size: 12px; color: var(--accent); }
        .media-thumbs { display: flex; gap: 6px; flex-wrap: wrap; }
        .media-thumbs a img, .media-thumbs a video { width: 64px; height: 64px; object-fit: cover; border-radius: 8px; border: 1px solid var(--border); }
        .actions { display: flex; gap: 8px; flex-wrap: wrap; margin-top: auto; padding-top: 6px; }
        #pushStatus, #uploadStatus { font-size: 12px; color: var(--accent); margin-top: 8px; min-height: 16px; }
      </style>
    </head>
    <body>
      <div class="wrap">
        <header>
          <div>
            <h1>recall · 电脑互传工作台</h1>
            <div class="sub">手机 ↔ 电脑直接互传收藏、原图视频、Obsidian Markdown 与文件导入</div>
          </div>
          <div class="row">
            <a class="btn btn-ghost" href="/api/export-backup" download>下载整库 JSON 备份</a>
            <button class="btn-ghost" onclick="loadItems()">刷新列表</button>
          </div>
        </header>

        <div class="panel">
          <div style="font-weight:600;font-size:14px;margin-bottom:8px;">从电脑发送链接到手机 recall</div>
          <div class="row">
            <input id="pushInput" type="text" placeholder="粘贴抖音 / 小红书 / X / B站 / GitHub / 酷安 / 小黑盒链接..." />
            <button class="btn-primary" onclick="pushLink()">发送到手机</button>
          </div>
          <div id="pushStatus"></div>
        </div>

        <div class="panel">
          <div style="font-weight:600;font-size:14px;margin-bottom:8px;">从电脑上传文件导入手机（.recallpkg / .json / .txt / .md / 图片 / 视频）</div>
          <div id="dropzone" class="dropzone" onclick="document.getElementById('fileUploadInput').click()">
            点击选择文件或直接拖拽到此区域上传到手机收藏夹
            <input id="fileUploadInput" type="file" multiple style="display:none" onchange="uploadFiles(this.files)" />
          </div>
          <div id="uploadStatus"></div>
        </div>

        <div class="panel">
          <div class="row">
            <input id="searchInput" type="text" placeholder="搜索手机里的收藏正文、作者或标签..." oninput="renderItems()" />
          </div>
          <div class="chips" id="platformChips"></div>
        </div>

        <div class="grid" id="grid"></div>
      </div>

      <script>
        let state = { highlightedID: '', items: [], platform: '全部' };

        const dz = document.getElementById('dropzone');
        dz.addEventListener('dragover', e => { e.preventDefault(); dz.classList.add('dragover'); });
        dz.addEventListener('dragleave', () => dz.classList.remove('dragover'));
        dz.addEventListener('drop', e => {
          e.preventDefault();
          dz.classList.remove('dragover');
          if (e.dataTransfer?.files?.length) uploadFiles(e.dataTransfer.files);
        });

        async function uploadFiles(fileList) {
          const files = Array.from(fileList || []);
          if (!files.length) return;
          const status = document.getElementById('uploadStatus');
          for (let i = 0; i < files.length; i++) {
            const f = files[i];
            status.textContent = `正在上传 (${i + 1}/${files.length})：${f.name}...`;
            try {
              const res = await fetch('/api/upload-file', {
                method: 'POST',
                headers: { 'X-Filename': encodeURIComponent(f.name) },
                body: f
              });
              const data = await res.json();
              status.textContent = data.ok ? `成功：${data.message}` : `失败：${data.error}`;
            } catch (e) {
              status.textContent = '上传出错：' + e.message;
            }
          }
          setTimeout(loadItems, 1200);
        }

        async function loadItems() {
          const res = await fetch('/api/items');
          const data = await res.json();
          state.highlightedID = data.highlightedID || '';
          state.items = data.items || [];
          renderChips();
          renderItems();
        }

        async function pushLink() {
          const input = document.getElementById('pushInput');
          const status = document.getElementById('pushStatus');
          const text = input.value.trim();
          if (!text) return;
          status.textContent = '正在推送到手机...';
          try {
            const res = await fetch('/api/push-link', {
              method: 'POST',
              headers: { 'Content-Type': 'application/json' },
              body: JSON.stringify({ text })
            });
            const data = await res.json();
            if (data.ok) {
              status.textContent = '已发送到手机静默提取：' + data.url;
              input.value = '';
              setTimeout(loadItems, 2500);
            } else {
              status.textContent = data.error || '发送失败';
            }
          } catch (e) {
            status.textContent = '网络错误：' + e.message;
          }
        }

        function renderChips() {
          const platforms = ['全部', ...new Set(state.items.map(i => i.platform))];
          const el = document.getElementById('platformChips');
          el.innerHTML = platforms.map(p =>
            `<button class="chip ${state.platform === p ? 'active' : ''}" onclick="setPlatform('${p}')">${p}</button>`
          ).join('');
        }

        function setPlatform(p) {
          state.platform = p;
          renderChips();
          renderItems();
        }

        function escapeHtml(s) {
          return (s || '').replace(/[&<>"]/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]));
        }

        async function copyMd(id, btn) {
          const res = await fetch('/api/item/' + id + '/markdown');
          const txt = await res.text();
          await navigator.clipboard.writeText(txt);
          const old = btn.textContent;
          btn.textContent = '已复制';
          setTimeout(() => btn.textContent = old, 1500);
        }

        function renderItems() {
          const q = document.getElementById('searchInput').value.trim().toLowerCase();
          let list = state.items.filter(it => {
            if (state.platform !== '全部' && it.platform !== state.platform) return false;
            if (!q) return true;
            return (it.title + '\\n' + it.body + '\\n' + it.author + '\\n' + (it.hashtags || []).join(' ')).toLowerCase().includes(q);
          });
          if (state.highlightedID) {
            list.sort((a, b) => (b.id === state.highlightedID ? 1 : 0) - (a.id === state.highlightedID ? 1 : 0));
          }
          const grid = document.getElementById('grid');
          if (!list.length) {
            grid.innerHTML = '<div class="panel">暂无匹配的收藏内容</div>';
            return;
          }
          grid.innerHTML = list.map(it => {
            const isPinned = it.id === state.highlightedID;
            const mediaHtml = (it.media || []).map((m, idx) => {
              const target = m.videoURL || m.imageURL;
              if (!target) return '';
              if (m.imageURL) {
                return `<a href="${target}" target="_blank" download title="点击查看或下载原文件"><img src="${m.imageURL}" loading="lazy"/></a>`;
              }
              return `<a href="${target}" target="_blank" download class="btn btn-ghost">媒体${idx + 1}</a>`;
            }).join('');
            return `
              <div class="card ${isPinned ? 'pinned' : ''}">
                ${it.coverURL ? `<img class="cover" src="${it.coverURL}" loading="lazy"/>` : ''}
                <div class="card-body">
                  <div class="meta">
                    <span class="badge">${escapeHtml(it.platform)}${isPinned ? ' · 手机正在发送' : ''}</span>
                    <span>${escapeHtml(it.author)} · ${escapeHtml(it.createdAt)}</span>
                  </div>
                  <div class="title">${escapeHtml(it.title)}</div>
                  <div class="excerpt">${escapeHtml(it.body)}</div>
                  ${it.hashtags?.length ? `<div class="tags">${it.hashtags.map(t => '#' + escapeHtml(t)).join(' ')}</div>` : ''}
                  ${mediaHtml ? `<div class="media-thumbs">${mediaHtml}</div>` : ''}
                  <div class="actions">
                    <a class="btn btn-primary" href="/api/item/${it.id}/markdown" download>下载 Obsidian .md</a>
                    <button class="btn btn-ghost" onclick="copyMd('${it.id}', this)">复制 Markdown</button>
                    <a class="btn btn-ghost" href="${escapeHtml(it.sourceURL)}" target="_blank">原链</a>
                  </div>
                </div>
              </div>
            `;
          }).join('');
        }

        loadItems();
      </script>
    </body>
    </html>
    """
}
