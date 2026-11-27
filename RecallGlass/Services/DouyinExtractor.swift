import Foundation

enum ExtractionError: LocalizedError {
    case invalidURL
    case networkFailure(String)
    case emptyPayload(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "未识别到有效的链接"
        case .networkFailure(let detail):
            return "网络请求失败：\(detail)"
        case .emptyPayload(let detail):
            return "未能提取到有效内容：\(detail)"
        }
    }
}

final class DouyinExtractor {
    private let session: URLSession

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 18
        config.timeoutIntervalForResource = 30
        config.httpCookieStorage = HTTPCookieStorage.shared
        self.session = URLSession(configuration: config)
    }

    func extract(from inputURL: URL) async throws -> ExtractedPost {
        // Stage 1: Follow short-link redirect to discover full canonical URL & awemeID
        let resolved = try await resolveURLAndFetchHTML(inputURL)
        let canonicalURL = resolved.finalURL

        guard let parsedID = DouyinParserHelper.extractAwemeIDAndRoute(from: canonicalURL)
                ?? DouyinParserHelper.extractAwemeIDAndRoute(from: inputURL) else {
            if let fallback = await DouyinWebExtractor.shared.extract(
                url: canonicalURL,
                sourceURL: inputURL.absoluteString,
                awemeID: ""
            ) {
                return fallback
            }
            throw ExtractionError.emptyPayload("无法从链接中识别抖音作品 ID")
        }

        let awemeID = parsedID.awemeID
        let route = parsedID.route
        let cleanShareURLString = "https://www.iesdouyin.com/share/\(route)/\(awemeID)/"
        let shareURL = URL(string: cleanShareURLString) ?? canonicalURL
        let webFallbackURL = canonicalURL.host?.contains("douyin") == true ? canonicalURL : shareURL

        var primaryPost: ExtractedPost?

        // Stage 2A: Mobile detail API (returns complete video, static images & Live Photo motion tracks)
        if let detailPost = await fetchAmemvDetail(
            awemeID: awemeID,
            sourceURL: inputURL.absoluteString,
            canonicalURL: cleanShareURLString
        ) {
            primaryPost = detailPost
        }

        // Stage 2B: Mobile share page SSR + slidesinfo / iteminfo fallback or enrichment
        if primaryPost == nil || primaryPost?.mediaItems.isEmpty == true {
            let htmlToParse: String
            if canonicalURL.host?.contains("iesdouyin.com") == true && !resolved.html.isEmpty {
                htmlToParse = resolved.html
            } else {
                htmlToParse = (try? await fetchText(url: shareURL)) ?? resolved.html
            }

            for marker in ["window._ROUTER_DATA =", "window._ROUTER_DATA=", "window._SSR_DATA =", "window._SSR_DATA="] {
                if let jsonDict = DouyinParserHelper.extractJSONAssignment(marker: marker, in: htmlToParse),
                   let aweme = DouyinParserHelper.findAwemeDictionary(in: jsonDict),
                   let post = DouyinParserHelper.parseAweme(
                    aweme,
                    sourceURL: inputURL.absoluteString,
                    canonicalURL: cleanShareURLString,
                    extractionSource: "SSR"
                   ) {
                    primaryPost = post
                    break
                }
            }

            if primaryPost == nil || route == "slides" || route == "note" {
                if let slidesPost = await fetchSlidesInfo(
                    awemeID: awemeID,
                    sourceURL: inputURL.absoluteString,
                    canonicalURL: cleanShareURLString
                ) {
                    if let existing = primaryPost {
                        primaryPost = DouyinParserHelper.merge(primary: existing, fallback: slidesPost)
                    } else {
                        primaryPost = slidesPost
                    }
                }
            }

            if primaryPost == nil || primaryPost?.mediaItems.isEmpty == true {
                if let itemPost = await fetchItemInfo(
                    awemeID: awemeID,
                    sourceURL: inputURL.absoluteString,
                    canonicalURL: cleanShareURLString
                ) {
                    if let existing = primaryPost {
                        primaryPost = DouyinParserHelper.merge(primary: existing, fallback: itemPost)
                    } else {
                        primaryPost = itemPost
                    }
                }
            }
        }

        // Stage 3: Window-attached WKWebView fallback with full redirect URL & shared cookies
        if primaryPost == nil || primaryPost?.needsDouyinWebFallback == true {
            if let webPost = await DouyinWebExtractor.shared.extract(
                url: webFallbackURL,
                sourceURL: inputURL.absoluteString,
                awemeID: awemeID
            ) {
                if let existing = primaryPost {
                    primaryPost = DouyinParserHelper.merge(primary: existing, fallback: webPost)
                } else {
                    primaryPost = webPost
                }
            }
        }

        guard let finalPost = primaryPost else {
            throw ExtractionError.emptyPayload("抖音页面可能触发了验证，请点击右上角「··· → 抖音网页授权」过一次验证后再试")
        }

        return finalPost
    }

    private func resolveURLAndFetchHTML(_ url: URL) async throws -> (finalURL: URL, html: String) {
        var req = URLRequest(url: url)
        req.setValue(DouyinParserHelper.mobileSafariUA, forHTTPHeaderField: "User-Agent")
        req.setValue("zh-CN,zh;q=0.9", forHTTPHeaderField: "Accept-Language")
        req.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")

        let (data, response) = try await session.data(for: req)
        let finalURL = response.url ?? url
        let html = String(data: data, encoding: .utf8) ?? ""
        return (finalURL, html)
    }

    private func fetchText(url: URL) async throws -> String {
        var req = URLRequest(url: url)
        req.setValue(DouyinParserHelper.mobileSafariUA, forHTTPHeaderField: "User-Agent")
        req.setValue("zh-CN,zh;q=0.9", forHTTPHeaderField: "Accept-Language")
        let (data, _) = try await session.data(for: req)
        return String(data: data, encoding: .utf8) ?? ""
    }

    private func fetchAmemvDetail(awemeID: String, sourceURL: String, canonicalURL: String) async -> ExtractedPost? {
        let apiURLString = "https://api.amemv.com/aweme/v1/aweme/detail/?aweme_id=\(awemeID)&aid=6383&device_platform=web&version_code=190500&version_name=19.5.0"
        guard let url = URL(string: apiURLString) else { return nil }
        return await fetchAndParseAPI(
            url: url,
            userAgent: DouyinParserHelper.androidMobileUA,
            referer: nil,
            sourceURL: sourceURL,
            canonicalURL: canonicalURL,
            tag: "MobileDetail"
        )
    }

    private func fetchSlidesInfo(awemeID: String, sourceURL: String, canonicalURL: String) async -> ExtractedPost? {
        let apiURLString = "https://www.iesdouyin.com/web/api/v2/aweme/slidesinfo/?aweme_ids=%5B\(awemeID)%5D&request_source=200"
        guard let url = URL(string: apiURLString) else { return nil }
        return await fetchAndParseAPI(
            url: url,
            userAgent: DouyinParserHelper.mobileSafariUA,
            referer: "https://www.iesdouyin.com/",
            sourceURL: sourceURL,
            canonicalURL: canonicalURL,
            tag: "SlidesInfo"
        )
    }

    private func fetchItemInfo(awemeID: String, sourceURL: String, canonicalURL: String) async -> ExtractedPost? {
        let apiURLString = "https://www.iesdouyin.com/web/api/v2/aweme/iteminfo/?item_ids=\(awemeID)"
        guard let url = URL(string: apiURLString) else { return nil }
        return await fetchAndParseAPI(
            url: url,
            userAgent: DouyinParserHelper.mobileSafariUA,
            referer: "https://www.iesdouyin.com/",
            sourceURL: sourceURL,
            canonicalURL: canonicalURL,
            tag: "ItemInfo"
        )
    }

    private func fetchAndParseAPI(
        url: URL,
        userAgent: String,
        referer: String?,
        sourceURL: String,
        canonicalURL: String,
        tag: String
    ) async -> ExtractedPost? {
        var req = URLRequest(url: url)
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        if let referer {
            req.setValue(referer, forHTTPHeaderField: "Referer")
        }
        req.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")

        guard let (data, response) = try? await session.data(for: req),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              !data.isEmpty,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let aweme = DouyinParserHelper.findAwemeDictionary(in: json) else {
            return nil
        }

        return DouyinParserHelper.parseAweme(
            aweme,
            sourceURL: sourceURL,
            canonicalURL: canonicalURL,
            extractionSource: tag
        )
    }
}
