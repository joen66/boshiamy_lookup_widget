import XCTest
@testable import BoshiamyCore

final class CinParserTests: XCTestCase {
    private let parser = CinParser()

    func testCinMetadataPrecedenceAndDeduplication() throws {
        let cinWithCname = """
        # Comment line
        %ename boshiamy
        %cname 嘸蝦米
        %keyname begin
        a Ａ
        %keyname end
        ignored_before_chardef 字
        %chardef begin
        # Inline comment
        malformed_single_token
        VF 無
        vf 無
        vf 舞
        %chardef end
        ignored_after_chardef 龍
        """
        let table = try parser.parse(text: cinWithCname, fallbackName: "Fallback")
        XCTAssertEqual(table.tableName, "嘸蝦米")
        XCTAssertEqual(table.codeToChars["vf"], ["無", "舞"])
        XCTAssertEqual(table.charToCodes["無"], ["vf"])
        XCTAssertEqual(table.mappingCount, 2)
        XCTAssertNil(table.charToCodes["字"])
        XCTAssertNil(table.charToCodes["龍"])

        let cinWithEnameOnly = """
        %ename custom_liu
        %chardef begin
        d 的
        %chardef end
        """
        let table2 = try parser.parse(text: cinWithEnameOnly, fallbackName: "Fallback")
        XCTAssertEqual(table2.tableName, "custom_liu")

        let cinWithNoName = """
        %chardef begin
        d 的
        %chardef end
        """
        let table3 = try parser.parse(text: cinWithNoName, fallbackName: "MyFallback")
        XCTAssertEqual(table3.tableName, "MyFallback")
    }

    func testRimeDictYamlFormat() throws {
        let rimeYaml = """
        # Rime dictionary
        ---
        name: "liur_custom"
        version: "1.0"
        ...
        # comment inside body
        無\tvf\t100
        蝦\tCOX\t90
        bad_non_ascii_code\t中文碼
        single_token
        """
        let table = try parser.parse(text: rimeYaml, fallbackName: "fallback")
        XCTAssertEqual(table.tableName, "liur_custom")
        XCTAssertEqual(table.charToCodes["無"], ["vf"])
        XCTAssertEqual(table.charToCodes["蝦"], ["cox"])
        XCTAssertNil(table.charToCodes["bad_non_ascii_code"])
        XCTAssertEqual(table.mappingCount, 2)
    }

    func testFcitxAndIbusTxtFormats() throws {
        let ibusTxt = """
        ### IBus table
        BEGIN_TABLE
        # comment
        vf\t無\t100
        cox\t蝦\t90
        中文\t無
        END_TABLE
        mn\t米
        """
        let ibusTable = try parser.parse(text: ibusTxt, fallbackName: "ibus")
        XCTAssertEqual(ibusTable.tableName, "ibus")
        XCTAssertEqual(ibusTable.charToCodes["無"], ["vf"])
        XCTAssertEqual(ibusTable.charToCodes["蝦"], ["cox"])
        XCTAssertNil(ibusTable.charToCodes["米"])

        let fcitxTxt = """
        KeyCode=abcdefghijklmnopqrstuvwxyz
        [Data]
        mn 米
        d 的
        """
        let fcitxTable = try parser.parse(text: fcitxTxt, fallbackName: "fcitx")
        XCTAssertEqual(fcitxTable.charToCodes["米"], ["mn"])
        XCTAssertEqual(fcitxTable.charToCodes["的"], ["d"])
    }

    func testPlainPairsAutoOrientation() throws {
        let plain = """
        # Plain text pairs without header
        vf 無
        蝦 cox
        ab cd
        """
        let table = try parser.parse(text: plain, fallbackName: "plain")
        XCTAssertEqual(table.charToCodes["無"], ["vf"])
        XCTAssertEqual(table.charToCodes["蝦"], ["cox"])
        XCTAssertEqual(table.charToCodes["cd"], ["ab"])
    }

    func testEncodingsUTF8BOMUTF16AndBig5() throws {
        let sample = "%ename enc\n%chardef begin\nvf 無\ncox 蝦\n%chardef end\n"

        // UTF-8 with BOM
        var bomData = Data([0xEF, 0xBB, 0xBF])
        bomData.append(sample.data(using: .utf8)!)
        let bomTable = try parser.parse(data: bomData)
        XCTAssertEqual(bomTable.charToCodes["無"], ["vf"])

        // UTF-16
        let utf16Data = sample.data(using: .utf16)!
        let utf16Table = try parser.parse(data: utf16Data)
        XCTAssertEqual(utf16Table.charToCodes["蝦"], ["cox"])

        // Big5 Traditional Chinese
        let big5Raw = CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.big5.rawValue)
        )
        let big5Encoding = String.Encoding(rawValue: big5Raw)
        if let big5Data = sample.data(using: big5Encoding) {
            let big5Table = try parser.parse(data: big5Data)
            XCTAssertEqual(big5Table.charToCodes["無"], ["vf"])
            XCTAssertEqual(big5Table.charToCodes["蝦"], ["cox"])
        }
    }

    func testErrorCasesAndDescriptions() {
        XCTAssertThrowsError(try parser.parse(text: "%chardef begin\n%chardef end\n")) { error in
            XCTAssertEqual(error as? CinParserError, .emptyTable)
            XCTAssertNotNil((error as? LocalizedError)?.errorDescription)
        }

        XCTAssertThrowsError(try parser.parse(text: "name: empty\n...\n# only comment\n")) { error in
            XCTAssertEqual(error as? CinParserError, .emptyTable)
        }

        XCTAssertThrowsError(try parser.parse(text: "BEGIN_TABLE\nEND_TABLE\n")) { error in
            XCTAssertEqual(error as? CinParserError, .emptyTable)
        }

        XCTAssertThrowsError(try parser.parse(text: "# just comments\n\n")) { error in
            XCTAssertEqual(error as? CinParserError, .emptyTable)
        }

        XCTAssertNotNil(CinParserError.unreadableData.errorDescription)
    }
}
