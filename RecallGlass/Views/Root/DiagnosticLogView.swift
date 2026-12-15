import SwiftUI
import UIKit

struct DiagnosticLogView: View {
    private let store = DebugLogStore.shared
    @State private var copiedNotice = false

    var body: some View {
        Group {
            if store.entries.isEmpty {
                ContentUnavailableView(
                    "暂无诊断日志",
                    systemImage: "doc.text.magnifyingglass",
                    description: Text("导入链接或发生网络/解析异常时，详细记录会按时间倒序保存在此处。")
                )
            } else {
                List {
                    ForEach(store.entries) { entry in
                        logRow(entry)
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
        .navigationTitle("运行诊断日志")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    UIPasteboard.general.string = store.formattedExportText()
                    copiedNotice = true
                } label: {
                    Image(systemName: "doc.on.doc")
                }
                .disabled(store.entries.isEmpty)
                .accessibilityLabel("复制全部日志")
            }

            ToolbarItem(placement: .topBarTrailing) {
                Button(role: .destructive) {
                    store.clear()
                } label: {
                    Image(systemName: "trash")
                }
                .disabled(store.entries.isEmpty)
                .accessibilityLabel("清空日志")
            }
        }
        .alert("已复制全部日志", isPresented: $copiedNotice) {
            Button("好的", role: .cancel) {}
        } message: {
            Text("共复制 \(store.entries.count) 条运行诊断记录到剪贴板。")
        }
    }

    private func logRow(_ entry: DebugLogStore.Entry) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Circle()
                    .fill(levelColor(entry.level))
                    .frame(width: 7, height: 7)

                Text(entry.category)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                Text(entry.level.rawValue)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(levelColor(entry.level))

                Spacer()

                Text(Self.timeFormatter.string(from: entry.timestamp))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }

            Text(entry.message)
                .font(.footnote.monospaced())
                .foregroundStyle(.primary)
                .textSelection(.enabled)
        }
        .padding(.vertical, 2)
    }

    private func levelColor(_ level: DebugLogStore.Level) -> Color {
        switch level {
        case .info: return .secondary
        case .warning: return .orange
        case .error: return .red
        }
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()
}
