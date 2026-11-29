import Foundation

final class GitHubExtractor {
    private let session: URLSession

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 18
        config.timeoutIntervalForResource = 25
        self.session = URLSession(configuration: config)
    }

    func extract(from inputURL: URL) async throws -> ExtractedPost {
        guard let repo = LinkSanitizer.extractGitHubRepo(from: inputURL) else {
            var webPost = try await WebExtractor().extract(from: inputURL)
            webPost.platform = .github
            return webPost
        }

        let apiURL = URL(string: "https://api.github.com/repos/\(repo.owner)/\(repo.repo)")!
        var req = URLRequest(url: apiURL)
        req.setValue("RecallGlass/1.5", forHTTPHeaderField: "User-Agent")
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")

        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              let info = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            var webPost = try await WebExtractor().extract(from: inputURL)
            webPost.platform = .github
            return webPost
        }

        let fullName = (info["full_name"] as? String) ?? "\(repo.owner)/\(repo.repo)"
        let desc = (info["description"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let language = (info["language"] as? String) ?? ""
        let stars = info["stargazers_count"] as? Int ?? 0
        let forks = info["forks_count"] as? Int ?? 0
        let licenseName = (info["license"] as? [String: Any])?["spdx_id"] as? String
        let topics = (info["topics"] as? [String]) ?? []

        let ownerDict = info["owner"] as? [String: Any] ?? [:]
        let ownerLogin = (ownerDict["login"] as? String) ?? repo.owner
        let avatarURL = ownerDict["avatar_url"] as? String

        var hashtags = topics
        if !language.isEmpty && !hashtags.contains(where: { $0.caseInsensitiveCompare(language) == .orderedSame }) {
            hashtags.insert(language, at: 0)
        }

        let readmeText = await fetchCleanReadme(owner: repo.owner, repo: repo.repo)

        var sections: [String] = []
        sections.append(fullName)

        var statsParts = ["★ \(formatCount(stars))", "Fork \(formatCount(forks))"]
        if !language.isEmpty { statsParts.append(language) }
        if let licenseName, licenseName != "NOASSERTION" { statsParts.append(licenseName) }
        sections.append(statsParts.joined(separator: " · "))

        if !desc.isEmpty {
            sections.append(desc)
        }
        if !readmeText.isEmpty {
            sections.append("README 摘要：\n\(readmeText)")
        }

        let coverURL = "https://opengraph.githubassets.com/1/\(repo.owner)/\(repo.repo)"
        let mediaItems = [
            MediaAsset(kind: .staticImage, remoteImageURL: coverURL, width: 1200, height: 600)
        ]

        return ExtractedPost(
            platform: .github,
            sourceURL: inputURL.absoluteString,
            canonicalURL: (info["html_url"] as? String) ?? "https://github.com/\(fullName)",
            externalID: fullName,
            title: desc.isEmpty ? fullName : "\(fullName) — \(desc)",
            bodyText: sections.joined(separator: "\n\n"),
            hashtags: Array(hashtags.prefix(10)),
            authorName: ownerLogin,
            authorHandle: ownerLogin,
            authorAvatarURL: avatarURL,
            publishedAt: nil,
            coverURL: coverURL,
            coverWidth: 1200,
            coverHeight: 600,
            mediaItems: mediaItems,
            bgmTitle: nil,
            bgmAuthor: nil,
            bgmURL: nil,
            quotedPost: nil,
            likeCount: stars,
            collectCount: nil,
            commentCount: nil,
            extractionSource: "GitHubAPI"
        )
    }

    private func fetchCleanReadme(owner: String, repo: String) async -> String {
        guard let url = URL(string: "https://api.github.com/repos/\(owner)/\(repo)/readme") else { return "" }
        var req = URLRequest(url: url)
        req.setValue("RecallGlass/1.5", forHTTPHeaderField: "User-Agent")
        req.setValue("application/vnd.github.raw+json", forHTTPHeaderField: "Accept")

        guard let (data, response) = try? await session.data(for: req),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              let raw = String(data: data, encoding: .utf8) else {
            return ""
        }

        var cleaned = raw
        // Strip noisy markdown badges and raw HTML img/div tags
        for pat in [
            #"\[!\[[^\]]*\]\([^\)]*\)\]\([^\)]*\)"#,
            #"!\[[^\]]*\]\([^\)]*shields\.io[^\)]*\)"#,
            #"<[^>]+>"#
        ] {
            if let rx = try? NSRegularExpression(pattern: pat, options: [.caseInsensitive]) {
                cleaned = rx.stringByReplacingMatches(
                    in: cleaned,
                    range: NSRange(cleaned.startIndex..<cleaned.endIndex, in: cleaned),
                    withTemplate: ""
                )
            }
        }
        cleaned = cleaned
            .replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if cleaned.count > 6000 {
            return String(cleaned.prefix(6000)) + "\n..."
        }
        return cleaned
    }

    private func formatCount(_ count: Int) -> String {
        if count >= 1_000 {
            return String(format: "%.1fk", Double(count) / 1_000.0)
        }
        return "\(count)"
    }
}
