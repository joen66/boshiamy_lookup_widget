import XCTest
@testable import BoshiamyCore

final class BoshiamyCoreTests: XCTestCase {
    private let sampleCin = """
    %ename boshiamy
    %cname 嘸蝦米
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
    ,a 測
    za 測
    zz 測
    q 標
    r 標
    xyz 甲
    xyz 乙
    xyz 丙
    xy 丙
    xy 丁
    xy 戊
    %chardef end
    """

    func testRecommendedCodeRankingAndAllTieBreakers() throws {
        let table = try CinParser().parse(text: sampleCin)
        let engine = BoshiamyEngine(primaryTable: table)

        // 無: vf (2-key, rank 1/1) -> gll (3-key, 1/1) -> vff (3-key, 1/2) -> ekl (3-key, 1/3)
        let wu = engine.lookupCharacter("無")
        XCTAssertTrue(wu.isFound)
        XCTAssertEqual(wu.unicodeScalarHex, "U+7121")
        XCTAssertEqual(wu.primaryCode?.code, "vf")
        XCTAssertEqual(wu.primaryCode?.tag, .recommendedBrief)
        XCTAssertEqual(wu.primaryCode?.keystrokeCount, 2)
        XCTAssertEqual(wu.primaryCode?.formattedCode(uppercase: true), "VF")
        XCTAssertEqual(wu.primaryCode?.formattedCode(uppercase: false), "vf")
        XCTAssertEqual(wu.primaryCode?.id, "vf#0")
        XCTAssertEqual(wu.codes.map(\.code), ["vf", "gll", "vff", "ekl"])
        XCTAssertEqual(wu.alternativeCodes.map(\.code), ["gll", "vff", "ekl"])
        XCTAssertEqual(wu.alternativeCodes.first?.tag, .short)

        // 嘸: oek (3-key) -> ovff (4-key natural) -> oglv (4-key disambiguation suffix) -> ogl (rank 2)
        let mo = engine.lookupCharacter("嘸")
        XCTAssertEqual(mo.primaryCode?.code, "oek")
        XCTAssertEqual(mo.primaryCode?.tag, .recommended)
        XCTAssertEqual(mo.codes.map(\.code), ["oek", "ovff", "oglv", "ogl"])
        XCTAssertEqual(mo.codes[1].tag, .standard)
        XCTAssertEqual(mo.codes[2].tag, .disambiguation)
        XCTAssertTrue(mo.codes[2].isDisambiguationSuffix)
        XCTAssertEqual(mo.codes[3].tag, .needsSelection)
        XCTAssertEqual(mo.codes[3].candidateIndex, 1)

        // 蝦: cox (3-key, 1/1) beats cfa (3-key, 1/2) beats cofu (4-key)
        let xia = engine.lookupCharacter("蝦")
        XCTAssertEqual(xia.codes.map(\.code), ["cox", "cfa", "cofu"])

        // 龜: nxl (3-key direct) beats nqlv (4-key disambiguation) beats nql (3-key rank 2)
        let gui = engine.lookupCharacter("龜")
        XCTAssertEqual(gui.codes.map(\.code), ["nxl", "nqlv", "nql"])

        // 測: pure alpha (za, zz) beats punctuation (,a) of same length, alphabetical tie-breaker za < zz
        let ce = engine.lookupCharacter("測")
        XCTAssertEqual(ce.codes.map(\.code), ["za", "zz", ",a"])
        XCTAssertEqual(ce.codes[0].tag, .recommendedBrief)
        XCTAssertEqual(ce.codes[1].tag, .brief)

        // 標: two 1-key direct codes -> q (.recommendedBrief), r (.brief)
        let biao = engine.lookupCharacter("標")
        XCTAssertEqual(biao.codes.map(\.code), ["q", "r"])
        XCTAssertEqual(biao.codes[1].tag, .brief)

        // 丙: xy (rank 1/3, direct) beats xyz (rank 3/3, needs selection)
        let bing = engine.lookupCharacter("丙")
        XCTAssertEqual(bing.codes.map(\.code), ["xy", "xyz"])
        XCTAssertEqual(bing.codes[1].tag, .needsSelection)
        XCTAssertEqual(bing.codes[1].candidateIndex, 2)

        // 乙: only needsSelection code -> primary is still needsSelection
        let yi = engine.lookupCharacter("乙")
        XCTAssertEqual(yi.primaryCode?.code, "xyz")
        XCTAssertEqual(yi.primaryCode?.tag, .needsSelection)
        XCTAssertEqual(yi.alternativeCodes, [])
    }

