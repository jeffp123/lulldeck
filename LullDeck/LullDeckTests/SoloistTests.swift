import Foundation
import Testing
@testable import LullDeck

@Suite("Soloist messages")
struct SoloistMessageTests {
    private static func entity(_ uri: String, name: String = "Roygbiv") -> String {
        """
        {"uri": "\(uri)", "entity_type": "track",
         "decorations": {
           "identity": {"name": "\(name)"},
           "creators": [{"uri": "spotify:artist:a1", "entity_type": "artist", "decorations": {"identity": {"name": "Boards of Canada"}}}],
           "parent": {"entity": {"uri": "spotify:album:al1", "decorations": {"identity": {"name": "Music Has the Right to Children"}}}},
           "visual_identity": {"cover": [{"url": "https://i.example/s.jpg", "size": "small"}, {"url": "https://i.example/l.jpg", "size": "large"}]},
           "playback": {"duration_ms": 151000, "content_ratings": []}}}
        """
    }

    private func decode(_ json: String) throws -> SoloistEvent {
        try SoloistEvent.decode(Data(json.utf8), receivedAt: Fixtures.now)
    }

    @Test func trackChangedReadsTheEnvelope() throws {
        let event = try decode(#"{"type": "track_changed", "item": \#(Self.entity("spotify:track:t1"))}"#)
        guard case .trackChanged(let item?) = event else {
            Issue.record("unexpected \(event)")
            return
        }
        #expect(item.name == "Roygbiv")
        #expect(item.artistNames == "Boards of Canada")
        #expect(item.albumName == "Music Has the Right to Children")
        #expect(item.albumURI == "spotify:album:al1")
        #expect(item.durationMs == 151_000)
        #expect(item.largestCover?.absoluteString == "https://i.example/l.jpg")
    }

    @Test func emptyContextMeansNoContext() throws {
        let event = try decode(#"{"type": "context_changed", "context": {"uri": "", "entity_type": "", "decorations": {}}}"#)
        #expect(event == .contextChanged(nil))
    }

    @Test func authStateOnConnect() throws {
        let event = try decode(#"{"type": "auth_state", "logged_in": false, "is_active": false, "device_name": "LullDeck"}"#)
        #expect(event == .authState(loggedIn: false, isActive: false, deviceName: "LullDeck"))
    }

    @Test func deviceChanged() throws {
        let event = try decode(#"{"type": "device_changed", "is_active": true, "device_name": "LullDeck"}"#)
        #expect(event == .deviceChanged(isActive: true, deviceName: "LullDeck"))
    }

    @Test func playbackStateSnapshot() throws {
        let json = """
            {"type": "playback_state", "status": "buffering", "item": \(Self.entity("spotify:track:t1")),
             "context": {"uri": "spotify:album:al1", "entity_type": "album", "decorations": {"identity": {"name": "MHTRTC"}}},
             "position": {"position_ms": 1200, "timestamp_ms": 1, "speed": 0}, "volume": 40, "is_active": true,
             "options": {"shuffle": true, "repeat": "context", "playback_speed": 1, "modes": []}, "available_actions": []}
            """
        guard case .playbackState(let state) = try decode(json) else {
            Issue.record("not a playback_state")
            return
        }
        #expect(state.status == .buffering)
        #expect(state.context?.uri == "spotify:album:al1")
        #expect(state.position.positionMs == 1200)
        #expect(state.volume == 40)
        #expect(state.isActiveDevice)
        #expect(state.shuffle)
        #expect(state.repeatMode == .context)
    }

    @Test func queueChangedKeepsSourcesAndSkipsNulls() throws {
        let json = """
            {"type": "queue_changed", "previous": [],
             "upcoming": [{"uid": "u1", "source": "context", "item": \(Self.entity("spotify:track:t2"))},
                          null,
                          {"uid": "u2", "source": "autoplay", "item": \(Self.entity("spotify:track:t3"))}]}
            """
        guard case .queueChanged(let previous, let upcoming) = try decode(json) else {
            Issue.record("not a queue_changed")
            return
        }
        #expect(previous.isEmpty)
        #expect(upcoming.map(\.source) == [.context, .autoplay])
        #expect(upcoming.map(\.item.uri) == ["spotify:track:t2", "spotify:track:t3"])
    }

    @Test func unknownTypesAreKept() throws {
        #expect(try decode(#"{"type": "something_new", "x": 1}"#) == .unknown(type: "something_new"))
    }

    @Test func positionInterpolates() {
        let position = PlaybackPosition(positionMs: 1000, speed: 1, receivedAt: Fixtures.now)
        #expect(position.positionMs(at: Fixtures.now.addingTimeInterval(2.5)) == 3500)
        let stopped = PlaybackPosition(positionMs: 1000, speed: 0, receivedAt: Fixtures.now)
        #expect(stopped.positionMs(at: Fixtures.now.addingTimeInterval(10)) == 1000)
    }
}

@Suite("Soloist commands and build")
struct SoloistCommandTests {
    @Test func encodesCommands() throws {
        #expect(try SoloistCommand.play(uri: "spotify:album:al1").encoded()
                == #"{"command":"play","type":"command","uri":"spotify:album:al1"}"#)
        #expect(try SoloistCommand.play(uri: nil).encoded() == #"{"command":"play","type":"command"}"#)
        #expect(try SoloistCommand.seek(positionMs: -5).encoded() == #"{"command":"seek","position_ms":0,"type":"command"}"#)
        #expect(try SoloistCommand.setVolume(140).encoded() == #"{"command":"set_volume","type":"command","volume":100}"#)
        #expect(try SoloistCommand.setShuffle(true).encoded() == #"{"command":"set_shuffle","enabled":true,"type":"command"}"#)
    }

    @Test func repeatTrackTurnsContextOffFirst() {
        #expect(SoloistCommand.setRepeat(.track) == [.setRepeatContext(false), .setRepeatTrack(true)])
        #expect(SoloistCommand.setRepeat(.off) == [.setRepeatTrack(false), .setRepeatContext(false)])
    }

    @Test func parsesVersionOutput() throws {
        let build = try #require(SoloistBuild(
            versionOutput: "soloist 2.0.0.25 build 1797206471 (20261214) (g9ed23c064a) (macos/aarch64)\n"))
        #expect(build.version == "2.0.0.25")
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let built = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 14)))
        #expect(build.buildDate == built)
        #expect(build.daysLeft(at: built) == 90)
        #expect(!build.needsReplacingSoon(at: built.addingTimeInterval(74 * 86_400)))
        #expect(build.needsReplacingSoon(at: built.addingTimeInterval(75 * 86_400)))
        #expect(build.daysLeft(at: built.addingTimeInterval(120 * 86_400)) == 0)
    }

    @Test func rejectsOtherPrograms() {
        #expect(SoloistBuild(versionOutput: "ls (GNU coreutils) 9.4") == nil)
        #expect(SoloistBuild(versionOutput: "soloist 2.0.0.25 build 1") == nil)
    }
}
