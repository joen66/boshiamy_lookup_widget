import AppKit
import BoshiamyCore
import Combine
import Foundation
import ServiceManagement
import UniformTypeIdentifiers

@MainActor
final class LookupViewModel: ObservableObject {
    // MARK: - Search & Results
    @Published var query: String = ""
    @Published private(set) var output: QueryOutput = .empty
    @Published var focusTrigger: UUID = UUID()

    // MARK: - Table State
    @Published private(set) var primaryTableInfo: TableSourceInfo?
    @Published private(set) var fallbackTableInfo: TableSourceInfo?
    @Published private(set) var isEngineReady: Bool = false
    @Published private(set) var hasLocalTable: Bool = false
    @Published private(set) var isLoadingTable: Bool = false
    @Published private(set) var loadingMessage: String?
    @Published var errorMessage: String?
    @Published var statusToast: String?

    // MARK: - UI & Settings
    @Published var showSettings: Bool = false
    @Published var uppercaseCodes: Bool {
        didSet { UserDefaults.standard.set(uppercaseCodes, forKey: Keys.uppercaseCodes) }
    }
    @Published var autoSwitchInputSource: Bool {
        didSet { UserDefaults.standard.set(autoSwitchInputSource, forKey: Keys.autoSwitchInputSource) }
    }
    @Published var lookupInputSourceID: String {
        didSet { UserDefaults.standard.set(lookupInputSourceID, forKey: Keys.lookupInputSourceID) }
    }
    @Published private(set) var availableInputSources: [InputSourceOption] = []
    @Published var launchAtLogin: Bool = false
    @Published var hotKeyConfig: HotKeyConfig {
        didSet {
            saveHotKeyConfig(hotKeyConfig)
            applyHotKey()
        }
    }
    @Published private(set) var hotKeyRegistrationFailed: Bool = false
    @Published private(set) var recentHistory: [String]
    @Published private(set) var detectedLocalTables: [DetectedLocalTable] = []
    @Published var customOnlineURLInput: String = ""

    /// Callback provided by AppDelegate for global hotkey trigger & popover control.
    var onHotKeyTriggered: (() -> Void)?
    var onRequestClosePopover: (() -> Void)?
    var onSetPopoverTransient: ((Bool) -> Void)?

    private let tableManager = TableManager()
    private var engine = BoshiamyEngine()
    private var toastTask: Task<Void, Never>?

    private enum Keys {
        static let uppercaseCodes = "boshiamy.uppercaseCodes"
        static let autoSwitchInputSource = "boshiamy.autoSwitchInputSource"
        static let lookupInputSourceID = "boshiamy.lookupInputSourceID"
        static let hotKeyConfig = "boshiamy.hotKeyConfig"
        static let recentHistory = "boshiamy.recentHistory"
    }

    init() {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: Keys.uppercaseCodes) == nil {
            self.uppercaseCodes = true
        } else {
            self.uppercaseCodes = defaults.bool(forKey: Keys.uppercaseCodes)
        }

        if defaults.object(forKey: Keys.autoSwitchInputSource) == nil {
            self.autoSwitchInputSource = true
        } else {
            self.autoSwitchInputSource = defaults.bool(forKey: Keys.autoSwitchInputSource)
        }

        let savedInputID = defaults.string(forKey: Keys.lookupInputSourceID) ?? ""
        self.lookupInputSourceID = savedInputID.isEmpty
            ? (InputSourceManager.shared.defaultZhuyinInputSourceID() ?? "")
            : savedInputID
        self.availableInputSources = InputSourceManager.shared.enabledKeyboardInputSources()

        if let data = defaults.data(forKey: Keys.hotKeyConfig),
           let decoded = try? JSONDecoder().decode(HotKeyConfig.self, from: data) {
            self.hotKeyConfig = decoded
        } else {
            self.hotKeyConfig = .defaultConfig
        }

