import Foundation

nonisolated enum Formatting {
    /// "2:31", or "1:02:31" past an hour.
    static func duration(ms: Int) -> String {
        let seconds = max(0, ms / 1000)
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        let rest = seconds % 60
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, rest)
            : String(format: "%d:%02d", minutes, rest)
    }

    /// "48 min" or "1 hr 12 min", for album and playlist headers.
    static func totalLength(ms: Int) -> String {
        let minutes = Int((Double(ms) / 60_000).rounded())
        return minutes >= 60 ? "\(minutes / 60) hr \(minutes % 60) min" : "\(minutes) min"
    }

    /// Playlist descriptions arrive with a little HTML (links, entities). Show plain text.
    static func plainText(fromHTML html: String) -> String {
        var text = html.replacing(/<[^>]+>/, with: "")
        for (entity, character) in [("&amp;", "&"), ("&quot;", "\""), ("&#x27;", "'"), ("&#39;", "'"),
                                    ("&lt;", "<"), ("&gt;", ">"), ("&nbsp;", " ")] {
            text = text.replacingOccurrences(of: entity, with: character)
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// "album" -> "Album", "single" -> "Single", "compilation" -> "Compilation".
    static func albumType(_ type: String?) -> String {
        switch type {
        case "single": "Single"
        case "compilation": "Compilation"
        default: "Album"
        }
    }
}
