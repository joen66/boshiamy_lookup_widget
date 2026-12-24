import Foundation

/// Detected local `.cin` / `.dict.yaml` candidate found on the user's Mac.
public struct DetectedLocalTable: Sendable, Equatable, Identifiable {
    public var id: String { url.path }
    public let url: URL
    public let displayName: String
    public let sourceDescription: String

    public init(url: URL, displayName: String, sourceDescription: String) {
        self.url = url
        self.displayName = displayName
        self.sourceDescription = sourceDescription
    }
}

public enum TableManagerError: Error, LocalizedError {
    case invalidURL(String)
    case downloadFailed(Int)

    public var errorDescription: String? {
        switch self {
        case .invalidURL(let raw):
            return "無效的字碼表網址：\(raw)"
        case .downloadFailed(let status):
            return "下載線上字碼表失敗（HTTP \(status)），請確認網路連線或網址是否正確。"
        }
    }
}

/// Persisted configuration about active local and cached tables.
private struct StoredTableConfig: Codable {
    var localTablePath: String?
    var localTableName: String?
    var localOrigin: TableOrigin?
    var customOnlineURL: String?
}

/// Manages local imported `.cin` / `.dict.yaml` / `.txt` files, auto-detection of OpenVanilla/Rime tables,
/// and user-specified online `.cin` download + persistent caching in Application Support.
/// No copyrighted Boshiamy tables or hardcoded third-party table URLs are bundled.
public actor TableManager {
    private let appSupportDirectory: URL
    private let cacheDirectory: URL
    private let importedDirectory: URL
    private let configFileURL: URL
    private let parser = CinParser()
    private let session: URLSession

    private var config: StoredTableConfig

    public init(baseDirectory: URL? = nil, session: URLSession = .shared) {
        let base: URL
        if let baseDirectory {
            base = baseDirectory
        } else {
            let fm = FileManager.default
            let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? fm.temporaryDirectory
            base = appSupport.appendingPathComponent("BoshiamyLookup", isDirectory: true)
        }

        self.appSupportDirectory = base
        self.cacheDirectory = base.appendingPathComponent("Cache", isDirectory: true)
        self.importedDirectory = base.appendingPathComponent("Imported", isDirectory: true)
        self.configFileURL = base.appendingPathComponent("table_config.json")
        self.session = session

        if let data = try? Data(contentsOf: configFileURL),
           let decoded = try? JSONDecoder().decode(StoredTableConfig.self, from: data) {
            self.config = decoded
        } else {
            self.config = StoredTableConfig()
        }
    }

    public var legacyStandardCacheURL: URL {
        cacheDirectory.appendingPathComponent("boshiamy.cin")
    }

    public var legacyExtendedCacheURL: URL {
        cacheDirectory.appendingPathComponent("uniliu.cin")
    }

    public var customOnlineCacheURL: URL {
        cacheDirectory.appendingPathComponent("custom_online.cin")
    }

    public func currentCustomOnlineURL() -> String {
        config.customOnlineURL ?? ""
    }

    public func hasLocalTable() -> Bool {
        guard let path = config.localTablePath else { return false }
        return FileManager.default.fileExists(atPath: path)
    }

    /// Loads whichever tables are already on disk (local import + cached custom/existing tables).
    /// Returns the constructed engine and active primary/fallback metadata.
    public func loadExistingTables() -> (engine: BoshiamyEngine, primary: TableSourceInfo?, fallback: TableSourceInfo?) {
        var primaryParsed: ParsedCinTable?
        var primaryInfo: TableSourceInfo?
        var fallbackParsed: ParsedCinTable?
        var fallbackInfo: TableSourceInfo?

        // 1. User-imported or auto-detected local table gets highest priority
        if let localPath = config.localTablePath,
           FileManager.default.fileExists(atPath: localPath) {
            let url = URL(fileURLWithPath: localPath)
            if let parsed = try? parser.parse(fileURL: url) {
                primaryParsed = parsed
                primaryInfo = TableSourceInfo(
                    displayName: config.localTableName ?? parsed.tableName,
                    origin: config.localOrigin ?? .localImport,
                    filePath: localPath,
                    characterCount: parsed.characterCount,
                    mappingCount: parsed.mappingCount,
                    updatedAt: fileModifiedDate(url) ?? Date()
                )
            }
        }

        // 2. Cached online table (user custom URL cache, or pre-existing local cache file)
        let cachedPrimaryURL: URL? = {
            if FileManager.default.fileExists(atPath: customOnlineCacheURL.path) {
                return customOnlineCacheURL
            }
            if FileManager.default.fileExists(atPath: legacyStandardCacheURL.path) {
                return legacyStandardCacheURL
            }
            return nil
        }()

        if let onlineURL = cachedPrimaryURL,
           let parsed = try? parser.parse(fileURL: onlineURL) {
            let origin: TableOrigin = (onlineURL == customOnlineCacheURL) ? .onlineCustomURL : .onlineStandard
            let info = TableSourceInfo(
                displayName: parsed.tableName,
                origin: origin,
                filePath: onlineURL.path,
                characterCount: parsed.characterCount,
                mappingCount: parsed.mappingCount,
                updatedAt: fileModifiedDate(onlineURL) ?? Date()
            )
            if primaryParsed == nil {
                primaryParsed = parsed
                primaryInfo = info
            } else if fallbackParsed == nil {
                fallbackParsed = parsed
                fallbackInfo = info
            }
        }

        // 3. Optional pre-existing extended cache if present locally
        if FileManager.default.fileExists(atPath: legacyExtendedCacheURL.path),
           let parsed = try? parser.parse(fileURL: legacyExtendedCacheURL) {
            let info = TableSourceInfo(
                displayName: parsed.tableName,
                origin: .onlineExtended,
                filePath: legacyExtendedCacheURL.path,
                characterCount: parsed.characterCount,
                mappingCount: parsed.mappingCount,
                updatedAt: fileModifiedDate(legacyExtendedCacheURL) ?? Date()
            )
            if primaryParsed == nil {
                primaryParsed = parsed
                primaryInfo = info
            } else {
                fallbackParsed = parsed
                fallbackInfo = info
            }
        }

        let engine = BoshiamyEngine(
            primaryTable: primaryParsed,
            primarySourceName: primaryInfo?.displayName,
            fallbackTable: fallbackParsed,
            fallbackSourceName: fallbackInfo?.displayName
        )
        return (engine, primaryInfo, fallbackInfo)
    }

    /// Imports a user-selected local `.cin` / `.dict.yaml` / `.txt` file into Application Support.
    public func importLocalFile(
        from sourceURL: URL,
        origin: TableOrigin = .localImport
    ) throws -> (engine: BoshiamyEngine, primary: TableSourceInfo?, fallback: TableSourceInfo?) {
        try ensureDirectories()

        let data = try Data(contentsOf: sourceURL)
        let parsed = try parser.parse(
            data: data,
            fallbackName: sourceURL.deletingPathExtension().lastPathComponent
        )

        let ext = sourceURL.pathExtension.isEmpty ? "cin" : sourceURL.pathExtension
        let safeFileName = "user_table.\(ext)"
        let destination = importedDirectory.appendingPathComponent(safeFileName)
        try data.write(to: destination, options: .atomic)

        config.localTablePath = destination.path
        config.localTableName = "\(sourceURL.lastPathComponent) (\(parsed.tableName))"
        config.localOrigin = origin
        saveConfig()

        return loadExistingTables()
    }

    /// Removes the imported local table and falls back to any remaining cached tables.
    public func clearLocalImport() -> (engine: BoshiamyEngine, primary: TableSourceInfo?, fallback: TableSourceInfo?) {
        if let localPath = config.localTablePath {
            try? FileManager.default.removeItem(atPath: localPath)
        }
        config.localTablePath = nil
        config.localTableName = nil
        config.localOrigin = nil
        saveConfig()
        return loadExistingTables()
    }

    /// Downloads and caches a user-provided online `.cin` / `.dict.yaml` / `.txt` table URL.
    public func downloadOnlineTable(
        from urlString: String
    ) async throws -> (engine: BoshiamyEngine, primary: TableSourceInfo?, fallback: TableSourceInfo?) {
        try ensureDirectories()

        let raw = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let targetURL = URL(string: raw),
              let scheme = targetURL.scheme?.lowercased(),
              scheme == "https" || scheme == "http" else {
            throw TableManagerError.invalidURL(raw)
        }

        let data = try await fetchData(from: targetURL)
        // Validate it parses cleanly before overwriting cache
        _ = try parser.parse(data: data, fallbackName: targetURL.deletingPathExtension().lastPathComponent)
        try data.write(to: customOnlineCacheURL, options: .atomic)

        config.customOnlineURL = targetURL.absoluteString
        saveConfig()

        return loadExistingTables()
    }

    /// Clears downloaded online caches (preserves imported local table).
    public func clearOnlineCaches() -> (engine: BoshiamyEngine, primary: TableSourceInfo?, fallback: TableSourceInfo?) {
        try? FileManager.default.removeItem(at: legacyStandardCacheURL)
        try? FileManager.default.removeItem(at: legacyExtendedCacheURL)
        try? FileManager.default.removeItem(at: customOnlineCacheURL)
        config.customOnlineURL = nil
        saveConfig()
        return loadExistingTables()
    }

    /// Scans common macOS input method directories (or custom search directories) for existing Boshiamy `.cin` or Rime `.dict.yaml` files.
    public func detectLocalMacTables(searchLocations customLocations: [(URL, String)]? = nil) -> [DetectedLocalTable] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser

        let searchLocations: [(URL, String)] = customLocations ?? [
            (home.appendingPathComponent("Library/Application Support/OpenVanilla/UserData/TableBased"), "OpenVanilla 香草輸入法"),
            (home.appendingPathComponent("Library/Rime"), "Rime 鼠鬚管"),
            (home.appendingPathComponent("Library/Input Methods"), "使用者輸入法目錄"),
            (URL(fileURLWithPath: "/Library/Input Methods"), "系統輸入法目錄"),
            (home.appendingPathComponent("Downloads"), "下載項目")
        ]

        let keywords = ["liu", "boshiamy", "boshia", "xiami", "蝦米"]
        let validExts: Set<String> = ["cin", "yaml", "txt"]

        var results: [DetectedLocalTable] = []
        var seenPaths = Set<String>()

        for (directory, label) in searchLocations {
            guard fm.fileExists(atPath: directory.path),
                  let items = try? fm.contentsOfDirectory(
                    at: directory,
                    includingPropertiesForKeys: [.isRegularFileKey],
                    options: [.skipsHiddenFiles]
                  ) else {
                continue
            }

            for fileURL in items {
                let ext = fileURL.pathExtension.lowercased()
                let nameLower = fileURL.lastPathComponent.lowercased()
                guard validExts.contains(ext) else { continue }

                let matchesKeyword = keywords.contains { nameLower.contains($0) }
                // For OpenVanilla TableBased, any .cin is relevant; for Downloads/Rime, require Boshiamy keyword
                let isRelevant = (label.contains("OpenVanilla") && ext == "cin") || matchesKeyword
                guard isRelevant else { continue }
                guard seenPaths.insert(fileURL.path).inserted else { continue }

                results.append(
                    DetectedLocalTable(
                        url: fileURL,
                        displayName: fileURL.lastPathComponent,
                        sourceDescription: label
                    )
                )
            }
        }

        return results.sorted { $0.displayName < $1.displayName }
    }

    // MARK: - Private Helpers

    private func fetchData(from url: URL) async throws -> Data {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("BoshiamyLookup-macOS/1.0", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw TableManagerError.downloadFailed(http.statusCode)
        }
        return data
    }

    private func ensureDirectories() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: appSupportDirectory, withIntermediateDirectories: true)
        try fm.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        try fm.createDirectory(at: importedDirectory, withIntermediateDirectories: true)
    }

    private func saveConfig() {
        try? ensureDirectories()
        if let data = try? JSONEncoder().encode(config) {
            try? data.write(to: configFileURL, options: .atomic)
        }
    }

    private func fileModifiedDate(_ url: URL) -> Date? {
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        return attrs?[.modificationDate] as? Date
    }
}
