import Foundation
import WebKit
import UIKit

@MainActor
final class CommunityWebExtractor: NSObject {
    static let shared = CommunityWebExtractor()

    private var webView: WKWebView?
    private var continuation: CheckedContinuation<ExtractedPost?, Never>?
    private var timeoutTask: Task<Void, Never>?
    private var pollTask: Task<Void, Never>?
    private var capturedJSONPayloads: [[String: Any]] = []
    private var currentPlatform: SourcePlatform = .web
    private var currentURL: URL?
    private var currentSourceURL: String = ""
    private var isCompleted = false

    private override init() {
        super.init()
    }

    func extract(url: URL, platform: SourcePlatform, sourceURL: String, timeoutSeconds: Double = 16.0) async throws -> ExtractedPost {
        if let post = await runWebExtraction(url: url, platform: platform, sourceURL: sourceURL, timeoutSeconds: timeoutSeconds) {
            return post
        }

        if platform == .heybox {
            throw ExtractionError.emptyPayload("小黑盒页面未能加载完整内容，请点击右上角「··· → 平台网页会话 → 小黑盒」登录或过一次人机验证后再试")
        }

        let fallback = try await WebExtractor().extract(from: url)
        var adapted = fallback
        adapted.platform = platform
        if platform == .coolapk {
            adapted.externalID = LinkSanitizer.extractCoolapkFeedID(from: url) ?? fallback.externalID
        }
        return adapted
    }

