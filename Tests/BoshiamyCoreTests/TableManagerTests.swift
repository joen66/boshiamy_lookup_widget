import Foundation
import XCTest
@testable import BoshiamyCore

/// Thread-safe mock URLProtocol for deterministic offline testing of `TableManager.downloadOnlineTable`.
private final class MockURLProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    private static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    static func setHandler(_ newHandler: @escaping (URLRequest) throws -> (HTTPURLResponse, Data)) {
        lock.lock()
        handler = newHandler
        lock.unlock()
    }

    static func clearHandler() {
        lock.lock()
        handler = nil
        lock.unlock()
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lock.lock()
        let currentHandler = Self.handler
        Self.lock.unlock()

        guard let currentHandler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }

        do {
            let (response, data) = try currentHandler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

final class TableManagerTests: XCTestCase {
    private var tempRoot: URL!

    override func setUpWithError() throws {
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("TableManagerTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        MockURLProtocol.clearHandler()
        if let tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
    }

    private func makeMockSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        return URLSession(configuration: config)
    }

    func testLocalImportPersistenceAndClear() async throws {
        let sample = "%cname 自訂蝦米\n%chardef begin\nvf 無\ncox 蝦\n%chardef end\n"
        let cinFile = tempRoot.appendingPathComponent("my_liu.cin")
        try sample.write(to: cinFile, atomically: true, encoding: .utf8)

        let storeDir = tempRoot.appendingPathComponent("Store")
        let manager = TableManager(baseDirectory: storeDir)

        let hasLocalBefore = await manager.hasLocalTable()
        XCTAssertFalse(hasLocalBefore)

        let imported = try await manager.importLocalFile(from: cinFile, origin: .localImport)
        XCTAssertEqual(imported.primary?.origin, .localImport)
        XCTAssertEqual(imported.primary?.characterCount, 2)
        XCTAssertEqual(imported.engine.lookupCharacter("無").primaryCode?.code, "vf")

        let hasLocalAfter = await manager.hasLocalTable()
        XCTAssertTrue(hasLocalAfter)

        // Fresh TableManager reloads from disk
        let reloadedManager = TableManager(baseDirectory: storeDir)
        let reloaded = await reloadedManager.loadExistingTables()
        XCTAssertEqual(reloaded.engine.lookupCharacter("蝦").primaryCode?.code, "cox")

        // Clearing local import removes table cleanly
        let cleared = await reloadedManager.clearLocalImport()
        XCTAssertFalse(cleared.engine.isReady)
        let hasLocalAfterClear = await reloadedManager.hasLocalTable()
        XCTAssertFalse(hasLocalAfterClear)
    }

    func testOnlineDownloadCachingAndClearCaches() async throws {
        let remoteCin = "%cname 線上字表\n%chardef begin\nmn 米\nd 的\n%chardef end\n"
        MockURLProtocol.setHandler { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: nil,
                headerFields: nil
            )!
            return (response, remoteCin.data(using: .utf8)!)
        }

        let storeDir = tempRoot.appendingPathComponent("OnlineStore")
        let manager = TableManager(baseDirectory: storeDir, session: makeMockSession())

        let result = try await manager.downloadOnlineTable(from: "https://example.com/custom.cin")
        XCTAssertEqual(result.primary?.origin, .onlineCustomURL)
        XCTAssertEqual(result.primary?.displayName, "線上字表")
        XCTAssertEqual(result.engine.lookupCharacter("米").primaryCode?.code, "mn")

        let savedURL = await manager.currentCustomOnlineURL()
        XCTAssertEqual(savedURL, "https://example.com/custom.cin")

        // Verify reloads offline from cache
        let offlineManager = TableManager(baseDirectory: storeDir)
        let offlineLoaded = await offlineManager.loadExistingTables()
        XCTAssertEqual(offlineLoaded.engine.lookupCharacter("的").primaryCode?.code, "d")

        // Verify clearing online caches removes cached file & URL
        let afterClear = await offlineManager.clearOnlineCaches()
        XCTAssertFalse(afterClear.engine.isReady)
        let clearedURL = await offlineManager.currentCustomOnlineURL()
        XCTAssertEqual(clearedURL, "")
    }

    func testOnlineDownloadErrorHandling() async throws {
        let storeDir = tempRoot.appendingPathComponent("ErrorStore")
        let manager = TableManager(baseDirectory: storeDir, session: makeMockSession())

        // Invalid URL scheme
        do {
            _ = try await manager.downloadOnlineTable(from: "ftp://example.com/liu.cin")
            XCTFail("Expected invalidURL error")
        } catch let err as TableManagerError {
            if case .invalidURL = err {
                XCTAssertNotNil(err.errorDescription)
            } else {
                XCTFail("Unexpected TableManagerError: \(err)")
            }
        }

        // HTTP 404 failure
        MockURLProtocol.setHandler { request in
            let response = HTTPURLResponse(url: request.url!, statusCode: 404, httpVersion: nil, headerFields: nil)!
            return (response, Data())
        }
        do {
            _ = try await manager.downloadOnlineTable(from: "https://example.com/missing.cin")
            XCTFail("Expected downloadFailed error")
        } catch let err as TableManagerError {
            if case .downloadFailed(let code) = err {
                XCTAssertEqual(code, 404)
                XCTAssertNotNil(err.errorDescription)
            } else {
                XCTFail("Unexpected TableManagerError: \(err)")
            }
        }

        // HTTP 200 with invalid/empty table content fails parsing and does not write cache
        MockURLProtocol.setHandler { request in
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, "# empty file\n".data(using: .utf8)!)
        }
        do {
            _ = try await manager.downloadOnlineTable(from: "https://example.com/empty.cin")
            XCTFail("Expected CinParserError.emptyTable")
        } catch let err as CinParserError {
            XCTAssertEqual(err, .emptyTable)
        }
        let cacheURL = await manager.customOnlineCacheURL
        XCTAssertFalse(FileManager.default.fileExists(atPath: cacheURL.path))
    }

    func testPriorityBetweenLocalAndLegacyCaches() async throws {
        let storeDir = tempRoot.appendingPathComponent("PriorityStore")
        let cacheDir = storeDir.appendingPathComponent("Cache", isDirectory: true)
        try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)

        let stdCin = "%cname 標準字表\n%chardef begin\nvf 無\n%chardef end\n"
        let extCin = "%cname 萬國擴充\n%chardef begin\nmn 米\n%chardef end\n"
        try stdCin.write(to: cacheDir.appendingPathComponent("boshiamy.cin"), atomically: true, encoding: .utf8)
        try extCin.write(to: cacheDir.appendingPathComponent("uniliu.cin"), atomically: true, encoding: .utf8)

        let manager = TableManager(baseDirectory: storeDir)
        let loaded = await manager.loadExistingTables()
        XCTAssertEqual(loaded.primary?.origin, .onlineStandard)
        XCTAssertEqual(loaded.fallback?.origin, .onlineExtended)
        XCTAssertEqual(loaded.engine.lookupCharacter("無").sourceLabel, "標準字表")
        XCTAssertEqual(loaded.engine.lookupCharacter("米").sourceLabel, "萬國擴充")

        // Importing a local file promotes it to primary and keeps extended as fallback
        let localFile = tempRoot.appendingPathComponent("local.cin")
        try "%cname 本機優先\n%chardef begin\ncox 蝦\n%chardef end\n".write(
            to: localFile, atomically: true, encoding: .utf8
        )
        let withLocal = try await manager.importLocalFile(from: localFile, origin: .localAutoDetected)
        XCTAssertEqual(withLocal.primary?.origin, .localAutoDetected)
        XCTAssertEqual(withLocal.fallback?.origin, .onlineExtended)
        XCTAssertEqual(withLocal.engine.lookupCharacter("蝦").primaryCode?.code, "cox")
        XCTAssertEqual(withLocal.engine.lookupCharacter("米").primaryCode?.code, "mn")
    }

    func testDetectLocalMacTablesFiltersCorrectly() async throws {
        let ovDir = tempRoot.appendingPathComponent("OpenVanilla", isDirectory: true)
        let rimeDir = tempRoot.appendingPathComponent("Rime", isDirectory: true)
        let dlDir = tempRoot.appendingPathComponent("Downloads", isDirectory: true)
        let missingDir = tempRoot.appendingPathComponent("DoesNotExist", isDirectory: true)

        for dir in [ovDir, rimeDir, dlDir] {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }

        // OpenVanilla: any .cin is relevant; non-.cin ignored
        try "x".write(to: ovDir.appendingPathComponent("custom_table.cin"), atomically: true, encoding: .utf8)
        try "x".write(to: ovDir.appendingPathComponent("notes.txt"), atomically: true, encoding: .utf8)

        // Rime: only Boshiamy-keyword .yaml/.cin/.txt matched
        try "x".write(to: rimeDir.appendingPathComponent("liur.dict.yaml"), atomically: true, encoding: .utf8)
        try "x".write(to: rimeDir.appendingPathComponent("luna_pinyin.dict.yaml"), atomically: true, encoding: .utf8)

        // Downloads: only Boshiamy-keyword files matched; PDFs ignored
        try "x".write(to: dlDir.appendingPathComponent("boshiamy_v7.cin"), atomically: true, encoding: .utf8)
        try "x".write(to: dlDir.appendingPathComponent("boshiamy_manual.pdf"), atomically: true, encoding: .utf8)
        try "x".write(to: dlDir.appendingPathComponent("random.txt"), atomically: true, encoding: .utf8)

        let manager = TableManager(baseDirectory: tempRoot.appendingPathComponent("DetectStore"))
        let found = await manager.detectLocalMacTables(searchLocations: [
            (ovDir, "OpenVanilla 香草輸入法"),
            (rimeDir, "Rime 鼠鬚管"),
            (dlDir, "下載項目"),
            (missingDir, "不存在目錄")
        ])

        XCTAssertEqual(found.map(\.displayName), ["boshiamy_v7.cin", "custom_table.cin", "liur.dict.yaml"])
        XCTAssertEqual(found.first?.sourceDescription, "下載項目")
        XCTAssertEqual(
            found.first?.url.resolvingSymlinksInPath().path,
            dlDir.appendingPathComponent("boshiamy_v7.cin").resolvingSymlinksInPath().path
        )
    }
}
