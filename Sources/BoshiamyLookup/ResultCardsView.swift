import BoshiamyCore
import SwiftUI

struct ResultCardsView: View {
    @ObservedObject var viewModel: LookupViewModel

    var body: some View {
        switch viewModel.output {
        case .empty:
            emptyHomeView
        case .characters(let results):
            if results.count == 1, let single = results.first {
                SingleCharacterHeroCard(result: single, viewModel: viewModel)
            } else {
                MultiCharacterResultsView(results: results, viewModel: viewModel)
            }
        case .reverseCode(let reverse):
            ReverseLookupCard(result: reverse, viewModel: viewModel)
        }
    }

    // MARK: - Empty State & Recent History

    private var emptyHomeView: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !viewModel.recentHistory.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("最近查詢")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("清除") {
                            viewModel.clearHistory()
                        }
                        .font(.caption2)
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                    }

                    FlowLayout(spacing: 6) {
                        ForEach(viewModel.recentHistory, id: \.self) { item in
                            Button {
                                viewModel.selectHistoryItem(item)
                            } label: {
                                Text(item)
                                    .font(.system(size: 13.5, weight: .medium))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("快速上手")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                TipRow(icon: "character.textbox", text: "輸入單字（如「蝦」、「無」）立即顯示最簡建議字碼與完整拆碼")
                TipRow(icon: "text.word.spacing", text: "支援一次貼上多個字或詞彙，逐字列出建議碼")
                TipRow(icon: "keyboard", text: "輸入英文字碼（如 vf、cox）可反查對應的候選字")
                TipRow(icon: "return", text: "按下 Enter 直接複製建議字碼，點擊任一字碼也能即時複製")
                TipRow(icon: "square.and.arrow.down", text: "將你自己的 .cin 檔直接拖曳到此視窗即可切換字庫")
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(0.035))
            )
        }
    }
}

// MARK: - Single Character Hero View

private struct SingleCharacterHeroCard: View {
    let result: CharacterLookupResult
    @ObservedObject var viewModel: LookupViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if result.isFound, let primary = result.primaryCode {
                // Hero card: giant character + primary recommended code
                HStack(alignment: .center, spacing: 14) {
                    VStack(spacing: 3) {
                        Text(result.character)
                            .font(.system(size: 50, weight: .regular))
                            .frame(width: 74, height: 74)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Color(nsColor: .controlBackgroundColor))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(Color.primary.opacity(0.1), lineWidth: 1)
                            )
                            .onTapGesture {
                                viewModel.copyToClipboard(result.character, toastMessage: "已複製「\(result.character)」")
                            }
                            .help("點擊複製文字")

                        Text(result.unicodeScalarHex)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }

                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 6) {
                            Text(primary.tag.displayLabel(candidateIndex: primary.candidateIndex))
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.accentColor.opacity(0.16), in: Capsule())
                                .foregroundStyle(Color.accentColor)

                            Text("\(primary.keystrokeCount) 碼")
                                .font(.caption2)
                                .foregroundStyle(.secondary)

                            if primary.isDirectCommit {
                                Text("空白直出")
                                    .font(.caption2)
                                    .foregroundStyle(.green)
                            } else {
                                Text("第 \(primary.candidateIndex + 1) 候選")
                                    .font(.caption2)
                                    .foregroundStyle(.orange)
                            }
                        }

                        // Primary code keycap button
                        Button {
                            let formatted = viewModel.formatCode(primary.code)
                            viewModel.copyToClipboard(formatted, toastMessage: "已複製 \(result.character) → \(formatted)")
                        } label: {
                            HStack(spacing: 8) {
                                Text(viewModel.formatCode(primary.code))
                                    .font(.system(size: 28, weight: .bold, design: .monospaced))
                                    .tracking(2)
                                Image(systemName: "doc.on.doc")
                                    .font(.system(size: 13, weight: .medium))
                                    .opacity(0.75)
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .background(
                                LinearGradient(
                                    colors: [Color.accentColor, Color.accentColor.opacity(0.82)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                            )
                            .shadow(color: Color.accentColor.opacity(0.24), radius: 4, y: 2)
                        }
                        .buttonStyle(.plain)
                        .help("點擊複製建議字碼（或直接按 Enter）")

                        if primary.totalCandidates > 1 && primary.isDirectCommit {
                            Text("同碼共 \(primary.totalCandidates) 字，此字排第 1 順位")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        } else if primary.totalCandidates == 1 {
                            Text("唯一對應字，無重碼")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.primary.opacity(0.035))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                )

                // Alternative / complete codes section
                if !result.alternativeCodes.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("其他可用拆碼（點擊複製）")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)

                        FlowLayout(spacing: 7) {
                            ForEach(result.alternativeCodes) { entry in
                                CodeChipButton(entry: entry, viewModel: viewModel)
                            }
                        }
                    }
                    .padding(.top, 2)
                }

                // Metadata + Official link row
                HStack {
                    if let source = result.sourceLabel {
                        Label(source, systemImage: "books.vertical")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        viewModel.openOfficialWebLookup(for: result.character)
                    } label: {
                        HStack(spacing: 3) {
                            Text("官方線上查字")
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 9))
                        }
                        .font(.caption2)
                        .foregroundStyle(Color.accentColor)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 4)
            } else {
                notFoundCard(for: result)
            }
        }
    }

    private func notFoundCard(for result: CharacterLookupResult) -> some View {
        VStack(spacing: 10) {
            Text(result.character)
                .font(.system(size: 44))
            Text("在目前字表中找不到「\(result.character)」的字碼")
                .font(.subheadline.weight(.medium))
            Text(result.unicodeScalarHex)
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                Button("更換字碼表…") {
                    viewModel.showSettings = true
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button("開啟官方線上查字 ↗") {
                    viewModel.openOfficialWebLookup(for: result.character)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(0.035))
        )
    }
}

