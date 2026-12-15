import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct SettingsSheet: View {
    let items: [CollectedItem]

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @State private var backupCount = 0
    @State private var backupBytes: Int64 = 0
    @State private var mediaBytes: Int64 = 0
    @State private var showingImporter = false
    @State private var showingSessionSheet = false
    @State private var statusTitle = ""
    @State private var statusMessage: String?

    private var markdownTypes: [UTType] {
        var types: [UTType] = [.plainText, .text]
        if let md = UTType(filenameExtension: "md") {
            types.insert(md, at: 0)
        }
        return types
    }

    var body: some View {
        NavigationStack {
            Form {
                backupSection
                storageAndToolsSection
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .onAppear {
                refreshStats()
            }
            .sheet(isPresented: $showingSessionSheet) {
                PlatformSessionSheet()
            }
            .fileImporter(
                isPresented: $showingImporter,
                allowedContentTypes: markdownTypes,
                allowsMultipleSelection: false
            ) { result in
                handleImportResult(result)
            }
            .alert(statusTitle, isPresented: Binding(
                get: { statusMessage != nil },
                set: { if !$0 { statusMessage = nil } }
            )) {
                Button("好的", role: .cancel) { statusMessage = nil }
            } message: {
                Text(statusMessage ?? "")
            }
        }
    }

    private var backupSection: some View {
        Section {
            LabeledContent("已备份链接", value: "\(backupCount) 条")
            LabeledContent("账本文件大小", value: formatBytes(backupBytes))

            Button {
                let count = LinkBackupService.shared.syncAll(items: items)
                refreshStats()
                statusTitle = "同步完成"
                statusMessage = "已全量校准并写入 \(count) 条链接至 RecallLinksBackup.md。"
            } label: {
                Label("立即同步到 MD", systemImage: "arrow.triangle.2.circlepath")
            }

            ShareLink(item: LinkBackupService.shared.backupFileURL) {
                Label("导出 / 分享 MD 文件", systemImage: "square.and.arrow.up")
            }

            Button {
                showingImporter = true
            } label: {
                Label("从 MD 恢复链接", systemImage: "square.and.arrow.down")
            }
        } header: {
            Text("链接 Markdown 备份")
        } footer: {
            Text("每次新收藏入库时会自动同步写入纯文本账本 RecallLinksBackup.md，不含本地媒体文件，便于重装后批量恢复。")
        }
    }

    private var storageAndToolsSection: some View {
        Section("存储与工具") {
            LabeledContent("当前收藏总数", value: "\(items.count) 条")
            LabeledContent("本地媒体占用", value: formatBytes(mediaBytes))

            Button {
                showingSessionSheet = true
            } label: {
                Label("平台网页会话登录", systemImage: "person.badge.key")
            }

            NavigationLink {
                DiagnosticLogView()
            } label: {
                Label("运行诊断日志", systemImage: "doc.text.magnifyingglass")
            }
        }
    }

    private func refreshStats() {
        let stats = LinkBackupService.shared.backupStats()
        backupCount = stats.entryCount
        backupBytes = stats.byteSize
        mediaBytes = MediaStorageManager.shared.totalCacheSizeBytes()
    }

    private func handleImportResult(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            statusTitle = "读取失败"
            statusMessage = error.localizedDescription
        case .success(let urls):
            guard let fileURL = urls.first else { return }
            do {
                let extracted = try LinkBackupService.shared.extractURLs(fromMarkdownURL: fileURL)
                let existing = Set(items.flatMap { [$0.canonicalURL.lowercased(), $0.sourceURL.lowercased()] })
                let newURLs = extracted.filter { !existing.contains($0.absoluteString.lowercased()) }

                guard !newURLs.isEmpty else {
                    statusTitle = "无需恢复"
                    statusMessage = extracted.isEmpty
                        ? "未在该 Markdown 文件中识别到有效链接。"
                        : "文件中的 \(extracted.count) 条链接均已在本地收藏中。"
                    return
                }

                for url in newURLs {
                    ContentImportManager.shared.startSilentImport(
                        rawText: url.absoluteString,
                        modelContext: modelContext
                    )
                }
                statusTitle = "已加入恢复队列"
                statusMessage = "识别到 \(newURLs.count) 条新链接，已在后台依次解析并归档。"
                dismiss()
            } catch {
                statusTitle = "恢复失败"
                statusMessage = error.localizedDescription
            }
        }
    }

    private func formatBytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
