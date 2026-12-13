import SwiftUI
import SwiftData

struct ImportProgressBanner: View {
    var horizontalPadding: CGFloat = 16

    @Environment(\.modelContext) private var modelContext
    private let importManager = ContentImportManager.shared

    var body: some View {
        if !importManager.activeTasks.isEmpty {
            VStack(spacing: 8) {
                ForEach(importManager.activeTasks) { task in
                    taskRow(task)
                }
            }
            .padding(.horizontal, horizontalPadding)
            .padding(.top, 8)
        }
    }

    private func taskRow(_ task: ImportProgressTask) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                PlatformBadge(platform: task.platform)

                Text(task.stageText)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(isFailed(task) ? .red : .primary)
                    .lineLimit(2)

                Spacer(minLength: 4)

                switch task.state {
                case .running:
                    Text("\(Int(task.progress * 100))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                case .completed:
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                case .failed:
                    Button("重试") {
                        importManager.retryTask(id: task.id, modelContext: modelContext)
                    }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.bordered)
                    .controlSize(.mini)

                    Button {
                        importManager.dismissTask(id: task.id)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }

            if case .running = task.state {
                ProgressView(value: task.progress)
                    .tint(AppPalette.inkCapsule)
            }
        }
        .padding(12)
        .background(
            AppPalette.cardSurface,
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(AppPalette.hairline, lineWidth: 1)
        )
    }

    private func isFailed(_ task: ImportProgressTask) -> Bool {
        if case .failed = task.state { return true }
        return false
    }
}
