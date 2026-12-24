import Foundation

public enum CinParserError: Error, LocalizedError, Equatable {
    case unreadableData
    case emptyTable

    public var errorDescription: String? {
        switch self {
        case .unreadableData:
            return "無法解析字碼表文字編碼（支援 UTF-8、UTF-16 與 Big5）。"
        case .emptyTable:
            return "檔案中找不到有效的字碼對應資料（請確認為 .cin、Rime .dict.yaml 或輸入法表格檔）。"
        }
    }
}

/// Parses OpenVanilla/gcin `.cin`, Rime `.dict.yaml`, and IBus/Fcitx `.txt` Boshiamy tables.
public struct CinParser: Sendable {
    public init() {}

    public func parse(fileURL: URL) throws -> ParsedCinTable {
        let data = try Data(contentsOf: fileURL)
        return try parse(data: data, fallbackName: fileURL.deletingPathExtension().lastPathComponent)
    }

    public func parse(data: Data, fallbackName: String = "Boshiamy") throws -> ParsedCinTable {
        guard let text = decodeText(data) else {
            throw CinParserError.unreadableData
        }
        return try parse(text: text, fallbackName: fallbackName)
    }

    public func parse(text: String, fallbackName: String = "Boshiamy") throws -> ParsedCinTable {
        let format = detectFormat(text)
        switch format {
        case .cin:
            return try parseCinFormat(text: text, fallbackName: fallbackName)
        case .rimeDictYaml:
            return try parseRimeYamlFormat(text: text, fallbackName: fallbackName)
        case .fcitxOrIbusTxt:
            return try parseTableTxtFormat(text: text, fallbackName: fallbackName)
        case .plainPairs:
            return try parsePlainPairs(text: text, fallbackName: fallbackName)
        }
    }

    // MARK: - Format Detection

    private enum TableFormat {
        case cin
        case rimeDictYaml
        case fcitxOrIbusTxt
        case plainPairs
    }

    private func detectFormat(_ text: String) -> TableFormat {
        // Inspect the first ~4KB for header markers
        let sample = String(text.prefix(4096))
        if sample.contains("%chardef") || sample.contains("%keyname") || sample.contains("%ename") {
            return .cin
        }
        if sample.contains("BEGIN_TABLE") || sample.contains("[Data]") {
            return .fcitxOrIbusTxt
        }
        if sample.contains("name:") && sample.contains("...") {
            return .rimeDictYaml
        }
        return .plainPairs
    }

    // MARK: - .cin Parser

    private func parseCinFormat(text: String, fallbackName: String) throws -> ParsedCinTable {
        var cname: String?
        var ename: String?
        var inCharDef = false

        var codeToChars: [String: [String]] = [:]
        var charToCodes: [String: [String]] = [:]
        var seenPairs = Set<String>()
        var mappingCount = 0

        codeToChars.reserveCapacity(16_384)
        charToCodes.reserveCapacity(16_384)
        seenPairs.reserveCapacity(32_768)

        text.enumerateLines { rawLine, _ in
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.hasPrefix("#") {
                return
            }

            if line.hasPrefix("%") {
                let lower = line.lowercased()
                if lower.hasPrefix("%chardef") {
                    if lower.contains("begin") {
                        inCharDef = true
                    } else if lower.contains("end") {
                        inCharDef = false
                    }
                } else if lower.hasPrefix("%cname") {
                    let value = line.dropFirst(6).trimmingCharacters(in: .whitespaces)
                    if !value.isEmpty { cname = value }
                } else if lower.hasPrefix("%ename") {
                    let value = line.dropFirst(6).trimmingCharacters(in: .whitespaces)
                    if !value.isEmpty { ename = value }
                }
                return
            }

            guard inCharDef else { return }
            guard let (rawCode, char) = splitTwoTokens(line) else { return }
            let code = rawCode.lowercased()
            insertPair(
                code: code,
                character: char,
                codeToChars: &codeToChars,
                charToCodes: &charToCodes,
                seenPairs: &seenPairs,
                mappingCount: &mappingCount
            )
        }

        guard mappingCount > 0 else {
            throw CinParserError.emptyTable
        }

        let resolvedName = cname ?? ename ?? fallbackName
        return ParsedCinTable(
            tableName: resolvedName,
            codeToChars: codeToChars,
            charToCodes: charToCodes,
            mappingCount: mappingCount
        )
    }

    // MARK: - Rime .dict.yaml Parser (`char\tcode[\tweight]`)

    private func parseRimeYamlFormat(text: String, fallbackName: String) throws -> ParsedCinTable {
        var name: String?
        var inBody = false

        var codeToChars: [String: [String]] = [:]
        var charToCodes: [String: [String]] = [:]
        var seenPairs = Set<String>()
        var mappingCount = 0

        text.enumerateLines { rawLine, _ in
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.hasPrefix("#") {
                return
            }
            if !inBody {
                if line == "..." {
                    inBody = true
                } else if line.hasPrefix("name:") {
                    let val = line.dropFirst(5).trimmingCharacters(in: .whitespaces.union(.init(charactersIn: "\"'")))
                    if !val.isEmpty { name = val }
                }
                return
            }

            guard let (char, rawCode) = splitTwoTokens(line) else { return }
            let code = rawCode.lowercased()
            // Validate code looks like ASCII input keys rather than reversed
            guard code.allSatisfy({ $0.isASCII }) else { return }
            insertPair(
                code: code,
                character: char,
                codeToChars: &codeToChars,
                charToCodes: &charToCodes,
                seenPairs: &seenPairs,
                mappingCount: &mappingCount
            )
        }

        guard mappingCount > 0 else {
            throw CinParserError.emptyTable
        }

        return ParsedCinTable(
            tableName: name ?? fallbackName,
            codeToChars: codeToChars,
            charToCodes: charToCodes,
            mappingCount: mappingCount
        )
    }