// MARK: - Multi-Character Batch Results

private struct MultiCharacterResultsView: View {
    let results: [CharacterLookupResult]
    @ObservedObject var viewModel: LookupViewModel

    private var combinedCodes: String {
        results.compactMap(\.primaryCode)
            .map { viewModel.formatCode($0.code) }
            .joined(separator: " ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Combined copy bar
            if !combinedCodes.isEmpty {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("整組建議字碼")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text(combinedCodes)
                            .font(.system(size: 13.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(Color.accentColor)
                            .lineLimit(2)
                    }
                    Spacer()
                    Button {
                        viewModel.copyToClipboard(combinedCodes, toastMessage: "已複製整組字碼")
                    } label: {
                        Label("複製", systemImage: "doc.on.doc")
                            .font(.caption)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.accentColor.opacity(0.08))
                )
            }

            // Per-character compact rows
            ForEach(Array(results.enumerated()), id: \.offset) { _, item in
                HStack(alignment: .center, spacing: 10) {
                    Text(item.character)
                        .font(.system(size: 24, weight: .medium))
                        .frame(width: 38, height: 38)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color(nsColor: .controlBackgroundColor))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                        )
                        .onTapGesture {
                            viewModel.updateQuery(item.character)
                        }
                        .help("點擊單獨檢視「\(item.character)」")

                    if let primary = item.primaryCode {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Button {
                                    let formatted = viewModel.formatCode(primary.code)
                                    viewModel.copyToClipboard(formatted, toastMessage: "已複製 \(item.character) → \(formatted)")
                                } label: {
                                    Text(viewModel.formatCode(primary.code))
                                        .font(.system(size: 14, weight: .bold, design: .monospaced))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                }
                                .buttonStyle(.plain)

                                Text(primary.tag.displayLabel(candidateIndex: primary.candidateIndex))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }

                            if !item.alternativeCodes.isEmpty {
                                HStack(spacing: 5) {
                                    ForEach(item.alternativeCodes.prefix(5)) { alt in
                                        Button {
                                            let formatted = viewModel.formatCode(alt.code)
                                            viewModel.copyToClipboard(formatted, toastMessage: "已複製 \(formatted)")
                                        } label: {
                                            HStack(spacing: 2) {
                                                Text(viewModel.formatCode(alt.code))
                                                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                                                if !alt.isDirectCommit {
                                                    Text("選\(alt.candidateIndex + 1)")
                                                        .font(.system(size: 9))
                                                        .foregroundStyle(.orange)
                                                }
                                            }
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 2)
                                            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 4))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    } else {
                        Text("查無字碼")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()
                }
                .padding(8)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Color.primary.opacity(0.03))
                )
            }
        }
    }
}

