import Foundation

/// Converts between Spotify URIs (`spotify:album:ID`) and their web links
/// (`https://open.spotify.com/album/ID`), for "Open in Spotify" and for pasted links.
nonisolated enum ContentLink {
    static let linkableTypes: Set<String> = ["track", "album", "artist", "playlist", "show", "episode"]

    /// The open.spotify.com page for a URI, or nil for URIs without one (local files, collections).
    static func webURL(for uri: String) -> URL? {
        let parts = uri.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0] == "spotify", linkableTypes.contains(String(parts[1])),
              !parts[2].isEmpty else { return nil }
        return URL(string: "https://open.spotify.com/\(parts[1])/\(parts[2])")
    }

    /// Accepts a URI or an open.spotify.com link (with or without `intl-xx/` and a query string)
    /// and returns the URI.
    static func uri(from input: String) -> String? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("spotify:") {
            return webURL(for: text) != nil ? text : nil
        }
        guard let url = URL(string: text), url.host() == "open.spotify.com" else { return nil }
        var segments = url.pathComponents.filter { $0 != "/" }
        if let first = segments.first, first.hasPrefix("intl-") { segments.removeFirst() }
        guard segments.count >= 2, linkableTypes.contains(segments[0]), !segments[1].isEmpty else { return nil }
        return "spotify:\(segments[0]):\(segments[1])"
    }
}
