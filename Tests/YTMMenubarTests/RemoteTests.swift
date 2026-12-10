import XCTest
@testable import YTMMenubar

final class RemoteTests: XCTestCase {
    func testFullSnapshot() throws {
        let text = """
        {"title":"Song","artist":"Band","album":"LP","cover_url":"https://x/a.jpg","playing":true,"liked":true,
         "disliked":false,"repeat":"one","shuffle":true,"volume":0.93,"position":15,"duration":213,
         "up_next":[{"index":82,"id":"WoV26ozCYFc","title":"Next","artist":"Other","cover_url":null}]}
        """
        let snap = try XCTUnwrap(Snapshot.decode(text))
        XCTAssertEqual(snap.title, "Song")
        XCTAssertEqual(snap.album, "LP")
        XCTAssertEqual(snap.coverURL, "https://x/a.jpg")
        XCTAssertTrue(snap.playing && snap.liked && snap.shuffle)
        XCTAssertEqual(snap.repeatMode, "one")
        XCTAssertEqual(snap.volume, 0.93, accuracy: 0.0001)
        XCTAssertEqual(snap.position, 15)
        XCTAssertEqual(snap.duration, 213)
        XCTAssertEqual(snap.upNext, [QueueItem(index: 82, id: "WoV26ozCYFc", title: "Next", artist: "Other")])
    }

    func testMissingAndOddFieldsTakeDefaults() throws {
        let snap = try XCTUnwrap(Snapshot.decode(#"{"title":"Only","playing":"yes","up_next":[{"id":"a"}]}"#))
        XCTAssertEqual(snap.title, "Only")
        XCTAssertEqual(snap.artist, "")
        XCTAssertFalse(snap.playing)
        XCTAssertEqual(snap.repeatMode, "off")
        XCTAssertEqual(snap.volume, 1)
        XCTAssertNil(snap.coverURL)
        XCTAssertEqual(snap.upNext, [QueueItem(id: "a")])
        XCTAssertEqual(Snapshot.decode("{}"), Snapshot())
        XCTAssertNil(Snapshot.decode("not json"))
    }

    func testCommands() {
        XCTAssertEqual(command("toggle"), #"{"cmd":"toggle"}"#)
        XCTAssertEqual(command("jump", value: 7, id: "abc"), #"{"cmd":"jump","id":"abc","value":7}"#)
        XCTAssertEqual(command("seek", value: 42.5), #"{"cmd":"seek","value":42.5}"#)
        XCTAssertEqual(command("set_volume", value: 0), #"{"cmd":"set_volume","value":0}"#)
        XCTAssertEqual(command("repeat", value: "one"), #"{"cmd":"repeat","value":"one"}"#)
    }

    func testSmallCoverURLs() {
        XCTAssertEqual(smallCoverURL("https://yt3.googleusercontent.com/abc=w544-h544-l90-rj"),
                       "https://yt3.googleusercontent.com/abc=w96-h96-l90-rj")
        XCTAssertEqual(smallCoverURL("https://lh3.googleusercontent.com/x=w120-h120-s-l90-rj"),
                       "https://lh3.googleusercontent.com/x=w96-h96-l90-rj")
        XCTAssertEqual(smallCoverURL("https://i.ytimg.com/vi/abc/hqdefault.jpg?sqp=xyz&rs=1"),
                       "https://i.ytimg.com/vi/abc/mqdefault.jpg")
        XCTAssertEqual(smallCoverURL("https://example.com/a.png"), "https://example.com/a.png")
    }

    func testSquareCover() throws {
        // A 16:9 image comes back 80 px square (40 pt at 2x).
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 320, pixelsHigh: 180, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: 0, bitsPerPixel: 0)!
        let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        let image = try XCTUnwrap(Covers.square(png, pixels: 80))
        XCTAssertEqual(image.size, NSSize(width: 40, height: 40))
        XCTAssertEqual(image.cgImage(forProposedRect: nil, context: nil, hints: nil)?.width, 80)
    }
}
