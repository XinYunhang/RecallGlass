import SwiftUI
import SwiftData
import UIKit

struct AddLinkSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @State private var inputText = ""
    @State private var clipboardRawText: String?
    @State private var clipboardURL: URL?
    @State private var validationMessage: String?
    @State private var showingSessionSheet = false

    private let importManager = ContentImportManager.shared

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let url = clipboardURL, let raw = clipboardRawText {
                        clipboardCard(url: url, rawText: raw)
                    }

                    inputCard

                    primarySubmitButton

                    if let validationMessage {
                        Text(validationMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 4)
                    }

                    if !importManager.activeTasks.isEmpty {
                        ImportProgressBanner(horizontalPadding: 0)
                    }
                }
                .padding(16)
            }
            .background(DotGridBackground())
            .navigationTitle("新建收藏")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingSessionSheet = true
                    } label: {
                        Label("网页登录", systemImage: "person.badge.key")
                    }
                }
            }
            .sheet(isPresented: $showingSessionSheet) {
                PlatformSessionSheet()
            }
            .onAppear {
                detectClipboardLink()
            }
        }
    }

    private func clipboardCard(url: URL, rawText: String) -> some View {
        let platform = LinkSanitizer.classify(url)
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    PlatformBadge(platform: platform)
                    Text("检测到剪贴板链接")
                        .font(.subheadline.weight(.semibold))
                }
                Text(url.absoluteString)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 8)

            Button("一键导入") {
                submitImport(rawText)
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(AppPalette.inkCapsuleText)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(AppPalette.inkCapsule, in: Capsule())
        }
        .padding(14)
        .background(
            AppPalette.cardSurface,
            in: RoundedRectangle(cornerRadius: AppMetrics.cardOuterRadius, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: AppMetrics.cardOuterRadius, style: .continuous)
                .stroke(AppPalette.hairline, lineWidth: 1)
        )
    }

    private var inputCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("粘贴分享口令或网页链接")
                    .font(.subheadline.weight(.medium))
                Spacer()
                Button("粘贴") {
                    if let str = UIPasteboard.general.string {
                        inputText = str
                        validationMessage = nil
                    }
                }
                .font(.footnote.weight(.medium))
            }

            TextField(
                "支持抖音、X、小红书、B站、GitHub、小黑盒、酷安及网页链接",
                text: $inputText,
                axis: .vertical
            )
            .lineLimit(4...8)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .padding(12)
            .background(
                AppPalette.subtleSurface,
                in: RoundedRectangle(cornerRadius: AppMetrics.cardInnerRadius, style: .continuous)
            )
        }
        .padding(14)
        .background(
            AppPalette.cardSurface,
            in: RoundedRectangle(cornerRadius: AppMetrics.cardOuterRadius, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: AppMetrics.cardOuterRadius, style: .continuous)
                .stroke(AppPalette.hairline, lineWidth: 1)
        )
    }

    private var primarySubmitButton: some View {
        Button {
            submitImport(inputText)
        } label: {
            Text("解析并归档到本地")
                .font(.headline)
                .foregroundStyle(AppPalette.inkCapsuleText)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(AppPalette.inkCapsule, in: Capsule())
        }
        .disabled(inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        .opacity(inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.45 : 1)
    }

    private func detectClipboardLink() {
        guard let str = UIPasteboard.general.string,
              let url = LinkSanitizer.extractURL(from: str) else {
            clipboardRawText = nil
            clipboardURL = nil
            return
        }
        clipboardRawText = str
        clipboardURL = url
    }

    private func submitImport(_ raw: String) {
        let urls = LinkSanitizer.extractAllURLs(from: raw)
        if urls.isEmpty {
            guard LinkSanitizer.extractURL(from: raw) != nil else {
                validationMessage = "未识别到有效链接，请检查输入内容。"
                return
            }
            importManager.startSilentImport(rawText: raw, modelContext: modelContext)
        } else if urls.count == 1 {
            importManager.startSilentImport(rawText: raw, modelContext: modelContext)
        } else {
            for url in urls {
                importManager.startSilentImport(rawText: url.absoluteString, modelContext: modelContext)
            }
        }
        dismiss()
    }
}