    private func runWebExtraction(url: URL, platform: SourcePlatform, sourceURL: String, timeoutSeconds: Double) async -> ExtractedPost? {
        finish(with: nil)

        return await withCheckedContinuation { cont in
            self.continuation = cont
            self.capturedJSONPayloads = []
            self.currentPlatform = platform
            self.currentURL = url
            self.currentSourceURL = sourceURL
            self.isCompleted = false

            let config = WKWebViewConfiguration()
            config.websiteDataStore = .default()
            config.allowsInlineMediaPlayback = true

            let hookScript = WKUserScript(
                source: Self.interceptorJS,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: false
            )
            config.userContentController.addUserScript(hookScript)
            config.userContentController.add(self, name: "recallCommunity")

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

            var request = URLRequest(url: url, timeoutInterval: timeoutSeconds)
            request.setValue(DouyinParserHelper.mobileSafariUA, forHTTPHeaderField: "User-Agent")
            request.setValue("zh-CN,zh;q=0.9", forHTTPHeaderField: "Accept-Language")
            wv.load(request)

            self.timeoutTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(timeoutSeconds * 1_000_000_000))
                guard let self, !self.isCompleted else { return }
                await self.evaluateDOMAndFinish()
            }
        }
    }

    private func startDOMPollingAfterFinish() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            // Poll up to ~7.2s for Vite/React SPA bundles to render content or fire link/tree API
            for attempt in 0..<12 {
                try? await Task.sleep(nanoseconds: 600_000_000)
                guard let self, !self.isCompleted else { return }

                for payload in self.capturedJSONPayloads {
                    if let post = self.parseCapturedJSON(payload) {
                        self.finish(with: post)
                        return
                    }
                }

                if attempt >= 3, let post = await self.inspectRenderedDOM() {
                    self.finish(with: post)
                    return
                }
            }
            guard let self, !self.isCompleted else { return }
            await self.evaluateDOMAndFinish()
        }
    }

    private func inspectRenderedDOM() async -> ExtractedPost? {
        guard let webView, let url = currentURL else { return nil }
        guard let raw = try? await webView.evaluateJavaScript(Self.domExtractJS) as? String,
              let data = raw.data(using: .utf8),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return buildPostFromDOM(dict, url: url)
    }

    private func evaluateDOMAndFinish() async {
        guard !isCompleted else { return }

        for payload in capturedJSONPayloads {
            if let post = parseCapturedJSON(payload) {
                finish(with: post)
                return
            }
        }

        if let post = await inspectRenderedDOM() {
            finish(with: post)
            return
        }

        finish(with: nil)
    }

    private func parseCapturedJSON(_ root: [String: Any]) -> ExtractedPost? {
        guard let url = currentURL else { return nil }
        switch currentPlatform {
        case .heybox:
            return parseHeyboxJSON(root, url: url)
        case .coolapk:
            return parseCoolapkJSON(root, url: url)
        default:
            return nil
        }
    }

    private func parseHeyboxJSON(_ root: [String: Any], url: URL) -> ExtractedPost? {
        if let status = root["status"] as? String, status.lowercased() == "failed" {
            return nil
        }
        let result = root["result"] as? [String: Any] ?? root
        let link = (result["link"] as? [String: Any])
            ?? (result["post"] as? [String: Any])
            ?? (root["data"] as? [String: Any])
            ?? result

        // Guard against unrelated recommendation payloads
        guard link["linkid"] != nil || link["link_id"] != nil || link["title"] != nil || link["text"] != nil || link["content"] != nil else {
            return nil
        }

        let title = (link["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        var textBlocks: [String] = []
        var imageURLs: [String] = []
        var mediaAssets: [MediaAsset] = []

        func appendImage(_ raw: String?, width: Int? = nil, height: Int? = nil) {
            guard let norm = normalizeURL(raw) else { return }
            guard !imageURLs.contains(norm) else { return }
            imageURLs.append(norm)
            mediaAssets.append(MediaAsset(kind: .staticImage, remoteImageURL: norm, width: width, height: height))
        }

        // Mirror Heybox frontend `HH()` / `qH()` block unwrapper (up to 3 JSON nesting levels)
        let blocks = unwrapHeyboxBlocks(from: link["content"]) ?? unwrapHeyboxBlocks(from: link["text"])
        if let blocks, !blocks.isEmpty {
            for block in blocks {
                let bType = (block["type"] as? String)?.lowercased() ?? "text"
                switch bType {
                case "text", "html":
                    if let rawText = block["text"] as? String {
                        let cleaned = stripHTML(rawText).trimmingCharacters(in: .whitespacesAndNewlines)
                        if !cleaned.isEmpty { textBlocks.append(cleaned) }
                        for htmlImg in extractHTMLImages(from: rawText) {
                            appendImage(htmlImg)
                        }
                    }
                case "img", "image", "gif":
                    let imgCandidate = (block["original_url"] as? String)
                        ?? (block["url"] as? String)
                        ?? (block["src"] as? String)
                        ?? (block["img"] as? String)
                    let w = block["width"] as? Int
                    let h = block["height"] as? Int
                    appendImage(imgCandidate, width: w, height: h)
                case "video":
                    let vidCandidate = (block["video_url"] as? String)
                        ?? (block["url"] as? String)
                        ?? (block["src"] as? String)
                    let thumb = normalizeURL((block["cover"] as? String) ?? (block["thumb"] as? String) ?? (block["poster"] as? String))
                    if let vidURL = normalizeURL(vidCandidate) {
                        mediaAssets.append(MediaAsset(kind: .video, remoteImageURL: thumb, remoteVideoURL: vidURL))
                    }
                default:
                    if let t = block["text"] as? String {
                        let cleaned = stripHTML(t).trimmingCharacters(in: .whitespacesAndNewlines)
                        if !cleaned.isEmpty { textBlocks.append(cleaned) }
                    }
                    if let u = block["url"] as? String ?? block["img"] as? String {
                        appendImage(u)
                    }
                }
            }
        } else {
            if let rawText = link["text"] as? String, !rawText.isEmpty {
                let cleaned = stripHTML(rawText).trimmingCharacters(in: .whitespacesAndNewlines)
                if !cleaned.isEmpty { textBlocks.append(cleaned) }
                for htmlImg in extractHTMLImages(from: rawText) {
                    appendImage(htmlImg)
                }
            }
            if textBlocks.isEmpty, let desc = (link["description"] as? String) ?? (link["article_desc"] as? String) {
                let cleaned = stripHTML(desc).trimmingCharacters(in: .whitespacesAndNewlines)
                if !cleaned.isEmpty { textBlocks.append(cleaned) }
            }
        }

        // Top-level image / video arrays on `link`
        if let imgs = link["imgs"] as? [String] {
            for im in imgs { appendImage(im) }
        }
        if let thumbs = link["thumbs"] as? [String] ?? link["thumb_list"] as? [String] {
            for t in thumbs { appendImage(t) }
        }
        if let vidStr = normalizeURL(link["video_url"] as? String),
           !mediaAssets.contains(where: { $0.kind == .video }) {
            let thumb = normalizeURL((link["video_thumb"] as? String) ?? imageURLs.first)
            mediaAssets.insert(MediaAsset(kind: .video, remoteImageURL: thumb, remoteVideoURL: vidStr), at: 0)
        }

        let bodyText = textBlocks.joined(separator: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty || !bodyText.isEmpty || !mediaAssets.isEmpty else { return nil }

        let user = (link["user"] as? [String: Any])
            ?? (link["poster"] as? [String: Any])
            ?? (result["user"] as? [String: Any])
            ?? [:]
        let authorName = (user["username"] as? String) ?? (link["author_name"] as? String) ?? "小黑盒用户"
        let avatar = normalizeURL((user["avatar"] as? String) ?? (user["avartar"] as? String))

        var hashtags: [String] = []
        if let topics = link["topics"] as? [[String: Any]] {
            for t in topics {
                if let name = t["name"] as? String ?? t["topic_name"] as? String, !name.isEmpty {
                    hashtags.append(name)
                }
            }
        }
        if let tagName = link["link_tag"] as? String, !tagName.isEmpty, !hashtags.contains(tagName) {
            hashtags.append(tagName)
        }

        let extID = (link["linkid"] as? String)
            ?? (link["link_id"] as? String)
            ?? LinkSanitizer.extractHeyboxLinkID(from: url)
            ?? url.absoluteString

        return ExtractedPost(
            platform: .heybox,
            sourceURL: currentSourceURL,
            canonicalURL: url.absoluteString,
            externalID: extID,
            title: title.isEmpty ? "\(authorName) 的小黑盒帖子" : title,
            bodyText: bodyText.isEmpty ? title : bodyText,
            hashtags: hashtags,
            authorName: authorName,
            authorHandle: "",
            authorAvatarURL: avatar,
            publishedAt: nil,
            coverURL: mediaAssets.first?.remoteImageURL ?? imageURLs.first,
            coverWidth: mediaAssets.first?.width ?? 4,
            coverHeight: mediaAssets.first?.height ?? 3,
            mediaItems: mediaAssets,
            bgmTitle: nil,
            bgmAuthor: nil,
            bgmURL: nil,
            quotedPost: nil,
            likeCount: link["up_num"] as? Int ?? link["like_count"] as? Int ?? link["up"] as? Int,
            collectCount: link["favour_count"] as? Int,
            commentCount: link["comment_num"] as? Int,
            extractionSource: "HeyboxAPI"
        )
    }

    private func unwrapHeyboxBlocks(from raw: Any?) -> [[String: Any]]? {
        var current: Any? = raw
        for _ in 0..<3 {
            guard let val = current else { return nil }
            if let arr = val as? [[String: Any]] {
                return arr
            }
            if let dict = val as? [String: Any] {
                if let c = dict["content"] { current = c; continue }
                if let t = dict["text"] { current = t; continue }
                return nil
            }
            if let str = val as? String {
                let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.hasPrefix("[") || trimmed.hasPrefix("{") || trimmed.hasPrefix("\""),
                   let data = trimmed.data(using: .utf8),
                   let parsed = try? JSONSerialization.jsonObject(with: data) {
                    current = parsed
                    continue
                }
                return nil
            }
            return nil
        }
        return nil
    }

    private func extractHTMLImages(from html: String) -> [String] {
        guard let rx = try? NSRegularExpression(pattern: #"<img[^>]+src=["']([^"']+)["']"#, options: [.caseInsensitive]) else {
            return []
        }
        let range = NSRange(html.startIndex..<html.endIndex, in: html)
        return rx.matches(in: html, range: range).compactMap { m in
            guard m.numberOfRanges >= 2, let r = Range(m.range(at: 1), in: html) else { return nil }
            return normalizeURL(String(html[r]))
        }
    }

    private func parseCoolapkJSON(_ root: [String: Any], url: URL) -> ExtractedPost? {
        guard let data = root["data"] as? [String: Any] else { return nil }
        let title = (data["message_title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let rawMsg = (data["message"] as? String) ?? (data["message_raw_output"] as? String) ?? ""
        let cleanMsg = stripHTML(rawMsg).trimmingCharacters(in: .whitespacesAndNewlines)

        var imageURLs: [String] = []
        if let picArr = data["picArr"] as? [String] {
            for p in picArr {
                if let u = normalizeURL(p) { imageURLs.append(u) }
            }
        }
        if imageURLs.isEmpty, let pic = normalizeURL(data["pic"] as? String) {
            imageURLs.append(pic)
        }

        guard !title.isEmpty || !cleanMsg.isEmpty || !imageURLs.isEmpty else { return nil }

        let authorName = (data["username"] as? String) ?? "酷安用户"
        let avatar = normalizeURL(data["userAvatar"] as? String)
        let tagsRaw = (data["tags"] as? String) ?? ""
        var hashtags = tagsRaw.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        for t in LinkSanitizer.extractCoolapkHashtags(from: cleanMsg) where !hashtags.contains(t) {
            hashtags.append(t)
        }

        let assets = imageURLs.map { MediaAsset(kind: .staticImage, remoteImageURL: $0) }
        let extID = (data["id"] as? String)
            ?? (data["id"] as? Int).map(String.init)
            ?? LinkSanitizer.extractCoolapkFeedID(from: url)
            ?? url.absoluteString

        return ExtractedPost(
            platform: .coolapk,
            sourceURL: currentSourceURL,
            canonicalURL: url.absoluteString,
            externalID: extID,
            title: title.isEmpty ? String(cleanMsg.prefix(60)) : title,
            bodyText: cleanMsg.isEmpty ? title : cleanMsg,
            hashtags: hashtags,
            authorName: authorName,
            authorHandle: "",
            authorAvatarURL: avatar,
            publishedAt: nil,
            coverURL: assets.first?.remoteImageURL,
            coverWidth: 4,
            coverHeight: 3,
            mediaItems: assets,
            bgmTitle: nil,
            bgmAuthor: nil,
            bgmURL: nil,
            quotedPost: nil,
            likeCount: data["likenum"] as? Int,
            collectCount: data["favnum"] as? Int,
            commentCount: data["replynum"] as? Int,
            extractionSource: "CoolApkAPI"
        )
    }

    private func buildPostFromDOM(_ dict: [String: Any], url: URL) -> ExtractedPost? {
        let title = (dict["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let body = (dict["body"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let author = (dict["author"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let avatar = normalizeURL(dict["avatar"] as? String)
        let imageURLs = ((dict["images"] as? [String]) ?? []).compactMap { normalizeURL($0) }
        let videoSrc = normalizeURL(dict["videoSrc"] as? String)

        guard !body.isEmpty || !imageURLs.isEmpty else { return nil }

        var assets: [MediaAsset] = []
        if let videoSrc {
            assets.append(MediaAsset(kind: .video, remoteImageURL: imageURLs.first, remoteVideoURL: videoSrc))
        }
        for img in imageURLs {
            assets.append(MediaAsset(kind: .staticImage, remoteImageURL: img))
        }

        let defaultAuthor = currentPlatform == .heybox ? "小黑盒用户" : "酷安用户"
        let extID = currentPlatform == .heybox
            ? (LinkSanitizer.extractHeyboxLinkID(from: url) ?? url.absoluteString)
            : (LinkSanitizer.extractCoolapkFeedID(from: url) ?? url.absoluteString)

        return ExtractedPost(
            platform: currentPlatform,
            sourceURL: currentSourceURL,
            canonicalURL: url.absoluteString,
            externalID: extID,
            title: title.isEmpty ? String(body.prefix(60)) : title,
            bodyText: body.isEmpty ? title : body,
            hashtags: LinkSanitizer.extractCoolapkHashtags(from: body),
            authorName: author.isEmpty ? defaultAuthor : author,
            authorHandle: "",
            authorAvatarURL: avatar,
            publishedAt: nil,
            coverURL: assets.first?.remoteImageURL,
            coverWidth: 4,
            coverHeight: 3,
            mediaItems: assets,
            bgmTitle: nil,
            bgmAuthor: nil,
            bgmURL: nil,
            quotedPost: nil,
            likeCount: nil,
            collectCount: nil,
            commentCount: nil,
            extractionSource: "\(currentPlatform.displayName)DOM"
        )
    }

    private func normalizeURL(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix("//") { return "https:" + trimmed }
        if trimmed.hasPrefix("http://") { return "https://" + trimmed.dropFirst("http://".count) }
        return trimmed.hasPrefix("https://") ? trimmed : nil
    }

    private func stripHTML(_ raw: String) -> String {
        var text = raw.replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: .regularExpression)
        text = text.replacingOccurrences(of: "</p>", with: "\n", options: .caseInsensitive)
        if let rx = try? NSRegularExpression(pattern: "<[^>]+>") {
            text = rx.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..<text.endIndex, in: text), withTemplate: "")
        }
        return text
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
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
            wv.configuration.userContentController.removeScriptMessageHandler(forName: "recallCommunity")
            wv.removeFromSuperview()
            self.webView = nil
        }
        let cont = continuation
        continuation = nil
        cont?.resume(returning: post)
    }

    private static let interceptorJS = """
    (function() {
      if (window.__recallCommunityHooked) return;
      window.__recallCommunityHooked = true;
      function shouldReport(url) {
        if (!url) return false;
        if (url.indexOf('recommend_share') !== -1) return false;
        return url.indexOf('/bbs/app/link/tree') !== -1
          || url.indexOf('feed/detail') !== -1
          || url.indexOf('/v6/feed') !== -1;
      }
      function send(url, text) {
        try {
          if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.recallCommunity) {
            window.webkit.messageHandlers.recallCommunity.postMessage({ url: String(url || ''), body: String(text || '') });
          }
        } catch (e) {}
      }
      var origFetch = window.fetch;
      if (origFetch) {
        window.fetch = function() {
          var req = arguments[0];
          var url = typeof req === 'string' ? req : (req && req.url ? req.url : '');
          return origFetch.apply(this, arguments).then(function(resp) {
            if (shouldReport(url)) {
              resp.clone().text().then(function(txt) { send(url, txt); }).catch(function(){});
            }
            return resp;
          });
        };
      }
      var origOpen = XMLHttpRequest.prototype.open;
      var origSend = XMLHttpRequest.prototype.send;
      XMLHttpRequest.prototype.open = function(method, url) {
        this.__recallCommURL = url;
        return origOpen.apply(this, arguments);
      };
      XMLHttpRequest.prototype.send = function() {
        var self = this;
        this.addEventListener('load', function() {
          if (shouldReport(self.__recallCommURL)) {
            send(self.__recallCommURL, self.responseText);
          }
        });
        return origSend.apply(this, arguments);
      };
    })();
    """

    private static let domExtractJS = """
    (function() {
      function norm(s) {
        if (!s) return '';
        s = s.trim();
        if (s.startsWith('//')) return 'https:' + s;
        return s;
      }
      var titleEl = document.querySelector('h1, .post-title, [class*="article-title"], [class*="title"]');
      var title = titleEl ? (titleEl.innerText || '').trim() : (document.title || '');
      var authorEl = document.querySelector('[class*="author-name"], [class*="username"], [class*="nick"], .user-name');
      var author = authorEl ? (authorEl.innerText || '').trim() : '';
      var avatarEl = document.querySelector('[class*="avatar"] img, img[class*="avatar"]');
      var avatar = avatarEl ? norm(avatarEl.currentSrc || avatarEl.src || '') : '';
      var paragraphs = [];
      document.querySelectorAll('article p, [class*="hb-article"] p, [class*="content"] p, .feed-message, [class*="post-content"], [class*="message-text"]').forEach(function(el) {
        var t = (el.innerText || '').trim();
        if (t && t.length >= 2 && paragraphs.indexOf(t) === -1) {
          paragraphs.push(t);
        }
      });
      if (paragraphs.length === 0) {
        var mainEl = document.querySelector('article, main, [class*="hb-article"], [class*="detail"], #root');
        if (mainEl && mainEl.innerText) {
          var txt = mainEl.innerText.trim();
          if (txt.length > 20) paragraphs.push(txt.slice(0, 4000));
        }
      }
      var imgs = [];
      document.querySelectorAll('img').forEach(function(img) {
        var s = norm(img.getAttribute('data-original') || img.getAttribute('data-src') || img.currentSrc || img.src || '');
        if (!s || !s.startsWith('http')) return;
        if (s.indexOf('avatar') !== -1 || s.indexOf('emoji') !== -1 || s.indexOf('icon') !== -1 || s.indexOf('static.max-c.com') !== -1 || s.indexOf('/qr/') !== -1) return;
        var w = img.naturalWidth || img.width || 0;
        var h = img.naturalHeight || img.height || 0;
        if ((w === 0 && h === 0) || (w >= 120 && h >= 120)) {
          if (imgs.indexOf(s) === -1) imgs.push(s);
        }
      });
      var videoEl = document.querySelector('video');
      var videoSrc = videoEl ? norm(videoEl.currentSrc || videoEl.src || '') : '';
      return JSON.stringify({
        title: title,
        author: author,
        avatar: avatar,
        body: paragraphs.join('\\n\\n'),
        images: imgs,
        videoSrc: videoSrc
      });
    })();
    """
}

extension CommunityWebExtractor: WKScriptMessageHandler {
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard !isCompleted,
              let bodyDict = message.body as? [String: Any],
              let jsonStr = bodyDict["body"] as? String,
              let data = jsonStr.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return
        }
        capturedJSONPayloads.append(json)
        if let post = parseCapturedJSON(json) {
            finish(with: post)
        }
    }
}

extension CommunityWebExtractor: WKNavigationDelegate {
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        startDOMPollingAfterFinish()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        Task { [weak self] in
            await self?.evaluateDOMAndFinish()
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        Task { [weak self] in
            await self?.evaluateDOMAndFinish()
        }
    }
}
