import Foundation
import Testing
@testable import LullDeck

@Suite("Skins")
struct SkinTests {
    @Test func hexColors() throws {
        let amber = try #require(RGBColor(hex: "#F2A93B"))
        #expect(amber.hex == "#F2A93B")
        #expect(abs(amber.red - 0xF2 / 255.0) < 1e-9)
        #expect(RGBColor(hex: "#fff")?.hex == "#FFFFFF")
        #expect(RGBColor(hex: "5DFF9A")?.hex == "#5DFF9A")
        #expect(RGBColor(hex: "#12345") == nil)
        #expect(RGBColor(hex: "#GGGGGG") == nil)
    }

    @Test func builtInsMatchTheReference() {
        #expect(Skin.modern.colors.accent.hex == "#F2A93B")
        #expect(Skin.modern.visualizerOpacity == 0.28)
        #expect(Skin.classic.colors.lcdText.hex == "#5DFF9A")
        #expect(Skin.classic.style == .classic)
    }

    @Test func fullSkinFromTheReference() throws {
        let json = """
            {"name": "Modern", "style": "modern",
             "colors": {"background": "#141416", "panel": "#1B1B1E", "text": "#EDEDF0", "secondaryText": "#9A9AA3",
                        "accent": "#F2A93B", "lcdBackground": "#0C0C0E", "lcdText": "#F2A93B"},
             "lcdFont": "Menlo", "visualizerOpacity": 0.28}
            """
        #expect(try Skin.decode(Data(json.utf8)) == .modern)
    }

