import AppKit
import BoshiamyCore
import SwiftUI
import UniformTypeIdentifiers

struct PopoverRootView: View {
    @ObservedObject var viewModel: LookupViewModel
    @State private var isDropTargeted = false

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                headerBar

                Divider()

                if viewModel.showSettings {
                    SettingsView(viewModel: viewModel)
                } else {
                    mainLookupBody
                }

                Divider()

                footerBar
            }
            .frame(width: 372, height: 430)

            // Drag & drop overlay for .cin / .dict.yaml / .txt import
            if isDropTargeted {
                ZStack {
                    Color.accentColor.opacity(0.14)
                        .background(.ultraThinMaterial)
                    VStack(spacing: 8) {
                        Image(systemName: "arrow.down.doc.fill")
                            .font(.system(size: 32))
                            .foregroundStyle(Color.accentColor)
                        Text("放開即可匯入無蝦米字碼表")
                            .font(.headline)
                        Text("支援 .cin、Rime .dict.yaml、.txt")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(20)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [6]))
                    )
                }
                .transition(.opacity)
            }

            // Floating toast banner
            if let toast = viewModel.statusToast {
                VStack {
                    Spacer()
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                        Text(toast)
                            .font(.caption.weight(.medium))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(.regularMaterial, in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5))
                    .shadow(color: .black.opacity(0.14), radius: 6, y: 2)
                    .padding(.bottom, 40)
                }
                .allowsHitTesting(false)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.16), value: viewModel.statusToast)
        .animation(.easeInOut(duration: 0.14), value: isDropTargeted)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.8)
        )
        .onDrop(of: [UTType.fileURL], isTargeted: $isDropTargeted) { providers in
            handleFileDrop(providers)
        }
    }

    // MARK: - Header Bar

    private var headerBar: some View {
        HStack(spacing: 8) {
            if viewModel.showSettings {
                Button {
                    viewModel.showSettings = false
                    viewModel.didOpenPopover()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                        Text("返回查碼")
                    }
                    .font(.subheadline.weight(.medium))
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)

                Spacer()

                Text("偏好設定")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)

                    FocusSearchField(
                        text: Binding(
                            get: { viewModel.query },
                            set: { viewModel.updateQuery($0) }
                        ),
                        placeholder: "輸入中文字查碼，或輸入英文字根反查…",
                        focusTrigger: viewModel.focusTrigger,
                        onSubmit: { viewModel.copyPrimaryResult() },
                        onEscape: { viewModel.onRequestClosePopover?() }
                    )
                    .frame(height: 22)

                    if !viewModel.query.isEmpty {
                        Button {
                            viewModel.clearQuery()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(.tertiary)
                        }
                        .buttonStyle(.plain)
                        .help("清除輸入")
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color(nsColor: .textBackgroundColor))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                )

                Button {
                    viewModel.pasteFromClipboard()
                } label: {
                    Image(systemName: "doc.on.clipboard")
                        .font(.system(size: 13))
                        .frame(width: 26, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("貼上剪貼簿文字查碼")

                Button {
                    viewModel.showSettings = true
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 13.5))
                        .frame(width: 26, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("偏好設定與字碼表管理 (⌘,)")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    // MARK: - Main Content

    private var mainLookupBody: some View {
        VStack(spacing: 0) {
            // Loading or error strip
            if viewModel.isLoadingTable {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text(viewModel.loadingMessage ?? "載入字碼表中…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color.accentColor.opacity(0.08))
            }

            if let error = viewModel.errorMessage {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .font(.caption)
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button {
                        viewModel.errorMessage = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color.orange.opacity(0.12))
            }

            if !viewModel.isEngineReady && !viewModel.isLoadingTable {
                noTableStateView
            } else {
                ScrollView {
                    ResultCardsView(viewModel: viewModel)
                        .padding(12)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var noTableStateView: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "character.book.closed")
                .font(.system(size: 30))
                .foregroundStyle(.secondary)
            Text("尚未載入無蝦米字碼表")
                .font(.headline)
            Text("請匯入你自己的 .cin / Rime .dict.yaml 字碼表，\n或直接將檔案拖曳到此視窗。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            HStack(spacing: 10) {
                Button("匯入本機 .cin…") {
                    viewModel.openImportPanel()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button("偵測本機輸入法") {
                    viewModel.showSettings = true
                    viewModel.scanLocalTables()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            if !viewModel.detectedLocalTables.isEmpty {
                VStack(spacing: 4) {
                    Text("已偵測到本機字表（點擊立即套用）：")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    ForEach(viewModel.detectedLocalTables.prefix(3)) { item in
                        Button("\(item.displayName)（\(item.sourceDescription)）") {
                            viewModel.importLocalTable(from: item.url, origin: .localAutoDetected)
                        }
                        .buttonStyle(.link)
                        .font(.caption)
                    }
                }
                .padding(.top, 4)
            }

            Button("或在設定中填入自訂線上 .cin 網址 →") {
                viewModel.showSettings = true
            }
            .buttonStyle(.plain)
            .font(.caption2)
            .foregroundStyle(Color.accentColor)
            .padding(.top, 2)

            Spacer()
        }
        .padding(20)
    }

    // MARK: - Footer Bar

    private var footerBar: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(viewModel.isEngineReady ? Color.green : Color.orange)
                .frame(width: 6, height: 6)

            if let primary = viewModel.primaryTableInfo {
                Text("\(primary.origin.rawValue) · \(primary.characterCount.formatted()) 字")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if viewModel.fallbackTableInfo != nil {
                    Text("+擴充")
                        .font(.system(size: 9.5, weight: .medium))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Color.accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 3))
                        .foregroundStyle(Color.accentColor)
                }
            } else {
                Text("未載入字表")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Text(viewModel.hotKeyConfig.displayString)
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 5)
                .padding(.vertical, 1.5)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 4))
                .help("全域喚出快捷鍵（可在設定中修改）")

            Button {
                NSApp.terminate(nil)
            } label: {
                Image(systemName: "power")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("結束無蝦米查碼 (⌘Q)")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(Color(nsColor: .windowBackgroundColor).opacity(0.6))
    }

    // MARK: - Drop Handler

    private func handleFileDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }) else {
            return false
        }
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            let url: URL?
            if let data = item as? Data {
                url = URL(dataRepresentation: data, relativeTo: nil)
            } else {
                url = item as? URL
            }
            guard let fileURL = url else { return }
            Task { @MainActor in
                viewModel.importLocalTable(from: fileURL, origin: .localImport)
            }
        }
        return true
    }
}

