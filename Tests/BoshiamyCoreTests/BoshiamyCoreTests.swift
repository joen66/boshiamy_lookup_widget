import XCTest
@testable import BoshiamyCore

final class BoshiamyCoreTests: XCTestCase {
    private let sampleCin = """
    # Sample Boshiamy table
    %ename boshiamy
    %cname 嘸蝦米
    %keyname begin
    a Ａ
    %keyname end
    %chardef begin
    a 對
    d 的
    pdna 的
    vf 無
    vff 無
    vff 舞
    ekl 無
    ekl 撫
    ekl 蕪
    gll 無
    oek 嘸
    ogl 唔
    ogl 嘸
    ogl 吾
    oglv 嘸
    ovff 嘸
    cfa 蝦
    cfa 瑕
    cofu 蝦
    cox 蝦
    mn 米
    mn 迷
    nql 黽
    nql 龜
    nqlv 龜
    nxl 龜
    nxl 媿
    # Duplicate entry to verify deduplication
    vf 無
    %chardef end
    """

    func testCinParserMetadataAndDeduplication() throws {
        let parser = CinParser()
        let table = try parser.parse(text: sampleCin)

        XCTAssertEqual(table.tableName, "嘸蝦米")
        // Verify duplicate "vf 無" was deduplicated
        XCTAssertEqual(table.codeToChars["vf"], ["無"])
        XCTAssertEqual(table.charToCodes["無"]?.filter { $0 == "vf" }.count, 1)
    }

    func testRecommendedCodeRankingForCommonCharacters() throws {
        let parser = CinParser()
        let table = try parser.parse(text: sampleCin)
        let engine = BoshiamyEngine(primaryTable: table)

        // 無: vf (2-key, rank 1/1) should be primary recommendedBrief
        let wu = engine.lookupCharacter("無")
        XCTAssertTrue(wu.isFound)
        XCTAssertEqual(wu.primaryCode?.code, "vf")
        XCTAssertEqual(wu.primaryCode?.tag, .recommendedBrief)
        XCTAssertEqual(wu.codes.map(\.code), ["vf", "gll", "vff", "ekl"])

        // 嘸: oek (3-key, rank 1/1) beats ovff (4-key) and oglv (4-key disambiguation suffix) and ogl (rank 2/3)
        let mo = engine.lookupCharacter("嘸")
        XCTAssertEqual(mo.primaryCode?.code, "oek")
        XCTAssertEqual(mo.primaryCode?.tag, .recommended)
        XCTAssertEqual(mo.codes.map(\.code), ["oek", "ovff", "oglv", "ogl"])
        XCTAssertEqual(mo.codes[2].tag, .disambiguation)
        XCTAssertTrue(mo.codes[2].isDisambiguationSuffix)
        XCTAssertEqual(mo.codes[3].tag, .needsSelection)
        XCTAssertEqual(mo.codes[3].candidateIndex, 1)

        // 蝦: cox (3-key, rank 1/1) ranks before cfa (3-key, rank 1/2) and cofu (4-key)
        let xia = engine.lookupCharacter("蝦")
        XCTAssertEqual(xia.primaryCode?.code, "cox")
        XCTAssertEqual(xia.codes.map(\.code), ["cox", "cfa", "cofu"])

        // 的: d (1-key, rank 1/1) beats pdna (4-key)
        let de = engine.lookupCharacter("的")
        XCTAssertEqual(de.primaryCode?.code, "d")
        XCTAssertEqual(de.primaryCode?.tag, .recommendedBrief)
        XCTAssertEqual(de.codes.last?.tag, .standard)

        // 龜: nxl (3-key, direct commit) beats nqlv (4-key disambiguation) and nql (3-key, rank 2/2)
        let gui = engine.lookupCharacter("龜")
        XCTAssertEqual(gui.primaryCode?.code, "nxl")
        XCTAssertEqual(gui.codes.map(\.code), ["nxl", "nqlv", "nql"])
        XCTAssertEqual(gui.codes[1].tag, .disambiguation)
        XCTAssertEqual(gui.codes[2].tag, .needsSelection)
    }

