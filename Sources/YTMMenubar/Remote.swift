// The ytm-rs remote-control protocol (ytm-rs src/remote.rs) and the socket that speaks it.

import Foundation

/// What ytm-rs sends, one JSON text frame on connect and on every change.
/// Decoding is lenient: a missing or odd field takes its default.
struct Snapshot: Decodable, Equatable {
    var title = ""
    var artist = ""
    var album: String?
    var coverURL: String?
    var playing = false
    var liked = false
    var disliked = false
    var repeatMode = "off"
    var shuffle = false
    var volume = 1.0
    var position = 0
    var duration = 0
    var upNext: [QueueItem] = []

    enum CodingKeys: String, CodingKey {
        case title, artist, album, playing, liked, disliked, shuffle, volume, position, duration
        case coverURL = "cover_url", repeatMode = "repeat", upNext = "up_next"
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func field<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            (try? c.decodeIfPresent(T.self, forKey: key)) ?? fallback
        }
        title = field(.title, "")
        artist = field(.artist, "")
        album = field(.album, nil as String?)
        coverURL = field(.coverURL, nil as String?)
        playing = field(.playing, false)
        liked = field(.liked, false)
        disliked = field(.disliked, false)
        repeatMode = field(.repeatMode, "off")
        shuffle = field(.shuffle, false)
        volume = field(.volume, 1.0)
        position = field(.position, 0)
        duration = field(.duration, 0)
        upNext = field(.upNext, [QueueItem]())
    }

    static func decode(_ text: String) -> Snapshot? {
        try? JSONDecoder().decode(Snapshot.self, from: Data(text.utf8))
    }
}

struct QueueItem: Decodable, Equatable {
    var index = 0
    var id = ""
    var title = ""
    var artist = ""
    var coverURL: String?

    enum CodingKeys: String, CodingKey {
        case index, id, title, artist
        case coverURL = "cover_url"
    }

    init(index: Int = 0, id: String = "", title: String = "", artist: String = "", coverURL: String? = nil) {
        (self.index, self.id, self.title, self.artist, self.coverURL) = (index, id, title, artist, coverURL)
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        index = (try? c.decodeIfPresent(Int.self, forKey: .index)) ?? 0
        id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? ""
        title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? ""
        artist = (try? c.decodeIfPresent(String.self, forKey: .artist)) ?? ""
        coverURL = try? c.decodeIfPresent(String.self, forKey: .coverURL)
    }
}

/// `{"cmd": ..., "value": ...}`, plus `"id"` for a jump so a stale list can't play the wrong song.
func command(_ cmd: String, value: Any? = nil, id: String? = nil) -> String {
    var object: [String: Any] = ["cmd": cmd]
    object["value"] = value
    object["id"] = id
    let data = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data()
    return String(decoding: data, as: UTF8.self)
}

/// The same cover at about `pixels` square. YouTube Music's art URLs take a size; video
/// thumbnails come in fixed sizes, of which mqdefault (320×180) is the smallest without black bars.
func smallCoverURL(_ url: String, pixels: Int = 96) -> String {
    if url.contains("googleusercontent.com"), let cut = url.range(of: "=w", options: .backwards) {
        return url[..<cut.lowerBound] + "=w\(pixels)-h\(pixels)-l90-rj"
    }
    if url.contains("i.ytimg.com"), var parts = URLComponents(string: url) {
        let path = parts.path as NSString
        parts.path = path.deletingLastPathComponent + "/mqdefault.jpg"
        parts.query = nil
        return parts.string ?? url
    }
    return url
}

/// Holds the socket to ytm-rs: snapshots in, commands out. Retries every 2 s while it's away.
/// URLSessionWebSocketTask sends no Origin header, which the server requires.
final class RemoteLink: NSObject {
    static let url = URL(string: "ws://127.0.0.1:26540")!

    /// Called on the main queue with each snapshot, or nil when the link drops.
    var onSnapshot: (Snapshot?) -> Void = { _ in }
    let session: URLSession
    private var task: URLSessionWebSocketTask?

    override init() {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        session = URLSession(configuration: config, delegate: nil, delegateQueue: .main)
        super.init()
    }

    /// Tries once. Does nothing if already connected.
    func connect() {
        guard task == nil else { return }
        let task = session.webSocketTask(with: Self.url)
        task.maximumMessageSize = 1 << 20
        self.task = task
        task.resume()
        receive(task)
    }

    func send(_ text: String) {
        task?.send(.string(text)) { _ in }
    }

    private func receive(_ task: URLSessionWebSocketTask) {
        task.receive { [weak self] result in
            guard let self, task === self.task else { return }
            switch result {
            case .success(.string(let text)):
                if let snap = Snapshot.decode(text) { self.onSnapshot(snap) }
                self.receive(task)
            case .success:
                self.receive(task)
            case .failure:
                task.cancel()
                self.task = nil
                self.onSnapshot(nil)
            }
        }
    }
}
