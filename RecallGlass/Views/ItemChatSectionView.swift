import SwiftUI
import SwiftData

/// Minimal Telegram-style AI chat embedded beneath each collected resource.
struct ItemChatSectionView: View {
    @Bindable var item: CollectedItem
    var onOpenSettings: () -> Void

    @Environment(\.modelContext) private var modelContext

    @State private var inputText = ""
    @State private var isGenerating = false
    @State private var streamingContent = ""
    @State private var errorMessage: String?
    @State private var streamTask: Task<Void, Never>?

    private var config: AIConfigStore { AIConfigStore.shared }

    private let quickPrompts = [
        "一键总结要点",
        "提炼核心观点",
        "整理成笔记"
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerRow

            if !config.isConfigured {
                unconfiguredBanner
            }

            if item.aiMessages.isEmpty && !isGenerating {
                starterChips
            } else {
                messagesList
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.red)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            inputBar
        }
        .padding(14)
        .background(SwissEditorialPalette.cardSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(SwissEditorialPalette.hairline, lineWidth: 0.6)
        )
        .onDisappear {
            streamTask?.cancel()
        }
    }

    private var headerRow: some View {
        HStack {
            Label("AI 对话总结", systemImage: "bubble.left.and.text.bubble.right.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.primary)

            Spacer()

            if !item.aiMessages.isEmpty && !isGenerating {
                Button("清空") {
                    item.aiMessages = []
                    try? modelContext.save()
                }
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
            }

            Button {
                onOpenSettings()
            } label: {
                Image(systemName: config.isConfigured ? "slider.horizontal.3" : "key.fill")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(config.isConfigured ? Color.secondary : Color.accentColor)
                    .padding(6)
                    .background(Color.primary.opacity(0.06), in: Circle())
            }
            .buttonStyle(.plain)
        }
    }

    private var unconfiguredBanner: some View {
        Button {
            onOpenSettings()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "key.fill")
                    .foregroundStyle(SwissEditorialPalette.persimmon)
                Text("尚未配置 API Key，点击前往设置接入 AI 模型")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.primary)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(SwissEditorialPalette.persimmon.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var starterChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(quickPrompts, id: \.self) { prompt in
                    Button {
                        send(text: prompt)
                    } label: {
                        Text(prompt)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Color(uiColor: .tertiarySystemGroupedBackground), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(isGenerating)
                }
            }
        }
    }

    private var messagesList: some View {
        VStack(spacing: 10) {
            ForEach(item.aiMessages) { msg in
                telegramBubble(for: msg)
                    .contextMenu {
                        Button {
                            UIPasteboard.general.string = msg.content
                        } label: {
                            Label("复制内容", systemImage: "doc.on.doc")
                        }
                        if !isGenerating {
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

            if isGenerating {
                telegramStreamingBubble
            }
        }
        .padding(.vertical, 4)
    }

    private func telegramBubble(for msg: ChatMessage) -> some View {
        let isUser = msg.role == .user
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: 16,
            bottomLeadingRadius: isUser ? 16 : 4,
            bottomTrailingRadius: isUser ? 4 : 16,
            topTrailingRadius: 16,
            style: .continuous
        )

        return HStack(alignment: .bottom, spacing: 0) {
            if isUser { Spacer(minLength: 44) }

            VStack(alignment: isUser ? .trailing : .leading, spacing: 4) {
                if isUser {
                    Text(msg.content)
                        .font(.system(size: 14.5))
                        .foregroundStyle(SwissEditorialPalette.inkCapsuleText)
                        .textSelection(.enabled)
                } else {
                    markdownText(msg.content)
                        .font(.system(size: 14.5))
                        .foregroundStyle(.primary)
                        .textSelection(.enabled)
                }

                Text(msg.createdAt.formatted(date: .omitted, time: .shortened))
                    .font(.system(size: 10))
                    .foregroundStyle(isUser ? SwissEditorialPalette.inkCapsuleText.opacity(0.70) : .secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                isUser
                    ? AnyShapeStyle(SwissEditorialPalette.inkCapsule)
                    : AnyShapeStyle(SwissEditorialPalette.subtleSurface),
                in: shape
            )

            if !isUser { Spacer(minLength: 44) }
        }
    }

    private var telegramStreamingBubble: some View {
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: 16,
            bottomLeadingRadius: 4,
            bottomTrailingRadius: 16,
            topTrailingRadius: 16,
            style: .continuous
        )

        return HStack {
            VStack(alignment: .leading, spacing: 6) {
                if streamingContent.isEmpty {
                    HStack(spacing: 6) {
                        ProgressView()
                            .controlSize(.small)
                        Text("正在思考...")
                            .font(.system(size: 13.5))
                            .foregroundStyle(.secondary)
                    }
                } else {
                    markdownText(streamingContent)
                        .font(.system(size: 14.5))
                        .foregroundStyle(.primary)
                        .textSelection(.enabled)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(SwissEditorialPalette.subtleSurface, in: shape)

            Spacer(minLength: 44)
        }
    }

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField("向 AI 提问或总结这条内容...", text: $inputText, axis: .vertical)
                .font(.system(size: 14.5))
                .lineLimit(1...4)
                .padding(.horizontal, 13)
                .padding(.vertical, 9)
                .background(SwissEditorialPalette.subtleSurface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .disabled(isGenerating)

            if isGenerating {
                Button {
                    stopGeneration()
                } label: {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(Color.red.opacity(0.88), in: Circle())
                }
                .buttonStyle(.plain)
            } else {
                let canSend = !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                Button {
                    let text = inputText
                    inputText = ""
                    send(text: text)
                } label: {
                    Image(systemName: "paperplane.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(
                            canSend ? Color(red: 0.16, green: 0.67, blue: 0.93) : Color.secondary.opacity(0.35),
                            in: Circle()
                        )
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
            }
        }
    }

    private func markdownText(_ raw: String) -> Text {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        if let attr = try? AttributedString(markdown: raw, options: options) {
            return Text(attr)
        }
        return Text(raw)
    }

    private func send(text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isGenerating else { return }

        guard config.isConfigured else {
            onOpenSettings()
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

    private func stopGeneration() {
        streamTask?.cancel()
    }
}
