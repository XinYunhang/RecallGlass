import Foundation
import UIKit

enum AIError: LocalizedError {
    case notConfigured
    case invalidEndpoint
    case httpError(Int, String)
    case emptyResponse

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "请先在「设置与备份」中填写 API Key 和模型配置"
        case .invalidEndpoint:
            return "API Base URL 格式无效"
        case .httpError(let code, let detail):
            return "请求失败（HTTP \(code)）：\(detail)"
        case .emptyResponse:
            return "模型未返回有效文本内容"
        }
    }
}

final class AIService {
    static let shared = AIService()

    private let session: URLSession

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 45
        config.timeoutIntervalForResource = 180
        self.session = URLSession(configuration: config)
    }

    @MainActor
    func buildEndpointURL() throws -> URL {
        var raw = AIConfigStore.shared.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while raw.hasSuffix("/") { raw.removeLast() }
        if !raw.hasSuffix("/chat/completions") {
            raw += "/chat/completions"
        }
        guard let url = URL(string: raw), url.scheme?.hasPrefix("http") == true else {
            throw AIError.invalidEndpoint
        }
        return url
    }

    @MainActor
    func buildSystemPrompt(for item: CollectedItem) -> String {
        var lines: [String] = [
            "你是用户私人收藏夹应用 recall 的 AI 阅读与总结助手。请结合以下已收藏资源的内容，用清晰、简洁的中文回答用户问题或进行要点总结。",
            "",
            "【资源信息】",
            "- 来源平台：\(item.platform.displayName)",
            "- 作者：\(item.authorName)\(item.authorHandle.isEmpty ? "" : " (@\(item.authorHandle))")",
            "- 原链：\(item.canonicalURL.isEmpty ? item.sourceURL : item.canonicalURL)"
        ]
        if !item.title.isEmpty {
            lines.append("- 标题：\(item.title)")
        }
        if !item.hashtags.isEmpty {
            lines.append("- 标签：\(item.hashtags.map { "#\($0)" }.joined(separator: " "))")
        }
        if !item.bodyText.isEmpty {
            lines.append("\n【正文内容】\n\(item.bodyText)")
        }
        if let quote = item.quotedPost, !quote.text.isEmpty {
            lines.append("\n【引用内容（\(quote.authorName)）】\n\(quote.text)")
        }
        if !item.personalNote.isEmpty {
            lines.append("\n【用户私人笔记】\n\(item.personalNote)")
        }
        if !item.highlights.isEmpty {
            let hlText = item.highlights.map { "- 「\($0.quote)」\($0.note.isEmpty ? "" : "（批注：\($0.note)）")" }.joined(separator: "\n")
            lines.append("\n【用户高亮摘录】\n\(hlText)")
        }
        if !item.mediaItems.isEmpty {
            let liveCount = item.mediaItems.filter { $0.kind == .livePhoto }.count
            let vidCount = item.mediaItems.filter { $0.kind == .video }.count
            let imgCount = item.mediaItems.filter { $0.kind == .staticImage }.count
            lines.append("\n【附带媒体】静态图 \(imgCount) 张、实况动态图 \(liveCount) 张、视频 \(vidCount) 个。")
        }
        return lines.joined(separator: "\n")
    }

    @MainActor
    func streamReply(
        for item: CollectedItem,
        history: [ChatMessage],
        onChunk: @MainActor @escaping (String) -> Void
    ) async throws -> String {
        let store = AIConfigStore.shared
        guard store.isConfigured else { throw AIError.notConfigured }

        let endpoint = try buildEndpointURL()
        let apiKey = store.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = store.modelName.trimmingCharacters(in: .whitespacesAndNewlines)
        let includeImages = store.includeImages
        let systemPrompt = buildSystemPrompt(for: item)

        var payloadMessages: [[String: Any]] = [
            ["role": "system", "content": systemPrompt]
        ]

        let imageParts: [[String: Any]] = includeImages ? encodeLocalImages(for: item, maxCount: 4) : []

        for (index, msg) in history.enumerated() {
            if index == 0, msg.role == .user, !imageParts.isEmpty {
                var parts: [[String: Any]] = [["type": "text", "text": msg.content]]
                parts.append(contentsOf: imageParts)
                payloadMessages.append(["role": "user", "content": parts])
            } else {
                payloadMessages.append([
                    "role": msg.role == .user ? "user" : "assistant",
                    "content": msg.content
                ])
            }
        }

        let bodyDict: [String: Any] = [
            "model": model,
            "messages": payloadMessages,
            "stream": true,
            "temperature": 0.5
        ]
        let bodyData = try JSONSerialization.data(withJSONObject: bodyDict)

        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("text/event-stream, application/json", forHTTPHeaderField: "Accept")
        req.httpBody = bodyData

        let (bytes, response) = try await session.bytes(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw AIError.emptyResponse
        }

        if !(200..<300).contains(http.statusCode) {
            var errData = Data()
            for try await b in bytes {
                errData.append(b)
                if errData.count > 2048 { break }
            }
            let errText = String(data: errData, encoding: .utf8) ?? "请求被拒绝"
            throw AIError.httpError(http.statusCode, errText)
        }

        let contentType = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
        var accumulated = ""

        if contentType.contains("application/json") && !contentType.contains("event-stream") {
            var jsonData = Data()
            for try await b in bytes { jsonData.append(b) }
            if let text = extractFullJSONText(from: jsonData) {
                accumulated = text
                await onChunk(accumulated)
            }
        } else {
            var nonSSEBuffer = Data()
            for try await line in bytes.lines {
                if Task.isCancelled { break }
                let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty { continue }

                if trimmed.hasPrefix("data:") {
                    let payloadStr = String(trimmed.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                    if payloadStr == "[DONE]" { break }
                    if let delta = extractSSEDelta(from: payloadStr) {
                        accumulated += delta
                        await onChunk(accumulated)
                    }
                } else if trimmed.hasPrefix("{") {
                    if let data = trimmed.data(using: .utf8) {
                        nonSSEBuffer.append(data)
                        if let full = extractFullJSONText(from: data) {
                            accumulated = full
                            await onChunk(accumulated)
                        }
                    }
                }
            }
            if accumulated.isEmpty && !nonSSEBuffer.isEmpty,
               let full = extractFullJSONText(from: nonSSEBuffer) {
                accumulated = full
                await onChunk(accumulated)
            }
        }

        let final = accumulated.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !final.isEmpty else { throw AIError.emptyResponse }
        return final
    }

    @MainActor
    func testConnection() async throws -> String {
        let store = AIConfigStore.shared
        guard store.isConfigured else { throw AIError.notConfigured }
        let endpoint = try buildEndpointURL()
        let apiKey = store.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = store.modelName.trimmingCharacters(in: .whitespacesAndNewlines)

        let bodyDict: [String: Any] = [
            "model": model,
            "messages": [["role": "user", "content": "hi"]],
            "max_tokens": 8,
            "stream": false
        ]
        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: bodyDict)

        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw AIError.emptyResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            let errText = String(data: data, encoding: .utf8) ?? "连接失败"
            throw AIError.httpError(http.statusCode, String(errText.prefix(200)))
        }
        return "连接成功（\(model)）"
    }

    private func extractSSEDelta(from jsonLine: String) -> String? {
        guard let data = jsonLine.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = root["choices"] as? [[String: Any]],
              let first = choices.first else {
            return nil
        }
        if let delta = first["delta"] as? [String: Any],
           let content = delta["content"] as? String {
            return content
        }
        if let message = first["message"] as? [String: Any],
           let content = message["content"] as? String {
            return content
        }
        return nil
    }

    private func extractFullJSONText(from data: Data) -> String? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = root["choices"] as? [[String: Any]],
              let first = choices.first,
              let message = first["message"] as? [String: Any],
              let content = message["content"] as? String else {
            return nil
        }
        return content
    }

    private func encodeLocalImages(for item: CollectedItem, maxCount: Int) -> [[String: Any]] {
        var result: [[String: Any]] = []
        for asset in item.mediaItems {
            guard result.count < maxCount else { break }
            guard let url = AppGroupConfig.resolveMediaURL(relativePath: asset.localImagePath),
                  let data = try? Data(contentsOf: url),
                  let image = UIImage(data: data),
                  let jpeg = resizeAndCompress(image: image, maxDimension: 768) else {
                continue
            }
            let b64 = jpeg.base64EncodedString()
            result.append([
                "type": "image_url",
                "image_url": ["url": "data:image/jpeg;base64,\(b64)"]
            ])
        }
        return result
    }

    private func resizeAndCompress(image: UIImage, maxDimension: CGFloat) -> Data? {
        let size = image.size
        guard size.width > 0 && size.height > 0 else { return nil }
        let scale = min(1.0, maxDimension / max(size.width, size.height))
        let targetSize = CGSize(width: size.width * scale, height: size.height * scale)

        let renderer = UIGraphicsImageRenderer(size: targetSize)
        let scaled = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
        return scaled.jpegData(compressionQuality: 0.72)
    }
}
