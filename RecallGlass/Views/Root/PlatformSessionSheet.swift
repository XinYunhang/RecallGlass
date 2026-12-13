import SwiftUI
import WebKit

struct PlatformSessionSheet: View {
    enum SessionSite: String, CaseIterable, Identifiable {
        case douyin = "抖音"
        case xiaohongshu = "小红书"
        case heybox = "小黑盒"
        case coolapk = "酷安"

        var id: String { rawValue }

        var homeURL: URL {
            switch self {
            case .douyin: return URL(string: "https://www.douyin.com/")!
            case .xiaohongshu: return URL(string: "https://www.xiaohongshu.com/explore")!
            case .heybox: return URL(string: "https://www.xiaoheihe.cn/app/bbs/home")!
            case .coolapk: return URL(string: "https://www.coolapk.com/")!
            }
        }
    }

    @Environment(\.dismiss) private var dismiss
    @State private var selectedSite: SessionSite = .douyin

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("选择平台", selection: $selectedSite) {
                    ForEach(SessionSite.allCases) { site in
                        Text(site.rawValue).tag(site)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)

                HStack(spacing: 8) {
                    Image(systemName: "info.circle.fill")
                        .foregroundStyle(.secondary)
                    Text("若遇验证或需要登录后查看的帖子，可在此登录一次，Cookie 会自动与各平台解析器共享。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AppPalette.subtleSurface)

                PlatformSessionWebView(url: selectedSite.homeURL)
            }
            .navigationTitle("平台网页登录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}

private struct PlatformSessionWebView: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.customUserAgent = DouyinParserHelper.mobileSafariUA
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        if uiView.url?.host != url.host {
            uiView.load(URLRequest(url: url))
        }
    }
}
