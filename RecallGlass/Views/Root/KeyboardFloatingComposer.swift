import SwiftUI
import SwiftData

struct KeyboardFloatingComposer: View {
    let onDismiss: () -> Void

    @Environment(\.modelContext) private var modelContext

    @State private var inputText = ""
    @State private var validationMessage: String?
    @State private var showingSessionSheet = false
    @FocusState private var isInputFocused: Bool

    private let importManager = ContentImportManager.shared

    private var canSubmit: Bool {
        !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            Rectangle()
                .fill(.ultraThinMaterial)
                .overlay(AppPalette.canvas.opacity(0.32))
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture {
                    dismissComposer()
                }

            VStack(spacing: 0) {
                Spacer(minLength: 0)

                composerCard
                    .padding(.horizontal, 12)
                    .padding(.bottom, 10)
            }
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
        .sheet(isPresented: $showingSessionSheet) {
            PlatformSessionSheet()
        }
        .onAppear {
            isInputFocused = true
        }
    }

    private var composerCard: some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        return VStack(spacing: 10) {
            Capsule()
                .fill(Color.secondary.opacity(0.32))
                .frame(width: 36, height: 4)
                .padding(.top, 8)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 16)
                        .onEnded { value in
                            if value.translation.height > 36 {
                                dismissComposer()
                            }
                        }
                )

            TextField(
                "粘贴抖音、X、小红书、B站、GitHub 或网页链接...",
                text: $inputText,
                axis: .vertical
            )
            .focused($isInputFocused)
            .lineLimit(2...6)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .font(.body)
            .padding(.horizontal, 16)
            .padding(.vertical, 6)

            if let validationMessage {
                Text(validationMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
            }

            HStack(spacing: 10) {
                PasteButton(payloadType: String.self) { strings in
                    if let first = strings.first {
                        inputText = first
                        validationMessage = nil
                    }
                }
                .buttonBorderShape(.capsule)
                .controlSize(.small)

                Button {
                    isInputFocused = false
                    showingSessionSheet = true
                } label: {
                    Label("登录", systemImage: "person.badge.key")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(AppPalette.subtleSurface, in: Capsule())
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    submitImport()
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(AppPalette.inkCapsuleText)
                        .frame(width: 34, height: 34)
                        .background(AppPalette.inkAccent, in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(!canSubmit)
                .opacity(canSubmit ? 1 : 0.35)
                .accessibilityLabel("解析并归档")
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 12)
        }
        .background(AppPalette.cardSurface, in: shape)
        .overlay(
            shape
                .inset(by: 0.5)
                .stroke(AppPalette.innerHighlight, lineWidth: 0.5)
        )
        .overlay(
            shape.stroke(AppPalette.hairline, lineWidth: 0.75)
        )
        .shadow(color: .black.opacity(0.14), radius: 22, y: 8)
    }

    private func dismissComposer() {
        isInputFocused = false
        onDismiss()
    }

    private func submitImport() {
        let raw = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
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
        dismissComposer()
    }
}
