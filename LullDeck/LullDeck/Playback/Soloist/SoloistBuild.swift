import Foundation

/// Version and age of the user's Soloist build. Builds stop working 90 days after they're built.
nonisolated struct SoloistBuild: Sendable, Equatable {
    static let lifetimeDays = 90
    /// When to start nudging the user to download a newer build.
    static let warnAtAgeDays = 75
    static let downloadPage = URL(string: "https://developer.spotify.com/documentation/soloist")!

    let version: String
    let buildDate: Date

    var expiresAt: Date {
        Self.calendar.date(byAdding: .day, value: Self.lifetimeDays, to: buildDate) ?? buildDate
    }

    func ageDays(at now: Date) -> Int {
        Self.calendar.dateComponents([.day], from: buildDate, to: now).day ?? 0
    }

    func daysLeft(at now: Date) -> Int {
        max(0, Self.lifetimeDays - ageDays(at: now))
    }

    func needsReplacingSoon(at now: Date) -> Bool {
        ageDays(at: now) >= Self.warnAtAgeDays
    }

    /// Parses `soloist --version`, e.g.
    /// `soloist 2.0.0.25 build 1797206471 (20261214) (g9ed23c064a) (macos/aarch64)`.
    /// The `(YYYYMMDD)` group is the build date.
    init?(versionOutput: String) {
        let line = versionOutput.trimmingCharacters(in: .whitespacesAndNewlines)
        let words = line.split(separator: " ")
        guard words.count >= 2, words[0] == "soloist" else { return nil }
        guard let dateMatch = line.firstMatch(of: /\((\d{8})\)/),
              let date = Self.parseDate(String(dateMatch.1)) else { return nil }
        version = String(words[1])
        buildDate = date
    }

    init(version: String, buildDate: Date) {
        self.version = version
        self.buildDate = buildDate
    }

    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private static func parseDate(_ digits: String) -> Date? {
        guard let year = Int(digits.prefix(4)),
              let month = Int(digits.dropFirst(4).prefix(2)),
              let day = Int(digits.suffix(2)) else { return nil }
        return calendar.date(from: DateComponents(year: year, month: month, day: day))
    }
}
