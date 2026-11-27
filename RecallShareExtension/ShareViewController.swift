import UIKit
import SwiftUI
import UniformTypeIdentifiers

/// App-Extension safe Share ViewController.
/// Strictly extension-API compliant for APPLICATION_EXTENSION_API_ONLY=YES.
final class ShareViewController: UIViewController {
    private var statusLabel: UILabel!
    private var subtitleLabel: UILabel!
    private var actionButton: UIButton!

    override func viewDidLoad() {
        super.viewDidLoad()
        setupUI()
        Task { @MainActor in
            await handleIncomingItems()
        }
    }

    private func setupUI() {
        view.backgroundColor = UIColor.black.withAlphaComponent(0.35)

        let blurEffect = UIBlurEffect(style: .systemUltraThinMaterial)
        let card = UIVisualEffectView(effect: blurEffect)
        card.layer.cornerRadius = 24
        card.clipsToBounds = true
        card.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(card)

        let stack = UIStackView()
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.contentView.addSubview(stack)

        let icon = UIImageView(image: UIImage(systemName: "bookmark.circle.fill"))
        icon.tintColor = .systemCyan
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 44, weight: .semibold)

        statusLabel = UILabel()
        statusLabel.text = "正在存入 recall..."
        statusLabel.font = .systemFont(ofSize: 17, weight: .semibold)
        statusLabel.textAlignment = .center

        subtitleLabel = UILabel()
        subtitleLabel.text = "打开 recall 即可自动提取排版与实况图"
        subtitleLabel.font = .systemFont(ofSize: 13)
        subtitleLabel.textColor = .secondaryLabel
        subtitleLabel.numberOfLines = 2
        subtitleLabel.textAlignment = .center

        actionButton = UIButton(type: .system)
        var config = UIButton.Configuration.filled()
        config.title = "完成"
        config.cornerStyle = .capsule
        config.baseBackgroundColor = .systemCyan
        actionButton.configuration = config
        actionButton.addTarget(self, action: #selector(dismissExtension), for: .touchUpInside)

        stack.addArrangedSubview(icon)
        stack.addArrangedSubview(statusLabel)
        stack.addArrangedSubview(subtitleLabel)
        stack.addArrangedSubview(actionButton)

        NSLayoutConstraint.activate([
            card.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            card.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            card.widthAnchor.constraint(lessThanOrEqualToConstant: 300),
            card.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 28),
            card.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -28),

            stack.topAnchor.constraint(equalTo: card.contentView.topAnchor, constant: 24),
            stack.bottomAnchor.constraint(equalTo: card.contentView.bottomAnchor, constant: -20),
            stack.leadingAnchor.constraint(equalTo: card.contentView.leadingAnchor, constant: 22),
            stack.trailingAnchor.constraint(equalTo: card.contentView.trailingAnchor, constant: -22)
        ])
    }

    @MainActor
    private func handleIncomingItems() async {
        let extractedText = await extractSharedText()
        if let raw = extractedText, let url = LinkSanitizer.extractURL(from: raw) {
            let saved = AppGroupConfig.enqueuePendingImport(rawInput: raw, extractedURL: url.absoluteString)
            if saved {
                let platform = LinkSanitizer.classify(url)
                statusLabel.text = "已加入 recall 待提取队列"
                subtitleLabel.text = "\(platform.displayName)链接已保存，回到 recall 将自动提取并本地归档"
            } else {
                statusLabel.text = "未能写入共享队列"
                subtitleLabel.text = "请确认已启用 App Group 权限，或直接复制链接后打开 recall"
            }
        } else {
            statusLabel.text = "未发现有效链接"
            subtitleLabel.text = "你可以复制口令或网址后打开 recall 粘贴导入"
        }

        try? await Task.sleep(nanoseconds: 1_100_000_000)
        dismissExtension()
    }

    private func extractSharedText() async -> String? {
        guard let items = extensionContext?.inputItems as? [NSExtensionItem] else { return nil }
        for item in items {
            guard let providers = item.attachments else { continue }
            for provider in providers {
                if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                    if let url = try? await provider.loadItem(forTypeIdentifier: UTType.url.identifier) as? URL {
                        return url.absoluteString
                    }
                }
                if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                    if let text = try? await provider.loadItem(forTypeIdentifier: UTType.plainText.identifier) as? String {
                        return text
                    }
                }
            }
        }
        return nil
    }

    @objc private func dismissExtension() {
        extensionContext?.completeRequest(returningItems: nil)
    }
}
