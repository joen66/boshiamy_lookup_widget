import Foundation

/// Tag describing the role of a Boshiamy code for a character.
public enum CodeTag: String, Sendable, Equatable, Hashable {
    /// Shortest direct-commit code of length 1–2 (一碼/二碼最簡建議)
    case recommendedBrief
    /// Best direct-commit code (建議首選碼)
    case recommended
    /// Alternative 1–2 key brief direct-commit code
    case brief
    /// 3-key direct-commit code
    case short
    /// 4+ key standard root decomposition code
    case standard
    /// V/R/S/F disambiguation code avoiding candidate selection
    case disambiguation
    /// Requires picking a non-first candidate (index >= 1)
    case needsSelection

    public func displayLabel(candidateIndex: Int) -> String {
        switch self {
        case .recommendedBrief:
            return "最簡建議"
        case .recommended:
            return "建議碼"
        case .brief:
            return "簡碼"
        case .short:
            return "三碼"
        case .standard:
            return "標準碼"
        case .disambiguation:
            return "免選碼"
        case .needsSelection:
            return "選\(candidateIndex + 1)"
        }
    }
}

/// A single Boshiamy key sequence that produces a character.
public struct CodeEntry: Sendable, Equatable, Hashable, Identifiable {
    public var id: String { "\(code)#\(candidateIndex)" }

    /// Lowercase normalized key sequence (e.g. "vf", "cofu", "oglv").
    public let code: String
    /// 0-based position in the candidate list for this exact code (0 = space commits directly).
    public let candidateIndex: Int
    /// Total number of characters sharing this exact code.
    public let totalCandidates: Int
    /// Whether this code is a V/R/S/F selection-suffix code for a shorter multi-candidate code.
    public let isDisambiguationSuffix: Bool
    /// Assigned classification tag.
    public let tag: CodeTag

    public var isDirectCommit: Bool { candidateIndex == 0 }
    public var keystrokeCount: Int { code.count }

    public init(
        code: String,
        candidateIndex: Int,
        totalCandidates: Int,
        isDisambiguationSuffix: Bool,
        tag: CodeTag
    ) {
        self.code = code
        self.candidateIndex = candidateIndex
        self.totalCandidates = totalCandidates
        self.isDisambiguationSuffix = isDisambiguationSuffix
        self.tag = tag
    }

    public func formattedCode(uppercase: Bool) -> String {
        uppercase ? code.uppercased() : code.lowercased()
    }
}

/// Origin of a loaded Boshiamy code table.
public enum TableOrigin: String, Sendable, Equatable, Codable {
    case localImport = "本機匯入"
    case localAutoDetected = "本機自動偵測"
    case onlineStandard = "線上標準快取"
    case onlineExtended = "萬國擴充快取"
    case onlineCustomURL = "自訂網址快取"
}

/// Metadata for a loaded code table.
public struct TableSourceInfo: Sendable, Equatable, Codable {
    public let displayName: String
    public let origin: TableOrigin
    public let filePath: String
    public let characterCount: Int
    public let mappingCount: Int
    public let updatedAt: Date

    public init(
        displayName: String,
        origin: TableOrigin,
        filePath: String,
        characterCount: Int,
        mappingCount: Int,
        updatedAt: Date
    ) {
        self.displayName = displayName
        self.origin = origin
        self.filePath = filePath
        self.characterCount = characterCount
        self.mappingCount = mappingCount
        self.updatedAt = updatedAt
    }
}

/// Result of looking up a single character.
public struct CharacterLookupResult: Sendable, Equatable, Identifiable {
    public var id: String { character }

    public let character: String
    public let unicodeScalarHex: String
    public let codes: [CodeEntry]
    public let sourceLabel: String?

    /// Top recommended Boshiamy code (if any codes exist).
    public var primaryCode: CodeEntry? { codes.first }

    /// Remaining alternate codes.
    public var alternativeCodes: [CodeEntry] {
        codes.count > 1 ? Array(codes.dropFirst()) : []
    }

    public var isFound: Bool { !codes.isEmpty }

    public init(
        character: String,
        unicodeScalarHex: String,
        codes: [CodeEntry],
        sourceLabel: String?
    ) {
        self.character = character
        self.unicodeScalarHex = unicodeScalarHex
        self.codes = codes
        self.sourceLabel = sourceLabel
    }
}

/// Result of reverse-looking up an ASCII Boshiamy code (e.g., "vf" -> ["無", ...]).
public struct ReverseLookupResult: Sendable, Equatable {
    public let queryCode: String
    public let exactMatches: [String]
    public let prefixMatches: [(code: String, characters: [String])]

    public static func == (lhs: ReverseLookupResult, rhs: ReverseLookupResult) -> Bool {
        lhs.queryCode == rhs.queryCode &&
        lhs.exactMatches == rhs.exactMatches &&
        lhs.prefixMatches.count == rhs.prefixMatches.count &&
        zip(lhs.prefixMatches, rhs.prefixMatches).allSatisfy {
            $0.code == $1.code && $0.characters == $1.characters
        }
    }

    public init(
        queryCode: String,
        exactMatches: [String],
        prefixMatches: [(code: String, characters: [String])]
    ) {
        self.queryCode = queryCode
        self.exactMatches = exactMatches
        self.prefixMatches = prefixMatches
    }
}

/// Unified query response supporting either character lookup or code reverse-lookup.
public enum QueryOutput: Sendable, Equatable {
    case empty
    case characters([CharacterLookupResult])
    case reverseCode(ReverseLookupResult)
}

/// Parsed in-memory table produced by CinParser.
public struct ParsedCinTable: Sendable {
    public let tableName: String
    /// code (lowercase) -> ordered candidate characters
    public let codeToChars: [String: [String]]
    /// character -> list of codes (in table appearance order, deduplicated)
    public let charToCodes: [String: [String]]
    public let mappingCount: Int

    public var characterCount: Int { charToCodes.count }

    public init(
        tableName: String,
        codeToChars: [String: [String]],
        charToCodes: [String: [String]],
        mappingCount: Int
    ) {
        self.tableName = tableName
        self.codeToChars = codeToChars
        self.charToCodes = charToCodes
        self.mappingCount = mappingCount
    }
}
