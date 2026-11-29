import Foundation
import WebKit
import UIKit

final class XiaohongshuExtractor {
    private let session: URLSession

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 18
        config.timeoutIntervalForResource = 30
        config.httpCookieStorage = HTTPCookieStorage.shared
        self.session = URLSession(configuration: config)
    }

    func extract(from inputURL: URL) async throws -> ExtractedPost {
        // Stage 1: Follow xhslink.com redirect & fetch SSR HTML
        var req = URLRequest(url: inputURL)
        req.setValue(DouyinParserHelper.mobileSafariUA, forHTTPHeaderField: "User-Agent")
        req.setValue("zh-CN,zh;q=0.9", forHTTPHeaderField: "Accept-Language")

        var canonicalURL = inputURL
        var html = ""
        if let (data, resp) = try? await session.data(for: req) {
            canonicalURL = resp.url ?? inputURL
            html = String(data: data, encoding: .utf8) ?? ""
        }

        let noteID = LinkSanitizer.extractXiaohongshuNoteID(from: canonicalURL) ?? ""

        // Stage 2: SSR `window.__INITIAL_STATE__`
        if !html.isEmpty,
           let stateDict = Self.extractInitialState(in: html),
           let post = Self.parseInitialState(
            stateDict,
            noteID: noteID,
            sourceURL: inputURL.absoluteString,
            canonicalURL: canonicalURL.absoluteString,
            sourceTag: "XHSSSR"
           ) {
            return post
        }

        // Stage 3: Window-attached WKWebView fallback (reads shared cookies & JS-rendered state)
        if let webPost = await XiaohongshuWebExtractor.shared.extract(
            url: canonicalURL,
            noteID: noteID,
            sourceURL: inputURL.absoluteString
        ) {
            return webPost
        }

        throw ExtractionError.emptyPayload("小红书页面触发了登录或滑块校验，请点击右上角「··· → 平台网页会话 → 小红书」登录一次后再试")
    }

    static func extractInitialState(in html: String) -> [String: Any]? {
        for marker in ["window.__INITIAL_STATE__=", "window.__INITIAL_STATE__ ="] {
            guard let markerRange = html.range(of: marker) else { continue }
            let tail = html[markerRange.upperBound...]
            guard let braceStart = tail.firstIndex(of: "{") else { continue }

            var depth = 0
            var inString = false
            var isEscaped = false
            var idx = braceStart

            while idx < html.endIndex {
                let ch = html[idx]
                if isEscaped {
                    isEscaped = false
                } else if ch == "\\" && inString {
                    isEscaped = true
                } else if ch == "\"" {
                    inString.toggle()
                } else if !inString {
                    if ch == "{" { depth += 1 }
                    else if ch == "}" {
                        depth -= 1
                        if depth == 0 {
                            var jsonSlice = String(html[braceStart...idx])
                            // XHS SSR embeds JS `undefined` values which break strict JSONSerialization
                            jsonSlice = jsonSlice.replacingOccurrences(of: #":\s*undefined\b"#, with: ":null", options: .regularExpression)
                            jsonSlice = jsonSlice.replacingOccurrences(of: #",\s*undefined\b"#, with: ",null", options: .regularExpression)
                            jsonSlice = jsonSlice.replacingOccurrences(of: #"\[\s*undefined\b"#, with: "[null", options: .regularExpression)
                            if let data = jsonSlice.data(using: .utf8),
                               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                                return obj
                            }
                            break
                        }
                    }
                }
                idx = html.index(after: idx)
            }
        }
        return nil
    }

    static func parseInitialState(
        _ state: [String: Any],
        noteID: String,
        sourceURL: String,
        canonicalURL: String,
        sourceTag: String
    ) -> ExtractedPost? {
        guard let note = findNoteDictionary(in: state, preferredID: noteID) else { return nil }

        let rawTitle = (note["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let rawDesc = (note["desc"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        var hashtags: [String] = []
        var seen = Set<String>()
        if let tagList = note["tagList"] as? [[String: Any]] {
            for t in tagList {
                if let name = t["name"] as? String, !name.isEmpty {
                    let lower = name.lowercased()
                    if seen.insert(lower).inserted { hashtags.append(name) }
                }
            }
        }
        for t in LinkSanitizer.extractHashtags(from: rawDesc) {
            let lower = t.lowercased()
            if seen.insert(lower).inserted { hashtags.append(t) }
        }

        let user = note["user"] as? [String: Any] ?? [:]
        let authorName = (user["nickname"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "小红书用户"
        let avatarURL = normalizeHTTPS((user["avatar"] as? String) ?? (user["image"] as? String))

        var publishedAt: Date?
        if let ts = note["time"] as? TimeInterval, ts > 1_000_000_000 {
            publishedAt = Date(timeIntervalSince1970: ts > 10_000_000_000 ? ts / 1000.0 : ts)
        } else if let tsInt = note["time"] as? Int, tsInt > 1_000_000_000 {
            let d = Double(tsInt)
            publishedAt = Date(timeIntervalSince1970: d > 10_000_000_000 ? d / 1000.0 : d)
        }

        let noteType = (note["type"] as? String)?.lowercased() ?? "normal"
        var mediaItems: [MediaAsset] = []
        var coverURL: String?
        var coverW: Int?
        var coverH: Int?

        if let imageList = note["imageList"] as? [[String: Any]], !imageList.isEmpty {
            for img in imageList {
                let w = img["width"] as? Int
                let h = img["height"] as? Int
                let stillURL = pickXHSImageURL(from: img)
                let isLive = (img["livePhoto"] as? Bool) == true
                let liveStreamURL = isLive ? pickXHSStreamURL(from: img["stream"] as? [String: Any]) : nil

                if isLive, let liveStreamURL {
                    mediaItems.append(MediaAsset(
                        kind: .livePhoto,
                        remoteImageURL: stillURL,
                        remoteVideoURL: liveStreamURL,
                        width: w,
                        height: h
                    ))
                } else if let stillURL {
                    mediaItems.append(MediaAsset(
                        kind: .staticImage,
                        remoteImageURL: stillURL,
                        width: w,
                        height: h,
                        isLikelyLiveMissingMotion: isLive && liveStreamURL == nil
                    ))
                }

                if coverURL == nil {
                    coverURL = stillURL
                    coverW = w
                    coverH = h
                }
            }
        }

        // Handle short video notes (<= 180s) vs long videos
        if noteType == "video", let videoDict = note["video"] as? [String: Any] {
            let mediaDict = videoDict["media"] as? [String: Any] ?? videoDict
            let streamDict = mediaDict["stream"] as? [String: Any]
            let videoURL = pickXHSStreamURL(from: streamDict)
            let capa = videoDict["capa"] as? [String: Any]
            let durRaw = (capa?["duration"] as? Double) ?? (videoDict["duration"] as? Double) ?? 0
            let durSec = durRaw > 1000 ? durRaw / 1000.0 : durRaw

            if let videoURL, durSec <= 180 {
                mediaItems = [MediaAsset(
                    kind: .video,
                    remoteImageURL: coverURL,
                    remoteVideoURL: videoURL,
                    width: coverW,
                    height: coverH,
                    duration: durSec > 0 ? durSec : nil
                )]
            }
        }

        guard !rawTitle.isEmpty || !rawDesc.isEmpty || !mediaItems.isEmpty else { return nil }

        let bodyCombined: String
        if !rawTitle.isEmpty && !rawDesc.isEmpty && !rawDesc.hasPrefix(rawTitle) {
            bodyCombined = "\(rawTitle)\n\n\(rawDesc)"
        } else {
            bodyCombined = !rawDesc.isEmpty ? rawDesc : rawTitle
        }

        let resolvedID = (note["noteId"] as? String) ?? (note["id"] as? String) ?? noteID

        return ExtractedPost(
            platform: .xiaohongshu,
            sourceURL: sourceURL,
            canonicalURL: canonicalURL,
            externalID: resolvedID,
            title: rawTitle.isEmpty ? String(bodyCombined.prefix(60)) : rawTitle,
            bodyText: bodyCombined,
            hashtags: hashtags,
            authorName: authorName,
            authorHandle: "",
            authorAvatarURL: avatarURL,
            publishedAt: publishedAt,
            coverURL: coverURL,
            coverWidth: coverW ?? 3,
            coverHeight: coverH ?? 4,
            mediaItems: mediaItems,
            bgmTitle: nil,
            bgmAuthor: nil,
            bgmURL: nil,
            quotedPost: nil,
            likeCount: nil,
            collectCount: nil,
            commentCount: nil,
            extractionSource: sourceTag
        )
    }

    private static func findNoteDictionary(in state: [String: Any], preferredID: String) -> [String: Any]? {
        if let noteSection = state["note"] as? [String: Any],
           let detailMap = noteSection["noteDetailMap"] as? [String: Any] {
            if !preferredID.isEmpty,
               let entry = detailMap[preferredID] as? [String: Any],
               let n = entry["note"] as? [String: Any],
               n["imageList"] != nil || n["desc"] != nil {
                return n
            }
            for value in detailMap.values {
                if let entry = value as? [String: Any],
                   let n = entry["note"] as? [String: Any],
                   n["imageList"] != nil || n["desc"] != nil || n["title"] != nil {
                    return n
                }
            }
        }
        return nil
    }

    private static func pickXHSImageURL(from img: [String: Any]) -> String? {
        if let infoList = img["infoList"] as? [[String: Any]] {
            if let dft = infoList.first(where: { ($0["imageScene"] as? String) == "WB_DFT" }),
               let u = normalizeHTTPS(dft["url"] as? String) {
                return u
            }
            for item in infoList {
                if let u = normalizeHTTPS(item["url"] as? String) { return u }
            }
        }
        return normalizeHTTPS((img["urlDefault"] as? String) ?? (img["url"] as? String) ?? (img["urlPre"] as? String))
    }

    private static func pickXHSStreamURL(from stream: [String: Any]?) -> String? {
        guard let stream else { return nil }
        for key in ["h264", "h265", "av1"] {
            if let arr = stream[key] as? [[String: Any]], let first = arr.first {
                if let master = normalizeHTTPS(first["masterUrl"] as? String) { return master }
                if let backups = first["backupUrls"] as? [String], let b0 = normalizeHTTPS(backups.first) { return b0 }
            }
        }
        return nil
    }

    private static func normalizeHTTPS(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty else { return nil }
        if raw.hasPrefix("//") { return "https:" + raw }
        if raw.hasPrefix("http://") { return "https://" + raw.dropFirst("http://".count) }
        return raw.hasPrefix("https://") ? raw : nil
    }
}

@MainActor
private final class XiaohongshuWebExtractor: NSObject, WKNavigationDelegate {
    static let shared = XiaohongshuWebExtractor()

    private var webView: WKWebView?
    private var continuation: CheckedContinuation<ExtractedPost?, Never>?
    private var timeoutTask: Task<Void, Never>?
    private var pollTask: Task<Void, Never>?
    private var targetNoteID = ""
    private var sourceURLString = ""
    private var canonicalURLString = ""
    private var isCompleted = false

    private override init() { super.init() }

    func extract(url: URL, noteID: String, sourceURL: String, timeoutSeconds: Double = 14.0) async -> ExtractedPost? {
        finish(with: nil)

        return await withCheckedContinuation { cont in
            self.continuation = cont
            self.targetNoteID = noteID
            self.sourceURLString = sourceURL
            self.canonicalURLString = url.absoluteString
            self.isCompleted = false

            let config = WKWebViewConfiguration()
            config.websiteDataStore = .default()
            config.allowsInlineMediaPlayback = true

            let wv = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: config)
            wv.customUserAgent = DouyinParserHelper.mobileSafariUA
            wv.navigationDelegate = self
            wv.alpha = 0.01
            wv.isUserInteractionEnabled = false

            if let keyWindow = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .flatMap({ $0.windows })
                .first(where: { $0.isKeyWindow }) ?? UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .flatMap({ $0.windows })
                .first {
                keyWindow.insertSubview(wv, at: 0)
            }

            self.webView = wv

            var req = URLRequest(url: url, timeoutInterval: timeoutSeconds)
            req.setValue(DouyinParserHelper.mobileSafariUA, forHTTPHeaderField: "User-Agent")
            wv.load(req)

            self.timeoutTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(timeoutSeconds * 1_000_000_000))
                guard let self, !self.isCompleted else { return }
                await self.inspectOnceAndFinish()
            }
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            for _ in 0..<8 {
                try? await Task.sleep(nanoseconds: 650_000_000)
                guard let self, !self.isCompleted else { return }
                if let post = await self.inspectDOMOrState() {
                    self.finish(with: post)
                    return
                }
            }
            guard let self, !self.isCompleted else { return }
            await self.inspectOnceAndFinish()
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        Task { @MainActor in await self.inspectOnceAndFinish() }
    }

    private func inspectOnceAndFinish() async {
        guard !isCompleted else { return }
        let post = await inspectDOMOrState()
        finish(with: post)
    }

    private func inspectDOMOrState() async -> ExtractedPost? {
        guard let webView else { return nil }
        guard let raw = try? await webView.evaluateJavaScript(Self.inspectJS) as? String,
              let data = raw.data(using: .utf8),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        if let state = dict["state"] as? [String: Any],
           let parsed = XiaohongshuExtractor.parseInitialState(
            state,
            noteID: targetNoteID,
            sourceURL: sourceURLString,
            canonicalURL: canonicalURLString,
            sourceTag: "XHSWebState"
           ) {
            return parsed
        }

        let title = (dict["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let desc = (dict["desc"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let author = (dict["author"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "小红书用户"
        let imgs = (dict["images"] as? [String]) ?? []

        guard !desc.isEmpty || !imgs.isEmpty else { return nil }

        let assets = imgs.map { MediaAsset(kind: .staticImage, remoteImageURL: $0) }
        let body = (!title.isEmpty && !desc.isEmpty) ? "\(title)\n\n\(desc)" : (desc.isEmpty ? title : desc)

        return ExtractedPost(
            platform: .xiaohongshu,
            sourceURL: sourceURLString,
            canonicalURL: canonicalURLString,
            externalID: targetNoteID.isEmpty ? canonicalURLString : targetNoteID,
            title: title.isEmpty ? String(body.prefix(60)) : title,
            bodyText: body,
            hashtags: LinkSanitizer.extractHashtags(from: body),
            authorName: author,
            authorHandle: "",
            authorAvatarURL: nil,
            publishedAt: nil,
            coverURL: assets.first?.remoteImageURL,
            coverWidth: 3,
            coverHeight: 4,
            mediaItems: assets,
            bgmTitle: nil,
            bgmAuthor: nil,
            bgmURL: nil,
            quotedPost: nil,
            likeCount: nil,
            collectCount: nil,
            commentCount: nil,
            extractionSource: "XHSWebDOM"
        )
    }

    private func finish(with post: ExtractedPost?) {
        guard !isCompleted || continuation != nil else { return }
        isCompleted = true
        timeoutTask?.cancel()
        timeoutTask = nil
        pollTask?.cancel()
        pollTask = nil
        if let wv = webView {
            wv.stopLoading()
            wv.navigationDelegate = nil
            wv.removeFromSuperview()
            self.webView = nil
        }
        let cont = continuation
        continuation = nil
        cont?.resume(returning: post)
    }

    private static let inspectJS = """
    (function() {
      var titleEl = document.querySelector('#detail-title, .title, [class*="note-title"]');
      var descEl = document.querySelector('#detail-desc, .note-content, .desc');
      var authorEl = document.querySelector('.username, [class*="author-name"], .name');
      var imgs = [];
      document.querySelectorAll('.swiper-slide img, .note-slider-img, [class*="media-container"] img').forEach(function(img) {
        var s = img.currentSrc || img.src || '';
        if (s && s.startsWith('http') && imgs.indexOf(s) === -1) imgs.push(s);
      });
      var safeState = null;
      try {
        if (window.__INITIAL_STATE__) {
          safeState = JSON.parse(JSON.stringify(window.__INITIAL_STATE__));
        }
      } catch (e) {}
      return JSON.stringify({
        state: safeState,
        title: titleEl ? (titleEl.innerText || '') : '',
        desc: descEl ? (descEl.innerText || '') : '',
        author: authorEl ? (authorEl.innerText || '') : '',
        images: imgs
      });
    })();
    """
}