        self.recentHistory = defaults.stringArray(forKey: Keys.recentHistory) ?? []
        self.launchAtLogin = Self.readLaunchAtLoginState()
    }

    // MARK: - Lifecycle

    func bootstrap() {
        applyHotKey()

        Task {
            let loaded = await tableManager.loadExistingTables()
            let hasLocal = await tableManager.hasLocalTable()
            let customURL = await tableManager.currentCustomOnlineURL()

            applyLoadedTables(loaded, hasLocal: hasLocal)
            customOnlineURLInput = customURL

            // On first run with no table yet, auto-scan OpenVanilla/Rime/Downloads so user can pick in 1 click
            if !loaded.engine.isReady {
                detectedLocalTables = await tableManager.detectLocalMacTables()
            }
        }
    }

    func didOpenPopover() {
        focusTrigger = UUID()
        refreshLaunchAtLoginState()
        refreshInputSources()
    }

    func refreshInputSources() {
        availableInputSources = InputSourceManager.shared.enabledKeyboardInputSources()
        if lookupInputSourceID.isEmpty,
           let defaultZhuyin = InputSourceManager.shared.defaultZhuyinInputSourceID() {
            lookupInputSourceID = defaultZhuyin
        }
    }

    // MARK: - Querying

    func updateQuery(_ newValue: String) {
        if query != newValue {
            query = newValue
        }
        recomputeOutput()
    }

    func clearQuery() {
        query = ""
        output = .empty
        focusTrigger = UUID()
    }

    func selectHistoryItem(_ item: String) {
        showSettings = false
        query = item
        recomputeOutput()
        focusTrigger = UUID()
    }

    func pasteFromClipboard() {
        guard let str = NSPasteboard.general.string(forType: .string)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
            !str.isEmpty else {
            showToast("剪貼簿沒有文字")
            return
        }
        let limited = String(str.prefix(24))
        showSettings = false
        query = limited
        recomputeOutput()
        recordHistoryIfAppropriate(limited)
    }

    func formatCode(_ code: String) -> String {
        uppercaseCodes ? code.uppercased() : code.lowercased()
    }

    func copyToClipboard(_ text: String, toastMessage: String? = nil) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        showToast(toastMessage ?? "已複製 \(text)")
    }

    /// Triggered when pressing Return in the search field.
    func copyPrimaryResult() {
        switch output {
        case .empty:
            return
        case .characters(let results):
            recordHistoryIfAppropriate(query)
            if results.count == 1, let code = results[0].primaryCode {
                let formatted = formatCode(code.code)
                copyToClipboard(formatted, toastMessage: "已複製 \(results[0].character) → \(formatted)")
            } else {
                let joined = results.compactMap { $0.primaryCode }.map { formatCode($0.code) }.joined(separator: " ")
                if !joined.isEmpty {
                    copyToClipboard(joined, toastMessage: "已複製整組字碼：\(joined)")
                }
            }
        case .reverseCode(let reverse):
            if let first = reverse.exactMatches.first {
                copyToClipboard(first, toastMessage: "已複製「\(first)」")
            }
        }
    }

    func openOfficialWebLookup(for character: String) {
        var components = URLComponents(string: "https://boshiamy.com/liuquery.php")
        components?.queryItems = [URLQueryItem(name: "q", value: character)]
        if let url = components?.url {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Table Management

    func openImportPanel() {
        onSetPopoverTransient?(false)

        let panel = NSOpenPanel()
        panel.title = "選擇無蝦米字碼表檔案"
        panel.message = "支援 OpenVanilla / gcin 的 .cin 檔、Rime 的 .dict.yaml 檔或輸入法文字表 (.txt)"
        panel.prompt = "匯入字碼表"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false

        var types: [UTType] = [.plainText]
        if let cinType = UTType(filenameExtension: "cin") { types.append(cinType) }
        if let yamlType = UTType(filenameExtension: "yaml") { types.append(yamlType) }
        if let ymlType = UTType(filenameExtension: "yml") { types.append(ymlType) }
        panel.allowedContentTypes = types

        NSApp.activate(ignoringOtherApps: true)
        let response = panel.runModal()
        onSetPopoverTransient?(true)

        if response == .OK, let url = panel.url {
            importLocalTable(from: url, origin: .localImport)
        }
    }

    func importLocalTable(from url: URL, origin: TableOrigin = .localImport) {
        isLoadingTable = true
        loadingMessage = "正在解析 \(url.lastPathComponent)…"
        errorMessage = nil

        Task {
            do {
                let loaded = try await tableManager.importLocalFile(from: url, origin: origin)
                let hasLocal = await tableManager.hasLocalTable()
                applyLoadedTables(loaded, hasLocal: hasLocal)
                showToast("已匯入本機字表（\(loaded.primary?.characterCount ?? 0) 字）")
            } catch {
                errorMessage = error.localizedDescription
            }
            isLoadingTable = false
            loadingMessage = nil
        }
    }

    func removeLocalTable() {
        Task {
            let loaded = await tableManager.clearLocalImport()
            let hasLocal = await tableManager.hasLocalTable()
            applyLoadedTables(loaded, hasLocal: hasLocal)
            showToast("已移除本機匯入字表")
        }
    }

    func scanLocalTables() {
        Task {
            let found = await tableManager.detectLocalMacTables()
            detectedLocalTables = found
            if found.isEmpty {
                showToast("未在常見輸入法路徑找到 .cin 檔")
            } else {
                showToast("找到 \(found.count) 個本機候選字表")
            }
        }
    }

    func downloadCustomOnlineTable(urlString: String) async {
        isLoadingTable = true
        loadingMessage = "正在從自訂網址下載字碼表…"
        errorMessage = nil

        do {
            let loaded = try await tableManager.downloadOnlineTable(from: urlString)
            let hasLocal = await tableManager.hasLocalTable()
            applyLoadedTables(loaded, hasLocal: hasLocal)
            showToast("線上字碼表已下載並快取（\(loaded.primary?.characterCount ?? 0) 字）")
        } catch {
            errorMessage = error.localizedDescription
        }

        isLoadingTable = false
        loadingMessage = nil
    }

    func clearOnlineCaches() {
        Task {
            let loaded = await tableManager.clearOnlineCaches()
            let hasLocal = await tableManager.hasLocalTable()
            customOnlineURLInput = ""
            applyLoadedTables(loaded, hasLocal: hasLocal)
            showToast("已清除線上快取")
        }
    }

    // MARK: - HotKey & Launch at Login

    func applyHotKey() {
        let ok = GlobalHotKeyManager.shared.register(config: hotKeyConfig) { [weak self] in
            self?.onHotKeyTriggered?()
        }
        hotKeyRegistrationFailed = !ok
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLogin = Self.readLaunchAtLoginState()
            showToast(launchAtLogin ? "已開啟登入時自動啟動" : "已關閉自動啟動")
        } catch {
            launchAtLogin = Self.readLaunchAtLoginState()
            errorMessage = "設定開機自動啟動失敗（請先將 BoshiamyLookup.app 移至「應用程式」資料夾）：\(error.localizedDescription)"
        }
    }

    func refreshLaunchAtLoginState() {
        launchAtLogin = Self.readLaunchAtLoginState()
    }

    private static func readLaunchAtLoginState() -> Bool {
        SMAppService.mainApp.status == .enabled
    }

    // MARK: - Private Helpers

    private func applyLoadedTables(
        _ loaded: (engine: BoshiamyEngine, primary: TableSourceInfo?, fallback: TableSourceInfo?),
        hasLocal: Bool
    ) {
        self.engine = loaded.engine
        self.primaryTableInfo = loaded.primary
        self.fallbackTableInfo = loaded.fallback
        self.isEngineReady = loaded.engine.isReady
        self.hasLocalTable = hasLocal
        recomputeOutput()
    }

    private func recomputeOutput() {
        let result = engine.query(query)
        output = result
        if case let .characters(items) = result,
           items.count <= 4,
           items.contains(where: { $0.isFound }) {
            let normalized = items.map(\.character).joined()
            recordHistoryIfAppropriate(normalized)
        }
    }

    private func recordHistoryIfAppropriate(_ raw: String) {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, cleaned.count <= 6 else { return }
        var list = recentHistory.filter { $0 != cleaned }
        list.insert(cleaned, at: 0)
        if list.count > 12 {
            list = Array(list.prefix(12))
        }
        recentHistory = list
        UserDefaults.standard.set(list, forKey: Keys.recentHistory)
    }

    func clearHistory() {
        recentHistory = []
        UserDefaults.standard.removeObject(forKey: Keys.recentHistory)
    }

    private func saveHotKeyConfig(_ config: HotKeyConfig) {
        if let data = try? JSONEncoder().encode(config) {
            UserDefaults.standard.set(data, forKey: Keys.hotKeyConfig)
        }
    }

    func showToast(_ message: String) {
        toastTask?.cancel()
        statusToast = message
        toastTask = Task {
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            guard !Task.isCancelled else { return }
            statusToast = nil
        }
    }
}
