import Foundation
import Testing
@testable import LullDeck

@Suite("PKCE and form encoding")
struct PKCETests {
    @Test func challengeMatchesRFC7636Example() {
        let pkce = PKCE(verifier: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk")
        #expect(pkce.challenge == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
    }

    @Test func randomVerifierIsURLSafeAndLongEnough() {
        let verifier = PKCE().verifier
        #expect((43...128).contains(verifier.count))
        #expect(verifier.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "-_".contains($0)) })
    }

    @Test func formEncodingEscapesEverythingButUnreserved() {
        let encoded = FormEncoding.encode(["redirect_uri": "http://127.0.0.1:43821/callback", "name": "Café & co~"])
        #expect(encoded == "name=Caf%C3%A9%20%26%20co~&redirect_uri=http%3A%2F%2F127.0.0.1%3A43821%2Fcallback")
    }
}

@Suite("Content links")
struct ContentLinkTests {
    @Test func uriToWebURL() {
        #expect(ContentLink.webURL(for: "spotify:album:4abc")?.absoluteString == "https://open.spotify.com/album/4abc")
        #expect(ContentLink.webURL(for: "spotify:local:a:b:c:1") == nil)
        #expect(ContentLink.webURL(for: "spotify:user:me:collection") == nil)
    }

    @Test(arguments: [
        ("https://open.spotify.com/playlist/37i9?si=xyz", "spotify:playlist:37i9"),
        ("https://open.spotify.com/intl-de/album/4abc", "spotify:album:4abc"),
        ("  spotify:track:1xyz ", "spotify:track:1xyz"),
    ])
    func pastedLinks(input: String, uri: String) {
        #expect(ContentLink.uri(from: input) == uri)
    }

    @Test func rejectsOtherLinks() {
        #expect(ContentLink.uri(from: "https://example.com/album/4abc") == nil)
        #expect(ContentLink.uri(from: "https://open.spotify.com/") == nil)
        #expect(ContentLink.uri(from: "hello") == nil)
    }
}
