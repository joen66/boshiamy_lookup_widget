import Foundation

/// Pure helper managing recent lookup history deduplication, length filtering, and capacity cap.
public enum LookupHistory {
    public static func record(
        _ rawItem: String,
        into history: [String],
        maxItems: Int = 12,
        maxLength: Int = 6
    ) -> [String] {
        let cleaned = rawItem.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, cleaned.count <= maxLength else {
            return history
        }
        var updated = history.filter { $0 != cleaned }
        updated.insert(cleaned, at: 0)
        if updated.count > maxItems {
            updated = Array(updated.prefix(maxItems))
        }
        return updated
    }
}