    // MARK: - Fcitx / IBus `.txt` Table Parser (`code char [freq]`)

    private func parseTableTxtFormat(text: String, fallbackName: String) throws -> ParsedCinTable {
        var inBody = false
        var codeToChars: [String: [String]] = [:]
        var charToCodes: [String: [String]] = [:]
        var seenPairs = Set<String>()
        var mappingCount = 0

        text.enumerateLines { rawLine, _ in
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix("###") {
                return
            }
            if line == "BEGIN_TABLE" || line == "[Data]" {
                inBody = true
                return
            }
            if line == "END_TABLE" {
                inBody = false
                return
            }
            guard inBody else { return }
            guard let (rawCode, char) = splitTwoTokens(line) else { return }
            let code = rawCode.lowercased()
            guard code.allSatisfy({ $0.isASCII }) else { return }
            insertPair(
                code: code,
                character: char,
                codeToChars: &codeToChars,
                charToCodes: &charToCodes,
                seenPairs: &seenPairs,
                mappingCount: &mappingCount
            )
        }

        guard mappingCount > 0 else {
            throw CinParserError.emptyTable
        }

        return ParsedCinTable(
            tableName: fallbackName,
            codeToChars: codeToChars,
            charToCodes: charToCodes,
            mappingCount: mappingCount
        )
    }

    // MARK: - Fallback Plain Pair Parser (`code char`)

    private func parsePlainPairs(text: String, fallbackName: String) throws -> ParsedCinTable {
        var codeToChars: [String: [String]] = [:]
        var charToCodes: [String: [String]] = [:]
        var seenPairs = Set<String>()
        var mappingCount = 0

        text.enumerateLines { rawLine, _ in
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.hasPrefix("#") { return }
            guard let (first, second) = splitTwoTokens(line) else { return }
            let code: String
            let char: String
            if first.allSatisfy({ $0.isASCII }) && !second.allSatisfy({ $0.isASCII }) {
                code = first.lowercased()
                char = second
            } else if second.allSatisfy({ $0.isASCII }) && !first.allSatisfy({ $0.isASCII }) {
                code = second.lowercased()
                char = first
            } else {
                code = first.lowercased()
                char = second
            }
            insertPair(
                code: code,
                character: char,
                codeToChars: &codeToChars,
                charToCodes: &charToCodes,
                seenPairs: &seenPairs,
                mappingCount: &mappingCount
            )
        }

        guard mappingCount > 0 else {
            throw CinParserError.emptyTable
        }

        return ParsedCinTable(
            tableName: fallbackName,
            codeToChars: codeToChars,
            charToCodes: charToCodes,
            mappingCount: mappingCount
        )
    }

    // MARK: - Helpers

    private func splitTwoTokens(_ line: String) -> (String, String)? {
        var idx = line.startIndex
        while idx < line.endIndex && !line[idx].isWhitespace {
            idx = line.index(after: idx)
        }
        guard idx > line.startIndex, idx < line.endIndex else { return nil }
        let first = String(line[line.startIndex..<idx])

        var secondStart = idx
        while secondStart < line.endIndex && line[secondStart].isWhitespace {
            secondStart = line.index(after: secondStart)
        }
        guard secondStart < line.endIndex else { return nil }

        var secondEnd = secondStart
        while secondEnd < line.endIndex && !line[secondEnd].isWhitespace {
            secondEnd = line.index(after: secondEnd)
        }
        let second = String(line[secondStart..<secondEnd])
        guard !first.isEmpty, !second.isEmpty else { return nil }
        return (first, second)
    }

    private func insertPair(
        code: String,
        character: String,
        codeToChars: inout [String: [String]],
        charToCodes: inout [String: [String]],
        seenPairs: inout Set<String>,
        mappingCount: inout Int
    ) {
        let pairKey = "\(code)\u{0000}\(character)"
        guard seenPairs.insert(pairKey).inserted else { return }

        codeToChars[code, default: []].append(character)
        charToCodes[character, default: []].append(code)
        mappingCount += 1
    }

    private func decodeText(_ data: Data) -> String? {
        // 1. UTF-8 with BOM
        if data.count >= 3 && data[0] == 0xEF && data[1] == 0xBB && data[2] == 0xBF {
            if let str = String(data: data.dropFirst(3), encoding: .utf8) {
                return str
            }
        }
        // 2. UTF-16 with explicit BOM (FE FF or FF FE)
        if data.count >= 2 && ((data[0] == 0xFE && data[1] == 0xFF) || (data[0] == 0xFF && data[1] == 0xFE)) {
            if let utf16 = String(data: data, encoding: .utf16) {
                return utf16
            }
        }
        // 3. Plain UTF-8
        if let utf8 = String(data: data, encoding: .utf8) {
            return utf8
        }
        // 4. Big5 / Big5-HKSCS (common for legacy Traditional Chinese .cin tables)
        let big5HKSCS = CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.big5_HKSCS_1999.rawValue)
        )
        if let big5 = String(data: data, encoding: String.Encoding(rawValue: big5HKSCS)) {
            return big5
        }
        let plainBig5 = CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.big5.rawValue)
        )
        if let big5 = String(data: data, encoding: String.Encoding(rawValue: plainBig5)) {
            return big5
        }
        // 5. Fallback UTF-16 without BOM only if data contains NUL bytes typical of UTF-16
        if data.contains(0x00) {
            return String(data: data, encoding: .utf16)
        }
        return nil
    }
}
