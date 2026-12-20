import Foundation

/// Diacritic- and case-insensitive multi-token search engine with weighted
/// relevance ranking across titles, tags, OCR text, notes, and URLs.
public enum SearchEngine {
    public static func tokenize(_ query: String) -> [String] {
        normalize(query)
            .split(whereSeparator: { $0.isWhitespace || $0.isPunctuation && $0 != "-" && $0 != "." && $0 != "/" })
            .map(String.init)
            .filter { !$0.isEmpty }
    }

    public static func filterAndRank(
        _ items: [SnapItem],
        query: String,
        tags: [TagCategory] = []
    ) -> [SnapItem] {
        let tokens = tokenize(query)
        guard !tokens.isEmpty else { return items }
        let tagNames = Dictionary(uniqueKeysWithValues: tags.map { ($0.id, normalize($0.name)) })

        var scored: [(item: SnapItem, score: Int)] = []
        scored.reserveCapacity(items.count)

        for item in items {
            let title = normalize(item.title)
            let tag = item.tagID.flatMap { tagNames[$0] } ?? ""
            let ocr = normalize(item.ocrText)
            let body = normalize(item.body)
            let url = normalize(item.webURLString ?? "")
            let domain = normalize(item.displayDomain ?? "")

            var totalScore = 0
            var matchedAll = true

            for token in tokens {
                var tokenScore = 0
                if title.contains(token) { tokenScore += title.hasPrefix(token) ? 120 : 80 }
                if tag.contains(token) { tokenScore += 70 }
                if domain.contains(token) { tokenScore += 55 }
                if ocr.contains(token) { tokenScore += 45 }
                if body.contains(token) { tokenScore += 35 }
                if url.contains(token) { tokenScore += 20 }

                if tokenScore == 0 {
                    matchedAll = false
                    break
                }
                totalScore += tokenScore
            }

            if matchedAll {
                if item.pinned { totalScore += 5 }
                scored.append((item, totalScore))
            }
        }

        return scored
            .sorted {
                if $0.score != $1.score { return $0.score > $1.score }
                return $0.item.updatedAt > $1.item.updatedAt
            }
            .map(\.item)
    }

    public static func normalize(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
    }
}