// MARK: - IME-Safe Auto-Focus Search Field

/// AppKit NSTextField wrapper that:
/// 1. Reliably takes first responder & selects all text every time the popover opens.
/// 2. Respects CJK IME composition (Zhuyin/Pinyin marked text) without interfering mid-composition.
/// 3. Triggers `onSubmit` on Enter (when not composing) and `onEscape` on Esc.
struct FocusSearchField: NSViewRepresentable {
    @Binding var text: String
    let placeholder: String
    let focusTrigger: UUID
    let onSubmit: () -> Void
    let onEscape: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField()
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = NSFont.systemFont(ofSize: 14, weight: .regular)
        field.placeholderString = placeholder
        field.lineBreakMode = .byTruncatingTail
        field.usesSingleLineMode = true
        field.delegate = context.coordinator
        field.stringValue = text
        return field
    }

    func updateNSView(_ nsView: NSTextField, context: Context) {
        context.coordinator.parent = self

        let isComposing = (nsView.currentEditor() as? NSTextView)?.hasMarkedText() ?? false
        if !isComposing && nsView.stringValue != text {
            nsView.stringValue = text
        }

        if context.coordinator.lastFocusTrigger != focusTrigger {
            context.coordinator.lastFocusTrigger = focusTrigger
            DispatchQueue.main.async {
                guard let window = nsView.window else { return }
                window.makeFirstResponder(nsView)
                if !nsView.stringValue.isEmpty {
                    nsView.currentEditor()?.selectAll(nil)
                }
            }
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: FocusSearchField
        var lastFocusTrigger: UUID?

        init(_ parent: FocusSearchField) {
            self.parent = parent
        }

        func controlTextDidChange(_ obj: Notification) {
            guard let field = obj.object as? NSTextField else { return }
            // Skip mid-composition Zhuyin/Pinyin marked text so lookup stays crisp and flicker-free
            if let editor = field.currentEditor() as? NSTextView, editor.hasMarkedText() {
                return
            }
            let current = field.stringValue
            if parent.text != current {
                parent.text = current
            }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if textView.hasMarkedText() {
                return false
            }
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                parent.onSubmit()
                return true
            }
            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                parent.onEscape()
                return true
            }
            return false
        }
    }
}