    @Test func partialSkinFallsBackToItsStyle() throws {
        let skin = try Skin.decode(Data(##"{"name": "Teal VU", "style": "classic", "colors": {"lcdText": "#40E0D0"}, "visualizerOpacity": 3}"##.utf8))
        #expect(skin.colors.lcdText.hex == "#40E0D0")
        #expect(skin.colors.background == Skin.classic.colors.background)
        #expect(skin.lcdFont == Skin.classic.lcdFont)
        #expect(skin.visualizerOpacity == 1)
        let bare = try Skin.decode(Data(#"{"name": "Bare"}"#.utf8))
        #expect(bare.style == .modern)
        #expect(bare.colors == Skin.modern.colors)
    }

    @Test func roundTrips() throws {
        let data = try JSONEncoder().encode(Skin.classic)
        #expect(try Skin.decode(data) == .classic)
    }

    @Test func folderLoadingReportsBadFiles() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try #"{"name": "Night"}"#.write(to: folder.appendingPathComponent("night.json"), atomically: true, encoding: .utf8)
        try #"{"name": "Broken", "colors": {"accent": "orange"}}"#.write(to: folder.appendingPathComponent("broken.json"), atomically: true, encoding: .utf8)
        try #"{"style": "modern"}"#.write(to: folder.appendingPathComponent("nameless.json"), atomically: true, encoding: .utf8)
        try "ignored".write(to: folder.appendingPathComponent("readme.txt"), atomically: true, encoding: .utf8)
        let (skins, problems) = SkinStore.load(from: folder)
        #expect(skins.map(\.name) == ["Night"])
        #expect(problems.keys.sorted() == ["broken.json", "nameless.json"])
        #expect(problems["broken.json"]?.contains("colors.accent") == true)
        #expect(problems["nameless.json"]?.contains("name") == true)
    }
}

@Suite("Pixel font")
struct PixelFontTests {
    @Test func everyGlyphIsSevenRowsOfFive() {
        for (character, rows) in PixelFont.glyphs {
            #expect(rows.count == PixelFont.height, "\(character)")
            #expect(rows.allSatisfy { $0.count == PixelFont.width && $0.allSatisfy { "#.".contains($0) } }, "\(character)")
        }
    }

    @Test func coversLettersDigitsAndLowercase() {
        for character in "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789abcxyz:.-+/()" {
            #expect(PixelFont.hasGlyph(character), "\(character)")
        }
        #expect(!PixelFont.hasGlyph("é"))
        #expect(PixelFont.pixels(for: "é").map { "\($0),\($1)" } == PixelFont.pixels(for: "□").map { "\($0),\($1)" })
        #expect(PixelFont.columns("LULL") == 23)
        #expect(PixelFont.columns("") == 0)
    }

    @Test func distinctGlyphsForLookalikes() {
        func bits(_ c: Character) -> [String] { PixelFont.glyphs[c] ?? [] }
        #expect(bits("0") != bits("O"))
        #expect(bits("1") != bits("I"))
        #expect(bits("5") != bits("S"))
        #expect(bits("8") != bits("B"))
    }

    @Test func sevenSegmentDigits() {
        #expect(SevenSegment.segments(for: "8").count == 7)
        #expect(SevenSegment.segments(for: "1") == [.b, .c])
        #expect(SevenSegment.segments(for: "x").isEmpty)
        for digit in "0123456789" { #expect(!SevenSegment.segments(for: digit).isEmpty) }
    }
}

@Suite("Classic skin")
struct ClassicSkinTests {
    @Test func colorMixing() {
        let gray = RGBColor.black.mixed(with: .white, by: 0.5)
        #expect(gray.hex == "#808080")
        #expect(RGBColor(hex: "#F2A93B")!.mixed(with: .white, by: 0).hex == "#F2A93B")
        #expect(RGBColor.black.mixed(with: .white, by: 3) == .white)
    }

    @Test func spectrumBarsAreLogSpaced() {
        var spectrum = [UInt8](repeating: 0, count: 512)
        // A bass hit near 100 Hz (bin 4 at 48 kHz / 2048) lights only the low bars.
        spectrum[4] = 255
        let low = SpectrumBars.levels(spectrum, count: 19, sampleRate: 48_000)
        #expect(low.count == 19)
        #expect(low.prefix(6).contains(1))
        #expect(low.suffix(10).allSatisfy { $0 == 0 })
        // Treble near the top lights the last bar.
        spectrum = [UInt8](repeating: 0, count: 512)
        spectrum[500] = 128
        let high = SpectrumBars.levels(spectrum, count: 19, sampleRate: 48_000)
        #expect(abs(high[18] - 128 / 255) < 1e-6)
        #expect(SpectrumBars.levels([], count: 19, sampleRate: 48_000).isEmpty)
        #expect(SpectrumBars.levels(spectrum, count: 0, sampleRate: 48_000).isEmpty)
    }

    @Test func ledTimeFormat() {
        #expect(ClassicElapsed.format(ms: 72_000) == "01:12")
        #expect(ClassicElapsed.format(ms: 0) == "00:00")
        #expect(ClassicElapsed.format(ms: -5) == "00:00")
        #expect(ClassicElapsed.format(ms: 200 * 60_000) == "99:00")
    }

    @MainActor @Test func playlistRowsKeepRepeatsApart() throws {
        let json = #"{"name": "Xtal", "uri": "spotify:track:1", "duration_ms": 291000, "artists": [{"id": "a", "name": "Aphex Twin", "uri": "spotify:artist:a"}]}"#
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let track = try decoder.decode(Track.self, from: Data(json.utf8))
        let rows = ClassicListModel.rows(from: [track, track])
        #expect(rows.count == 2)
        #expect(Set(rows.map(\.id)).count == 2)
        #expect(rows[0].artists == "Aphex Twin")
        #expect(rows[0].durationMs == 291_000)
    }
}

@MainActor
@Suite("Classic playlist loading")
struct ClassicListLoadingTests {
    private func track(_ id: String) -> Track {
        let json = #"{"name": "T\#(id)", "uri": "spotify:track:\#(id)", "duration_ms": 1000, "artists": []}"#
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try! decoder.decode(Track.self, from: Data(json.utf8))
    }

    private func settle(_ list: ClassicListModel) async {
        for _ in 0..<200 where list.isLoading {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    @Test func pagesArriveInOrderWithDistinctRows() async {
        let list = ClassicListModel()
        list.select(.playlist(id: "p", name: "P"), remembering: false)
        list.load { _, offset in
            let ids = (offset..<offset + 3).map { "\($0)" }
            return .init(tracks: ids.map(track), next: offset < 6 ? offset + 3 : nil)
        }
        await settle(list)
        #expect(list.loaded.map(\.uri) == (0..<9).map { "spotify:track:\($0)" })
        #expect(Set(list.loaded.map(\.id)).count == 9)
        #expect(list.error == nil)
    }

    @Test func aLateAnswerForAnOldSourceIsDropped() async {
        let list = ClassicListModel()
        list.select(.likedSongs, remembering: false)
        let loader: ClassicListModel.PageLoader = { source, _ in
            if source == .likedSongs {
                try? await Task.sleep(for: .milliseconds(200))   // slow, and finishes after the switch
                return .init(tracks: [track("liked")], next: nil)
            }
            return .init(tracks: [track("mix")], next: nil)
        }
        list.load(pagesFrom: loader)
        list.select(.playlist(id: "mix", name: "Mix"), remembering: false)
        #expect(list.loaded.isEmpty)   // the old rows are gone at once
        list.load(pagesFrom: loader)
        await settle(list)
        try? await Task.sleep(for: .milliseconds(300))
        #expect(list.loaded.map(\.uri) == ["spotify:track:mix"])
        #expect(!list.isLoading)
    }

    @Test func hiddenPlaylistsGetAPlainMessage() async {
        let list = ClassicListModel()
        list.select(.playlist(id: "x", name: "X"), remembering: false)
        list.load { _, _ in throw WebAPIError.http(status: 403, message: "Forbidden") }
        await settle(list)
        #expect(list.loaded.isEmpty)
        #expect(list.error?.contains("doesn't share") == true)
    }

    @Test func renamedPlaylistIsTheSameSource() {
        #expect(ClassicListModel.Source.playlist(id: "a", name: "Old") == .playlist(id: "a", name: "New"))
        #expect(ClassicListModel.Source.playlist(id: "a", name: "A") != .playlist(id: "b", name: "A"))
        #expect(ClassicListModel.Source.queue != .likedSongs)
    }
}
