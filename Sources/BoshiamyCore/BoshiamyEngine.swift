import Foundation

/// High-speed in-memory Boshiamy lookup engine with recommended-code ranking
/// and dual-layer primary + fallback table support.
public final class BoshiamyEngine: Sendable {
    private static let disambiguationSuffixChars: Set<Character> = ["v", "r", "s", "f"]

    public let primaryTable: ParsedCinTable?
    public let primarySourceName: String?
    public let fallbackTable: ParsedCinTable?
    public let fallbackSourceName: String?

    public init(
        primaryTable: ParsedCinTable? = nil,
        primarySourceName: String? = nil,
        fallbackTable: ParsedCinTable? = nil,
        fallbackSourceName: String? = nil
    ) {
        self.primaryTable = primaryTable
        self.primarySourceName = primarySourceName ?? primaryTable?.tableName
        self.fallbackTable = fallbackTable
        self.fallbackSourceName = fallbackSourceName ?? fallbackTable?.tableName
    }

    public var isReady: Bool {
        primaryTable != nil || fallbackTable != nil
    }

    public var totalUniqueCharacters: Int {
        switch (primaryTable, fallbackTable) {
        case let (p?, f?):
            return Set(p.charToCodes.keys).union(f.charToCodes.keys).count
        case let (p?, nil):
            return p.characterCount
        case let (nil, f?):
            return f.characterCount
        case (nil, nil):
            return 0
        }
    }

    /// Evaluates a user query string:
    /// - Empty/whitespace -> `.empty`
    /// - Pure ASCII Boshiamy keys (a-z, `,`, `.`, `'`, `[`, `]`) -> `.reverseCode(...)`
    /// - Otherwise -> per-character Boshiamy code lookup `.characters([...])`
    public func query(_ rawInput: String) -> QueryOutput {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .empty }

        if isReverseCodeQuery(trimmed) {
            return .reverseCode(reverseLookup(code: trimmed.lowercased()))
        }

        // Extract non-whitespace characters (preserve order; keep duplicates only if user explicitly wants a phrase)
        let chars = trimmed.filter { !$0.isWhitespace }.map { String($0) }
        guard !chars.isEmpty else { return .empty }