// MARK: - Reverse Lookup Card (ASCII code -> Characters)

private struct ReverseLookupCard: View {
    let result: ReverseLookupResult
    @ObservedObject var viewModel: LookupViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("字碼反查", systemImage: "keyboard")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(viewModel.formatCode(result.queryCode))
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(Color.accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 5))
                    .foregroundStyle(Color.accentColor)
            }

            if result.exactMatches.isEmpty {
                Text("無完全符合「\(viewModel.formatCode(result.queryCode))」的字元")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 4)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text("完全符合（依候選順位，點擊複製／檢視全碼）")
                        .font(.caption2)
                        .foregroundStyle(.secondary)

                    FlowLayout(spacing: 8) {
                        ForEach(Array(result.exactMatches.enumerated()), id: \.offset) { idx, ch in
                            Button {
                                viewModel.copyToClipboard(ch, toastMessage: "已複製「\(ch)」")
                            } label: {
                                HStack(spacing: 4) {
                                    Text("\(idx + 1)")
                                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                                        .foregroundStyle(idx == 0 ? .white : .secondary)
                                        .frame(width: 16, height: 16)
                                        .background(
                                            idx == 0 ? Color.accentColor : Color.primary.opacity(0.08),
                                            in: Circle()
                                        )
                                    Text(ch)
                                        .font(.system(size: 20))
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(Color(nsColor: .controlBackgroundColor))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .strokeBorder(idx == 0 ? Color.accentColor.opacity(0.5) : Color.primary.opacity(0.1), lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("查詢「\(ch)」的所有拆碼") {
                                    viewModel.updateQuery(ch)
                                }
                                Button("複製「\(ch)」") {
                                    viewModel.copyToClipboard(ch)
                                }
                            }
                        }
                    }
                }
            }

            if !result.prefixMatches.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    Text("相關延伸碼")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)

                    ForEach(result.prefixMatches, id: \.code) { item in
                        HStack(spacing: 8) {
                            Text(viewModel.formatCode(item.code))
                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                .foregroundStyle(Color.accentColor)
                                .frame(width: 54, alignment: .leading)

                            HStack(spacing: 6) {
                                ForEach(item.characters, id: \.self) { ch in
                                    Button(ch) {
                                        viewModel.updateQuery(ch)
                                    }
                                    .buttonStyle(.plain)
                                    .font(.system(size: 15))
                                }
                            }
                            Spacer()
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
        }
    }
}

// MARK: - Code Chip Button & Helpers

private struct CodeChipButton: View {
    let entry: CodeEntry
    @ObservedObject var viewModel: LookupViewModel

    private var badgeTint: Color {
        switch entry.tag {
        case .recommendedBrief, .recommended:
            return .accentColor
        case .disambiguation:
            return .teal
        case .needsSelection:
            return .orange
        case .brief, .short, .standard:
            return .secondary
        }
    }

    var body: some View {
        Button {
            let formatted = viewModel.formatCode(entry.code)
            viewModel.copyToClipboard(formatted, toastMessage: "已複製 \(formatted)")
        } label: {
            HStack(spacing: 5) {
                Text(viewModel.formatCode(entry.code))
                    .font(.system(size: 13.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.primary)

                Text(entry.tag.displayLabel(candidateIndex: entry.candidateIndex))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(badgeTint)
                    .padding(.horizontal, 4.5)
                    .padding(.vertical, 1.5)
                    .background(badgeTint.opacity(0.14), in: Capsule())
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.1), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .help(entry.isDirectCommit ? "點擊複製 \(viewModel.formatCode(entry.code))" : "同碼第 \(entry.candidateIndex + 1) 候選字，點擊複製")
    }
}

private struct TipRow: View {
    let icon: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon)
                .font(.caption)
                .foregroundStyle(Color.accentColor)
                .frame(width: 16)
                .padding(.top, 1)
            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Native macOS 13+ wrapping flow layout for code chips and history items.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? 340
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0

        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }

        return CGSize(width: maxWidth, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
