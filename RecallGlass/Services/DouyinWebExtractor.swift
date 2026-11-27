import Foundation
import WebKit
import UIKit

@MainActor
final class DouyinWebExtractor: NSObject {
    static let shared = DouyinWebExtractor()

    private var webView: WKWebView?
    private var continuation: CheckedContinuation<ExtractedPost?, Never>?
    private var timeoutTask: Task<Void, Never>?
    private var capturedJSONPayloads: [[String: Any]] = []
    private var currentSourceURL: String = ""
    private var currentCanonicalURL: String = ""
    private var currentAwemeID: String = ""
    private var isCompleted = false

    private override init() {
        super.init()
    }

    func extract(url: URL, sourceURL: String, awemeID: String, timeoutSeconds: Double = 14.0) async -> ExtractedPost? {
        finish(with: nil)

        return await withCheckedContinuation { cont in
            self.continuation = cont
            self.capturedJSONPayloads = []
            self.currentSourceURL = sourceURL
            self.currentCanonicalURL = url.absoluteString
            self.currentAwemeID = awemeID
            self.isCompleted = false

            let config = WKWebViewConfiguration()
            config.websiteDataStore = .default()
            config.allowsInlineMediaPlayback = true
            config.mediaTypesRequiringUserActionForPlayback = []

            let hookScript = WKUserScript(
                source: Self.interceptorJS,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: false
            )
            config.userContentController.addUserScript(hookScript)
            config.userContentController.add(self, name: "recallProbe")

            let wv = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: config)
            wv.customUserAgent = DouyinParserHelper.mobileSafariUA
            wv.navigationDelegate = self
            wv.alpha = 0.01
            wv.isUserInteractionEnabled = false

            // Attach to active window so WebKit does not throttle JS timers or XHR/fetch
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
                await self.evaluateDOMFallbackAndFinish()
            }
        }
    }

    private func evaluateDOMFallbackAndFinish() async {
        guard !isCompleted else { return }

        for payload in capturedJSONPayloads {
            if let aweme = DouyinParserHelper.findAwemeDictionary(in: payload),
               let post = DouyinParserHelper.parseAweme(
                aweme,
                sourceURL: currentSourceURL,
                canonicalURL: currentCanonicalURL,
                extractionSource: "WebViewAPI"
               ),
               !post.mediaItems.isEmpty {
                finish(with: post)
                return
            }
        }

        guard let webView else {
            finish(with: nil)
            return
        }

        if let rawResult = try? await webView.evaluateJavaScript(Self.domInspectJS) as? String,
           let data = rawResult.data(using: .utf8),
           let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let routerData = dict["routerData"],
               let aweme = DouyinParserHelper.findAwemeDictionary(in: routerData),
               let post = DouyinParserHelper.parseAweme(
                aweme,
                sourceURL: currentSourceURL,
                canonicalURL: currentCanonicalURL,
                extractionSource: "WebViewSSR"
               ),
               !post.mediaItems.isEmpty {
                finish(with: post)
                return
            }

            if let domPost = parseDOMSnapshot(dict) {
                finish(with: domPost)
                return
            }
        }

        finish(with: nil)
    }

    private func parseDOMSnapshot(_ dict: [String: Any]) -> ExtractedPost? {
        let videoSrc = (dict["videoSrc"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let poster = (dict["poster"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let imageSrcs = (dict["images"] as? [String]) ?? []
        let caption = (dict["caption"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let author = (dict["author"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "抖音用户"

        var assets: [MediaAsset] = []
        if !videoSrc.isEmpty && videoSrc.hasPrefix("http") {
            let cleanVideo = videoSrc.replacingOccurrences(of: "playwm", with: "play")
            assets.append(MediaAsset(
                kind: .video,
                remoteImageURL: poster,
                remoteVideoURL: cleanVideo
            ))
        } else {
            for img in imageSrcs where img.hasPrefix("http") {
                assets.append(MediaAsset(kind: .staticImage, remoteImageURL: img))
            }
        }

        guard !assets.isEmpty else { return nil }
        let cleaned = LinkSanitizer.cleanDouyinCaption(caption)
        let title = cleaned.cleanBody.isEmpty ? "\(author) 的抖音收藏" : String(cleaned.cleanBody.prefix(60))

        return ExtractedPost(
            platform: .douyin,
            sourceURL: currentSourceURL,
            canonicalURL: currentCanonicalURL,
            externalID: currentAwemeID,
            title: title,
            bodyText: cleaned.cleanBody,
            hashtags: cleaned.hashtags,
            authorName: author,
            authorHandle: "",
            authorAvatarURL: nil,
            publishedAt: nil,
            coverURL: poster ?? assets.first?.remoteImageURL,
            coverWidth: nil,
            coverHeight: nil,
            mediaItems: assets,
            bgmTitle: nil,
            bgmAuthor: nil,
            bgmURL: nil,
            quotedPost: nil,
            likeCount: nil,
            collectCount: nil,
            commentCount: nil,
            extractionSource: "WebViewDOM"
        )
    }

    private func finish(with post: ExtractedPost?) {
        guard !isCompleted || continuation != nil else { return }
        isCompleted = true
        timeoutTask?.cancel()
        timeoutTask = nil
        if let wv = webView {
            wv.stopLoading()
            wv.navigationDelegate = nil
            wv.configuration.userContentController.removeScriptMessageHandler(forName: "recallProbe")
            wv.removeFromSuperview()
            self.webView = nil
        }
        let cont = continuation
        continuation = nil
        cont?.resume(returning: post)
    }

    private static let interceptorJS = """
    (function() {
      if (window.__recallHooked) return;
      window.__recallHooked = true;
      function shouldReport(url) {
        if (!url) return false;
        return url.indexOf('slidesinfo') !== -1
          || url.indexOf('iteminfo') !== -1
          || url.indexOf('aweme/detail') !== -1
          || url.indexOf('aweme/v1') !== -1
          || url.indexOf('aweme/v2') !== -1;
      }
      function send(url, text) {
        try {
          if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.recallProbe) {
            window.webkit.messageHandlers.recallProbe.postMessage({ url: String(url || ''), body: String(text || '') });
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
        this.__recallURL = url;
        return origOpen.apply(this, arguments);
      };
      XMLHttpRequest.prototype.send = function() {
        var self = this;
        this.addEventListener('load', function() {
          if (shouldReport(self.__recallURL)) {
            send(self.__recallURL, self.responseText);
          }
        });
        return origSend.apply(this, arguments);
      };
    })();
    """

    private static let domInspectJS = """
    (function() {
      var video = document.querySelector('video');
      var videoSrc = '';
      var poster = '';
      if (video) {
        videoSrc = video.currentSrc || video.src || '';
        if (!videoSrc) {
          var srcEl = video.querySelector('source');
          if (srcEl) videoSrc = srcEl.src || '';
        }
        poster = video.getAttribute('poster') || '';
      }
      var imgs = [];
      document.querySelectorAll('img').forEach(function(img) {
        var s = img.currentSrc || img.src || '';
        if (s && s.indexOf('douyinpic') !== -1 && s.indexOf('avatar') === -1 && imgs.indexOf(s) === -1) {
          imgs.push(s);
        }
      });
      var descEl = document.querySelector('[class*="desc"], [class*="title"], .video-info-detail, h1');
      var authorEl = document.querySelector('[class*="author"], [class*="nickname"]');
      return JSON.stringify({
        routerData: window._ROUTER_DATA || null,
        videoSrc: videoSrc,
        poster: poster,
        images: imgs,
        caption: descEl ? (descEl.innerText || '') : '',
        author: authorEl ? (authorEl.innerText || '') : ''
      });
    })();
    """
}

extension DouyinWebExtractor: WKScriptMessageHandler {
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard !isCompleted,
              let bodyDict = message.body as? [String: Any],
              let jsonStr = bodyDict["body"] as? String,
              let data = jsonStr.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return
        }

        capturedJSONPayloads.append(json)

        if let aweme = DouyinParserHelper.findAwemeDictionary(in: json),
           let post = DouyinParserHelper.parseAweme(
            aweme,
            sourceURL: currentSourceURL,
            canonicalURL: currentCanonicalURL,
            extractionSource: "WebViewAPI"
           ),
           !post.mediaItems.isEmpty {
            finish(with: post)
        }
    }
}

extension DouyinWebExtractor: WKNavigationDelegate {
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_800_000_000)
            guard let self, !self.isCompleted else { return }
            await self.evaluateDOMFallbackAndFinish()
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        Task { [weak self] in
            await self?.evaluateDOMFallbackAndFinish()
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        Task { [weak self] in
            await self?.evaluateDOMFallbackAndFinish()
        }
    }
}