        let results = chars.map { lookupCharacter($0) }
        return .characters(results)
    }

    /// Looks up a single character and returns ranked Boshiamy codes.
    public func lookupCharacter(_ character: String) -> CharacterLookupResult {
        let hex = unicodeHex(for: character)

        if let table = primaryTable, let rawCodes = table.charToCodes[character], !rawCodes.isEmpty {
            let ranked = rankCodes(rawCodes, for: character, in: table)
            return CharacterLookupResult(
                character: character,
                unicodeScalarHex: hex,
                codes: ranked,
                sourceLabel: primarySourceName
            )
        }

        if let table = fallbackTable, let rawCodes = table.charToCodes[character], !rawCodes.isEmpty {
            let ranked = rankCodes(rawCodes, for: character, in: table)
            return CharacterLookupResult(
                character: character,
                unicodeScalarHex: hex,
                codes: ranked,
                sourceLabel: fallbackSourceName
            )
        }

        return CharacterLookupResult(
            character: character,
            unicodeScalarHex: hex,
            codes: [],
            sourceLabel: nil
        )
    }

    /// Reverse-looks up an ASCII Boshiamy code to find matching characters in candidate order.
    public func reverseLookup(code rawCode: String, prefixLimit: Int = 12) -> ReverseLookupResult {
        let code = rawCode.lowercased()
        var exactMatches: [String] = []
        var seenExact = Set<String>()

        if let p = primaryTable, let chars = p.codeToChars[code] {
            for ch in chars where seenExact.insert(ch).inserted {
                exactMatches.append(ch)
            }
        }
        if let f = fallbackTable, let chars = f.codeToChars[code] {
            for ch in chars where seenExact.insert(ch).inserted {
                exactMatches.append(ch)
            }
        }

        // Prefix suggestions when typing partial code (length >= 1)
        var prefixResults: [(code: String, characters: [String])] = []
        if let table = primaryTable ?? fallbackTable, !code.isEmpty {
            let matchingKeys = table.codeToChars.keys
                .filter { $0.hasPrefix(code) && $0 != code }
                .sorted { lhs, rhs in
                    if lhs.count != rhs.count { return lhs.count < rhs.count }
                    return lhs < rhs
                }
                .prefix(prefixLimit)

            for key in matchingKeys {
                if let chars = table.codeToChars[key], !chars.isEmpty {
                    prefixResults.append((code: key, characters: Array(chars.prefix(6))))
                }
            }
        }

        return ReverseLookupResult(
            queryCode: code,
            exactMatches: exactMatches,
            prefixMatches: prefixResults
        )
    }

    // MARK: - Ranking Algorithm

    private func rankCodes(_ rawCodes: [String], for character: String, in table: ParsedCinTable) -> [CodeEntry] {
        // Precompute code -> candidateIndex for disambiguation suffix detection
        var rankByCode: [String: Int] = [:]
        var totalByCode: [String: Int] = [:]

        for code in rawCodes {
            let candidates = table.codeToChars[code] ?? []
            let idx = candidates.firstIndex(of: character) ?? 0
            rankByCode[code] = idx
            totalByCode[code] = max(candidates.count, 1)
        }

        struct CandidateMeta {
            let code: String
            let candidateIndex: Int
            let totalCandidates: Int
            let isDisambiguationSuffix: Bool
            let isPureAlpha: Bool

            var isDirectCommit: Bool { candidateIndex == 0 }
        }

        let metas: [CandidateMeta] = rawCodes.map { code in
            let idx = rankByCode[code] ?? 0
            let total = totalByCode[code] ?? 1
            let isSuffix: Bool = {
                guard code.count >= 2, let last = code.last, Self.disambiguationSuffixChars.contains(last) else {
                    return false
                }
                let base = String(code.dropLast())
                if let baseRank = rankByCode[base], baseRank > 0 {
                    return true
                }
                return false
            }()
            let isPureAlpha = code.allSatisfy { $0.isASCII && $0.isLetter }
            return CandidateMeta(
                code: code,
                candidateIndex: idx,
                totalCandidates: total,
                isDisambiguationSuffix: isSuffix,
                isPureAlpha: isPureAlpha
            )
        }

        let sorted = metas.sorted { lhs, rhs in
            // 1. Direct-commit codes (1st candidate, Space commits immediately) always rank above selection codes
            if lhs.isDirectCommit != rhs.isDirectCommit {
                return lhs.isDirectCommit && !rhs.isDirectCommit
            }
            // 2. Fewer keystrokes first (shortest Boshiamy code)
            if lhs.code.count != rhs.code.count {
                return lhs.code.count < rhs.code.count
            }
            // 3. Natural root codes before V/R/S/F disambiguation suffixes of the same length
            if lhs.isDisambiguationSuffix != rhs.isDisambiguationSuffix {
                return !lhs.isDisambiguationSuffix && rhs.isDisambiguationSuffix
            }
            // 4. Pure alphabetic keys before punctuation keys of the same length
            if lhs.isPureAlpha != rhs.isPureAlpha {
                return lhs.isPureAlpha && !rhs.isPureAlpha
            }
            // 5. Better candidate rank (for non-direct-commit entries)
            if lhs.candidateIndex != rhs.candidateIndex {
                return lhs.candidateIndex < rhs.candidateIndex
            }
            // 6. Fewer competing characters sharing the exact same code
            if lhs.totalCandidates != rhs.totalCandidates {
                return lhs.totalCandidates < rhs.totalCandidates
            }
            // 7. Deterministic alphabetical tie-breaker
            return lhs.code < rhs.code
        }

        return sorted.enumerated().map { position, meta in
            let tag: CodeTag
            if !meta.isDirectCommit {
                tag = .needsSelection
            } else if position == 0 {
                tag = meta.code.count <= 2 ? .recommendedBrief : .recommended
            } else if meta.isDisambiguationSuffix {
                tag = .disambiguation
            } else if meta.code.count <= 2 {
                tag = .brief
            } else if meta.code.count == 3 {
                tag = .short
            } else {
                tag = .standard
            }

            return CodeEntry(
                code: meta.code,
                candidateIndex: meta.candidateIndex,
                totalCandidates: meta.totalCandidates,
                isDisambiguationSuffix: meta.isDisambiguationSuffix,
                tag: tag
            )
        }
    }

    // MARK: - Helpers

    private func isReverseCodeQuery(_ text: String) -> Bool {
        guard !text.isEmpty, text.count <= 8 else { return false }
        let allowed: Set<Character> = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ,.'[]")
        let hasLetter = text.contains { $0.isASCII && $0.isLetter }
        return hasLetter && text.allSatisfy { allowed.contains($0) }
    }

    private func unicodeHex(for character: String) -> String {
        character.unicodeScalars
            .map { String(format: "U+%04X", $0.value) }
            .joined(separator: " ")
    }
}
