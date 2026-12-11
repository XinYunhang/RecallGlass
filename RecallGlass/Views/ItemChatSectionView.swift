import SwiftUI
import SwiftData
import Observation

@MainActor
@Observable
final class ItemChatController {
    var inputText = ""
    var isGenerating = false
    var streamingContent = ""
    var errorMessage: String?
    private var streamTask: Task<Void, Never>?

    var config: AIConfigStore { AIConfigStore.shared }

    func send(
        text: String,
        item: CollectedItem,
        modelContext: ModelContext,
        onRequireSettings: @escaping () -> Void
    ) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isGenerating else { return }

        guard config.isConfigured else {
            onRequireSettings()
            return
        }

        errorMessage = nil
        var history = item.aiMessages
        history.append(ChatMessage(role: .user, content: trimmed))
        item.aiMessages = history
        try? modelContext.save()

        isGenerating = true
        streamingContent = ""

        streamTask = Task {
            do {
                let reply = try await AIService.shared.streamReply(for: item, history: history) { partial in
                    self.streamingContent = partial
                }
                var updated = item.aiMessages
                updated.append(ChatMessage(role: .assistant, content: reply))
                item.aiMessages = updated
                try? modelContext.save()
            } catch is CancellationError {
                let partial = streamingContent.trimmingCharacters(in: .whitespacesAndNewlines)
                if !partial.isEmpty {
                    var updated = item.aiMessages
                    updated.append(ChatMessage(role: .assistant, content: partial))
                    item.aiMessages = updated
                    try? modelContext.save()
                }
            } catch {
                errorMessage = error.localizedDescription
            }
            isGenerating = false
            streamingContent = ""
            streamTask = nil
        }
    }

    func stop(item: CollectedItem, modelContext: ModelContext) {
        streamTask?.cancel()
        let partial = streamingContent.trimmingCharacters(in: .whitespacesAndNewlines)
        if !partial.isEmpty {
            var updated = item.aiMessages
            updated.append(ChatMessage(role: .assistant, content: partial))
            item.aiMessages = updated
            try? modelContext.save()
        }
        isGenerating = false
        streamingContent = ""
        streamTask = nil
    }

    func cancelOnDisappear() {
        streamTask?.cancel()
    }
}

/// Image 1 inline Swiss Editorial AI Summary & Telegram-minimal chat section.
struct ItemChatSectionView: View {
    @Bindable var item: CollectedItem
    @Bindable var controller: ItemChatController
    var onOpenSettings: () -> Void

    @Environment(\.modelContext) private var modelContext

    private let quickPrompts = [
        "一键总结要点",
        "提炼核心观点",
        "整理成笔记"
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("AI Summary")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)

                Spacer()

                if !item.aiMessages.isEmpty && !controller.isGenerating {
                    Button("清空") {
                        item.aiMessages = []
                        try? modelContext.save()
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                }

                Button {
                    onOpenSettings()
                } label: {
                    Image(systemName: controller.config.isConfigured ? "slider.horizontal.3" : "key.fill")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(controller.config.isConfigured ? Color.secondary : SwissEditorialPalette.persimmon)
                        .padding(6)
                        .background(SwissEditorialPalette.subtleSurface, in: Circle())
                }
                .buttonStyle(.plain)
            }

