import Foundation

/// Case-, diacritic- and width-insensitive token search with `#tag` support.
public enum TextSearch {
    public static func normalise(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    /// Whitespace-separated tokens, normalised.
    public static func tokens(_ query: String) -> [String] {
        query.split(whereSeparator: \.isWhitespace).map { normalise(String($0)) }
    }

    /// True when every token appears in `fields` or `tags`. Tokens starting
    /// with `#` match tags by prefix only. An empty query matches everything.
    public static func matches(_ query: String, fields: [String], tags: [String] = []) -> Bool {
        let tokens = tokens(query)
        guard !tokens.isEmpty else { return true }
        let normalisedTags = tags.map(normalise)
        let haystack = normalise(fields.joined(separator: " ")) + " " + normalisedTags.joined(separator: " ")
        return tokens.allSatisfy { token in
            if token.hasPrefix("#") {
                let tag = String(token.dropFirst())
                return tag.isEmpty || normalisedTags.contains { $0.hasPrefix(tag) }
            }
            return haystack.contains(token)
        }
    }

    /// Parses a comma/space/# separated tag string into unique, trimmed tags.
    public static func parseTags(_ text: String) -> [String] {
        var seen = Set<String>()
        return text.split(whereSeparator: { $0 == "," || $0 == "#" || $0.isNewline })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .filter { seen.insert(normalise($0)).inserted }
    }

    /// Groups dated items by calendar day, newest first.
    public static func groupByDay<T>(_ items: [T], date: (T) -> Date, calendar: Calendar = .current) -> [(day: Date, items: [T])] {
        let grouped = Dictionary(grouping: items) { calendar.startOfDay(for: date($0)) }
        return grouped.keys.sorted(by: >).map { day in
            (day, grouped[day]!.sorted { date($0) > date($1) })
        }
    }
}