    func testMultiCharacterAndReverseLookup() throws {
        let parser = CinParser()
        let table = try parser.parse(text: sampleCin)
        let engine = BoshiamyEngine(primaryTable: table)

        // Multi-character query
        if case let .characters(results) = engine.query("無蝦米") {
            XCTAssertEqual(results.map(\.character), ["無", "蝦", "米"])
            XCTAssertEqual(results.compactMap(\.primaryCode?.code), ["vf", "cox", "mn"])
        } else {
            XCTFail("Expected characters query output")
        }

        // Reverse lookup with ASCII code
        if case let .reverseCode(reverse) = engine.query("OGL") {
            XCTAssertEqual(reverse.queryCode, "ogl")
            XCTAssertEqual(reverse.exactMatches, ["唔", "嘸", "吾"])
            XCTAssertTrue(reverse.prefixMatches.contains { $0.code == "oglv" && $0.characters == ["嘸"] })
        } else {
            XCTFail("Expected reverseCode query output")
        }
    }

    func testDualLayerFallbackLookup() throws {
        let parser = CinParser()
        let primary = try parser.parse(text: """
        %ename primary
        %chardef begin
        vf 無
        %chardef end
        """)
        let fallback = try parser.parse(text: """
        %ename fallback
        %chardef begin
        mn 米
        %chardef end
        """)

        let engine = BoshiamyEngine(
            primaryTable: primary,
            primarySourceName: "自訂字表",
            fallbackTable: fallback,
            fallbackSourceName: "萬國擴充"
        )

        let wu = engine.lookupCharacter("無")
        XCTAssertEqual(wu.sourceLabel, "自訂字表")
        XCTAssertEqual(wu.primaryCode?.code, "vf")

        let mi = engine.lookupCharacter("米")
        XCTAssertEqual(mi.sourceLabel, "萬國擴充")
        XCTAssertEqual(mi.primaryCode?.code, "mn")

        let missing = engine.lookupCharacter("龍")
        XCTAssertFalse(missing.isFound)
    }

    func testRimeYamlAndTxtFormats() throws {
        let parser = CinParser()

        let rimeYaml = """
        # Rime dictionary
        ---
        name: liur_custom
        version: "1.0"
        ...
        無\tvf\t100
        蝦\tcox\t90
        """
        let rimeTable = try parser.parse(text: rimeYaml)
        XCTAssertEqual(rimeTable.tableName, "liur_custom")
        XCTAssertEqual(rimeTable.charToCodes["無"], ["vf"])
        XCTAssertEqual(rimeTable.charToCodes["蝦"], ["cox"])

        let ibusTxt = """
        BEGIN_TABLE
        vf\t無\t100
        cox\t蝦\t90
        END_TABLE
        """
        let ibusTable = try parser.parse(text: ibusTxt, fallbackName: "ibus")
        XCTAssertEqual(ibusTable.charToCodes["無"], ["vf"])
        XCTAssertEqual(ibusTable.charToCodes["蝦"], ["cox"])
    }

    func testTableManagerLocalImportAndPersistence() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("BoshiamyTest-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let cinFile = tempDir.appendingPathComponent("custom.cin")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        try sampleCin.write(to: cinFile, atomically: true, encoding: .utf8)

        let manager = TableManager(baseDirectory: tempDir.appendingPathComponent("Store"))
        let imported = try await manager.importLocalFile(from: cinFile)
        XCTAssertNotNil(imported.primary)
        XCTAssertEqual(imported.primary?.origin, .localImport)
        XCTAssertEqual(imported.engine.lookupCharacter("無").primaryCode?.code, "vf")

        // Verify reloads cleanly from disk in a fresh TableManager instance
        let manager2 = TableManager(baseDirectory: tempDir.appendingPathComponent("Store"))
        let reloaded = await manager2.loadExistingTables()
        XCTAssertEqual(reloaded.engine.lookupCharacter("蝦").primaryCode?.code, "cox")
    }
}
