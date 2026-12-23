import AppKit
import BoshiamyCore
import Carbon.HIToolbox
import SwiftUI

struct SettingsView: View {
    @ObservedObject var viewModel: LookupViewModel
    @State private var isRecordingHotKey = false
    @State private var keyMonitor: Any?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // Section 1: Global Hotkey
                sectionCard(title: "全域喚出快捷鍵", icon: "command") {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("目前快捷鍵")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(viewModel.hotKeyConfig.displayString)
                                .font(.system(size: 13, weight: .bold, design: .monospaced))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.accentColor.opacity(0.15), in: RoundedRectangle(cornerRadius: 6))
                                .foregroundStyle(Color.accentColor)
                        }

                        if viewModel.hotKeyRegistrationFailed {
                            Text("此快捷鍵可能已被系統或其他程式占用，請改選其他組合。")
                                .font(.caption2)
                                .foregroundStyle(.orange)
                        }

                        FlowLayout(spacing: 6) {
                            ForEach(HotKeyConfig.presets, id: \.title) { preset in
                                Button(preset.title) {
                                    stopRecording()
                                    viewModel.hotKeyConfig = preset.config
                                    viewModel.showToast("快捷鍵已切換為 \(preset.config.displayString)")
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .tint(viewModel.hotKeyConfig == preset.config ? .accentColor : nil)
                            }
                        }

                        Button {
                            if isRecordingHotKey {
                                stopRecording()
                            } else {
                                startRecording()
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: isRecordingHotKey ? "record.circle.fill" : "keyboard")
                                    .foregroundStyle(isRecordingHotKey ? .red : .accentColor)
                                Text(isRecordingHotKey ? "請按下任意修飾鍵＋按鍵（按 Esc 取消）…" : "錄製自訂快捷鍵…")
                                    .font(.caption)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(isRecordingHotKey ? Color.red.opacity(0.1) : Color.primary.opacity(0.05))
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }

                // Section 2: Code Table Sources (Hybrid Local + Online Cache)
                sectionCard(title: "字碼表來源（本機＋線上快取）", icon: "books.vertical") {
                    VStack(alignment: .leading, spacing: 9) {
                        if let primary = viewModel.primaryTableInfo {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Text("主要字表：\(primary.displayName)")
                                        .font(.caption.weight(.semibold))
                                        .lineLimit(1)
                                    Spacer()
                                    Text(primary.origin.rawValue)
                                        .font(.caption2)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1.5)
                                        .background(Color.green.opacity(0.15), in: Capsule())
                                        .foregroundStyle(.green)
                                }
                                Text("\(primary.characterCount.formatted()) 字 · \(primary.mappingCount.formatted()) 組字碼")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        if let fallback = viewModel.fallbackTableInfo {
                            Text("備援字庫：\(fallback.displayName)（\(fallback.characterCount.formatted()) 字）")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }

                        HStack(spacing: 6) {
                            Button("匯入本機 .cin…") {
                                viewModel.openImportPanel()
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)

                            Button("偵測本機輸入法") {
                                viewModel.scanLocalTables()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            if viewModel.hasLocalTable {
                                Button("移除本機表") {
                                    viewModel.removeLocalTable()
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }

                        if !viewModel.detectedLocalTables.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("偵測到的本機字碼表（點擊套用）：")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                ForEach(viewModel.detectedLocalTables) { item in
                                    Button {
                                        viewModel.importLocalTable(from: item.url, origin: .localAutoDetected)
                                    } label: {
                                        HStack {
                                            Image(systemName: "doc.text")
                                                .font(.caption)
                                                .foregroundStyle(Color.accentColor)
                                            VStack(alignment: .leading, spacing: 1) {
                                                Text(item.displayName)
                                                    .font(.caption.weight(.medium))
                                                Text(item.sourceDescription)
                                                    .font(.caption2)
                                                    .foregroundStyle(.secondary)
                                            }
                                            Spacer()
                                            Text("套用")
                                                .font(.caption2)
                                                .foregroundStyle(Color.accentColor)
                                        }
                                        .padding(6)
                                        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        Divider()

                        // Custom .cin URL
                        VStack(alignment: .leading, spacing: 4) {
                            Text("自訂線上 .cin 網址（下載後自動離線快取）")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            HStack(spacing: 6) {
                                TextField("https://.../liu.cin", text: $viewModel.customOnlineURLInput)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.caption)
                                Button("下載") {
                                    Task {
                                        await viewModel.downloadCustomOnlineTable(urlString: viewModel.customOnlineURLInput)
                                    }
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .disabled(viewModel.customOnlineURLInput.trimmingCharacters(in: .whitespaces).isEmpty || viewModel.isLoadingTable)
                            }
                        }

                        HStack {
                            Spacer()
                            Button("清除線上快取") {
                                viewModel.clearOnlineCaches()
                            }
                            .font(.caption2)
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                        }
                    }
                }

                // Section 3: Input Method Auto-Switching
                sectionCard(title: "輸入法自動切換", icon: "globe") {
                    VStack(alignment: .leading, spacing: 8) {
                        Toggle("開啟查碼時自動切為注音，離開後切回原輸入法", isOn: $viewModel.autoSwitchInputSource)
                            .font(.caption)
                            .toggleStyle(.switch)
                            .controlSize(.small)

                        if viewModel.autoSwitchInputSource {
                            HStack(spacing: 8) {
                                Text("查碼輸入法")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Picker("", selection: $viewModel.lookupInputSourceID) {
                                    ForEach(viewModel.availableInputSources) { source in
                                        Text(source.localizedName).tag(source.id)
                                    }
                                }
                                .labelsHidden()
                                .pickerStyle(.menu)
                                .controlSize(.small)
                                .frame(maxWidth: 190)
                            }

                            if viewModel.availableInputSources.isEmpty {
                                Text("找不到可用的系統鍵盤輸入法。")
                                    .font(.caption2)
                                    .foregroundStyle(.orange)
                            }
                        }
                    }
                }

                // Section 4: Display & System
                sectionCard(title: "顯示與系統", icon: "slider.horizontal.3") {
                    VStack(alignment: .leading, spacing: 8) {
                        Toggle("字碼以大寫顯示（例如 COX）", isOn: $viewModel.uppercaseCodes)
                            .font(.caption)
                            .toggleStyle(.switch)
                            .controlSize(.small)

                        Toggle(
                            "登入 macOS 時自動啟動",
                            isOn: Binding(
                                get: { viewModel.launchAtLogin },
                                set: { viewModel.setLaunchAtLogin($0) }
                            )
                        )
                        .font(.caption)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                    }
                }
            }
            .padding(12)
        }
        .onDisappear {
            stopRecording()
        }
    }

    // MARK: - Section Card Helper

    @ViewBuilder
    private func sectionCard<Content: View>(
        title: String,
        icon: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: icon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            content()
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.035))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    // MARK: - Custom HotKey Recorder

    private func startRecording() {
        stopRecording()
        isRecordingHotKey = true
        GlobalHotKeyManager.shared.unregister()

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            // Escape cancels recording
            if event.keyCode == 53 {
                stopRecording()
                viewModel.applyHotKey()
                return nil
            }
            let modifiers = HotKeyConfig.carbonModifiers(
                from: event.modifierFlags.intersection([.command, .option, .control, .shift])
            )
            // Require at least one modifier key (Cmd / Opt / Ctrl)
            let hasPrimaryModifier = (modifiers & UInt32(cmdKey | optionKey | controlKey)) != 0
            guard hasPrimaryModifier else {
                NSSound.beep()
                return nil
            }

            let newConfig = HotKeyConfig(keyCode: UInt32(event.keyCode), carbonModifiers: modifiers)
            stopRecording()
            viewModel.hotKeyConfig = newConfig
            viewModel.showToast("已設定自訂快捷鍵：\(newConfig.displayString)")
            return nil
        }
    }

    private func stopRecording() {
        isRecordingHotKey = false
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
    }
}