            if !controller.config.isConfigured {
                Button {
                    onOpenSettings()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "key.fill")
                            .font(.caption)
                            .foregroundStyle(SwissEditorialPalette.persimmon)
                        Text("尚未配置 API Key，点此接入模型开启 AI 总结")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .background(SwissEditorialPalette.subtleSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
            }

            if item.aiMessages.isEmpty && !controller.isGenerating {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(quickPrompts, id: \.self) { prompt in
                            Button {
                                controller.send(
                                    text: prompt,
                                    item: item,
                                    modelContext: modelContext,
                                    onRequireSettings: onOpenSettings
                                )
                            } label: {
                                Text(prompt)
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(.primary)
                                    .padding(.horizontal, 13)
                                    .padding(.vertical, 7)
                                    .background(SwissEditorialPalette.subtleSurface, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            } else {
                VStack(spacing: 10) {
                    ForEach(item.aiMessages) { msg in
                        telegramBubble(for: msg)
                            .contextMenu {
                                Button {
                                    UIPasteboard.general.string = msg.content
                                } label: {
                                    Label("复制内容", systemImage: "doc.on.doc")
                                }
                                if !controller.isGenerating {
                                    Button(role: .destructive) {
                                        var list = item.aiMessages
                                        list.removeAll { $0.id == msg.id }
                                        item.aiMessages = list
                                        try? modelContext.save()
                                    } label: {
                                        Label("删除消息", systemImage: "trash")
                                    }
                                }
                            }
                    }

                    if controller.isGenerating {
                        telegramStreamingBubble
                    }
                }
            }

            if let errorMessage = controller.errorMessage {
                Text(errorMessage)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.red)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .onDisappear {
            controller.cancelOnDisappear()
        }
    }

    private func telegramBubble(for msg: ChatMessage) -> some View {
        let isUser = msg.role == .user
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)

        return HStack(alignment: .bottom, spacing: 0) {
            if isUser { Spacer(minLength: 42) }

            VStack(alignment: isUser ? .trailing : .leading, spacing: 4) {
                if isUser {
                    Text(msg.content)
                        .font(.system(size: 14.5))
                        .foregroundStyle(SwissEditorialPalette.inkCapsuleText)
                        .textSelection(.enabled)
                } else {
                    markdownText(msg.content)
                        .font(.system(size: 14.5))
                        .lineSpacing(3.5)
                        .foregroundStyle(.primary)
                        .textSelection(.enabled)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(
                isUser
                    ? AnyShapeStyle(SwissEditorialPalette.inkCapsule)
                    : AnyShapeStyle(SwissEditorialPalette.subtleSurface),
                in: shape
            )

            if !isUser { Spacer(minLength: 24) }
        }
    }

    private var telegramStreamingBubble: some View {
        HStack {
            VStack(alignment: .leading, spacing: 6) {
                if controller.streamingContent.isEmpty {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("正在生成 AI 总结...")
                            .font(.system(size: 13.5))
                            .foregroundStyle(.secondary)
                    }
                } else {
                    markdownText(controller.streamingContent)
                        .font(.system(size: 14.5))
                        .lineSpacing(3.5)
                        .foregroundStyle(.primary)
                        .textSelection(.enabled)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(SwissEditorialPalette.subtleSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

            Spacer(minLength: 24)
        }
    }

    private func markdownText(_ raw: String) -> Text {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        if let attr = try? AttributedString(markdown: raw, options: options) {
            return Text(attr)
        }
        return Text(raw)
    }
}

/// Image 1 pinned bottom Liquid Glass AI prompt capsule.
struct ItemChatInputDock: View {
    @Bindable var item: CollectedItem
    @Bindable var controller: ItemChatController
    var onOpenSettings: () -> Void

    @Environment(\.modelContext) private var modelContext

    var body: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                TextField("向 AI 提问或总结...", text: $controller.inputText, axis: .vertical)
                    .font(.system(size: 14.5))
                    .lineLimit(1...3)
                    .disabled(controller.isGenerating)

                if !controller.isGenerating && controller.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button {
                        controller.send(
                            text: "总结这篇收藏的核心要点",
                            item: item,
                            modelContext: modelContext,
                            onRequireSettings: onOpenSettings
                        )
                    } label: {
                        Image(systemName: "sparkles")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 32, height: 32)
                    }
                    .buttonStyle(.plain)
                }

                if controller.isGenerating {
                    Button {
                        controller.stop(item: item, modelContext: modelContext)
                    } label: {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 32, height: 32)
                            .background(Color.red.opacity(0.88), in: Circle())
                    }
                    .buttonStyle(.plain)
                } else {
                    let canSend = !controller.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    Button {
                        let text = controller.inputText
                        controller.inputText = ""
                        controller.send(
                            text: text,
                            item: item,
                            modelContext: modelContext,
                            onRequireSettings: onOpenSettings
                        )
                    } label: {
                        Image(systemName: "paperplane.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(canSend ? SwissEditorialPalette.inkCapsuleText : Color.secondary)
                            .frame(width: 32, height: 32)
                            .background(
                                canSend ? AnyShapeStyle(SwissEditorialPalette.inkCapsule) : AnyShapeStyle(Color.primary.opacity(0.08)),
                                in: Circle()
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSend)
                }
            }
            .padding(.leading, 16)
            .padding(.trailing, 8)
            .padding(.vertical, 8)
            .glassEffect(.regular, in: Capsule())
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }
}