    func testCodeTagDisplayLabels() {
        XCTAssertEqual(CodeTag.recommendedBrief.displayLabel(candidateIndex: 0), "最簡建議")
        XCTAssertEqual(CodeTag.recommended.displayLabel(candidateIndex: 0), "建議碼")
        XCTAssertEqual(CodeTag.brief.displayLabel(candidateIndex: 0), "簡碼")
        XCTAssertEqual(CodeTag.short.displayLabel(candidateIndex: 0), "三碼")
        XCTAssertEqual(CodeTag.standard.displayLabel(candidateIndex: 0), "標準碼")
        XCTAssertEqual(CodeTag.disambiguation.displayLabel(candidateIndex: 0), "免選碼")
        XCTAssertEqual(CodeTag.needsSelection.displayLabel(candidateIndex: 1), "選2")
        XCTAssertEqual(CodeTag.needsSelection.displayLabel(candidateIndex: 3), "選4")
    }

    func testQueryRoutingEmptyMultiCharAndReverseLookup() throws {
        let table = try CinParser().parse(text: sampleCin)
        let engine = BoshiamyEngine(primaryTable: table)

        XCTAssertEqual(engine.query(""), .empty)
        XCTAssertEqual(engine.query("   \n\t  "), .empty)

        // Multi-character with embedded spaces
        if case let .characters(results) = engine.query(" 無 蝦 米 ") {
            XCTAssertEqual(results.map(\.character), ["無", "蝦", "米"])
            XCTAssertEqual(results.compactMap(\.primaryCode?.code), ["vf", "cox", "mn"])
        } else {
            XCTFail("Expected .characters")
        }

        // Reverse lookup
        let reverseOut = engine.query("OGL")
        if case let .reverseCode(reverse) = reverseOut {
            XCTAssertEqual(reverse.queryCode, "ogl")
            XCTAssertEqual(reverse.exactMatches, ["唔", "嘸", "吾"])
            XCTAssertEqual(reverse.prefixMatches.count, 1)
            XCTAssertEqual(reverse.prefixMatches[0].code, "oglv")
            XCTAssertEqual(reverse.prefixMatches[0].characters, ["嘸"])

            let identical = ReverseLookupResult(
                queryCode: "ogl",
                exactMatches: ["唔", "嘸", "吾"],
                prefixMatches: [(code: "oglv", characters: ["嘸"])]
            )
            XCTAssertEqual(reverse, identical)
        } else {
            XCTFail("Expected .reverseCode")
        }

        // Pure ASCII longer than 8 chars should NOT be treated as a Boshiamy reverse code
        if case let .characters(results) = engine.query("abcdefghi") {
            XCTAssertEqual(results.count, 9)
        } else {
            XCTFail("Expected long ASCII to fall back to .characters")
        }
    }

    func testDualLayerFallbackAndEngineStatusProperties() throws {
        let emptyEngine = BoshiamyEngine()
        XCTAssertFalse(emptyEngine.isReady)
        XCTAssertEqual(emptyEngine.totalUniqueCharacters, 0)
        XCTAssertFalse(emptyEngine.lookupCharacter("無").isFound)

        let primary = try CinParser().parse(text: "%ename p\n%chardef begin\nvf 無\nmn 米\n%chardef end\n")
        let fallback = try CinParser().parse(text: "%ename f\n%chardef begin\nmn 米\nmn 迷\ncox 蝦\n%chardef end\n")

        let primaryOnly = BoshiamyEngine(primaryTable: primary)
        XCTAssertTrue(primaryOnly.isReady)
        XCTAssertEqual(primaryOnly.totalUniqueCharacters, 2)

        let fallbackOnly = BoshiamyEngine(fallbackTable: fallback)
        XCTAssertTrue(fallbackOnly.isReady)
        XCTAssertEqual(fallbackOnly.totalUniqueCharacters, 3)

        let dual = BoshiamyEngine(
            primaryTable: primary,
            primarySourceName: "自訂字表",
            fallbackTable: fallback,
            fallbackSourceName: "備援字庫"
        )
        XCTAssertEqual(dual.totalUniqueCharacters, 4) // 無, 米, 迷, 蝦

        let wu = dual.lookupCharacter("無")
        XCTAssertEqual(wu.sourceLabel, "自訂字表")
        XCTAssertEqual(wu.primaryCode?.code, "vf")

        let xia = dual.lookupCharacter("蝦")
        XCTAssertEqual(xia.sourceLabel, "備援字庫")
        XCTAssertEqual(xia.primaryCode?.code, "cox")

        // Reverse lookup merges exact matches from primary + fallback without duplicates
        let rev = dual.reverseLookup(code: "mn")
        XCTAssertEqual(rev.exactMatches, ["米", "迷"])

        // Supplementary CJK scalar formatting (U+20000)
        let rare = dual.lookupCharacter("\u{20000}")
        XCTAssertFalse(rare.isFound)
        XCTAssertEqual(rare.unicodeScalarHex, "U+20000")
    }
}
