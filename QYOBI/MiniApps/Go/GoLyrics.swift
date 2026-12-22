import CryptoKit
import UIKit

/// 曲の歌詞。時刻付き（synced）なら行ごとの時刻、なければ全文（plain）だけ。
struct GoLyrics: Codable, Equatable {
    struct Line: Codable, Equatable {
        var time: Double
        var text: String
    }

    var synced: [Line]
    var plain: String

    var hasSynced: Bool { !synced.isEmpty }
    var isEmpty: Bool { synced.isEmpty && plain.isEmpty }

    /// 読むための全文を1行ずつ。空の行は歌詞の区切り。
    var fullLines: [String] {
        let lines = plain.isEmpty
            ? synced.map(\.text)
            : plain.components(separatedBy: .newlines)
        return lines.map { $0.trimmingCharacters(in: .whitespaces) }
    }

    /// `time`（秒）に歌っている行。1行目より前は nil。
    func lineIndex(at time: Double) -> Int? {
        var low = 0
        var high = synced.count - 1
        var found: Int?
        while low <= high {
            let mid = (low + high) / 2
            if synced[mid].time <= time {
                found = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return found
    }

    private static let lineTag = try? NSRegularExpression(pattern: #"\[(\d+):(\d+(?:\.\d+)?)\]"#)

    /// LRC（"[mm:ss.xx] 歌詞"）を読む。1行に時刻がいくつかあることもある。単語ごとの時刻（<mm:ss.xx>）は使わないので外す。
    static func parseLRC(_ text: String) -> [Line] {
        guard let lineTag else { return [] }
        var lines: [Line] = []
        for raw in text.components(separatedBy: .newlines) {
            let matches = lineTag.matches(in: raw, range: NSRange(raw.startIndex..., in: raw))
            guard let last = matches.last, let end = Range(last.range, in: raw) else { continue }
            let body = raw[end.upperBound...]
                .replacingOccurrences(of: #"<\d+:\d+(\.\d+)?>"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
            for match in matches {
                guard let minutes = Range(match.range(at: 1), in: raw).flatMap({ Double(raw[$0]) }),
                      let seconds = Range(match.range(at: 2), in: raw).flatMap({ Double(raw[$0]) }) else { continue }
                lines.append(Line(time: minutes * 60 + seconds, text: body))
            }
        }
        return lines.sorted { $0.time < $1.time }
    }
}

/// 歌詞を探す曲
struct GoSong: Equatable {
    let id: UInt64
    let title: String
    let artist: String
    let album: String
    /// 秒。分からなければ 0
    let duration: Double
    /// ミュージックで曲に入れた歌詞（端末にある曲だけ読める）
    var libraryLyrics = ""

    var cacheKey: String {
        if id != 0 { return "\(id)" }
        let digest = SHA256.hash(data: Data("\(title)\u{1F}\(artist)".utf8))
        return "t-" + digest.prefix(12).map { String(format: "%02x", $0) }.joined()
    }

    /// 時刻付きの歌詞、ミュージックに入れた歌詞、LRCLIBの全文、の順に選ぶ。
    func findLyrics() async throws -> GoLyrics? {
        let library = libraryLyrics.trimmingCharacters(in: .whitespacesAndNewlines)
        let own = library.isEmpty ? nil : GoLyrics(synced: [], plain: library)
        do {
            let found = try await LRCLIB.lyrics(for: self)
            if let found, found.hasSynced { return found }
            return own ?? found
        } catch {
            if let own { return own }
            throw error
        }
    }
}

/// LRCLIB（https://lrclib.net）で歌詞を探す。同じ曲か確かめ、結果は（なかったことも）端末に残して一度だけ尋ねる。
enum LRCLIB {
    enum Failure: Error {
        case network
    }

    private static let base = URL(string: "https://lrclib.net/api/")!
    /// 同じ曲とみなす長さの差（秒）
    private static let lengthTolerance: Double = 3

    private struct Record: Decodable {
        let trackName: String?
        let artistName: String?
        let duration: Double?
        let instrumental: Bool?
        let plainLyrics: String?
        let syncedLyrics: String?

        var hasSynced: Bool { syncedLyrics?.isEmpty == false }
    }

    private struct Cached: Codable {
        let lyrics: GoLyrics?
    }

    /// 歌詞。LRCLIBになければ nil、つながらなければ throw。
    static func lyrics(for song: GoSong) async throws -> GoLyrics? {
        let file = goCache("GoLyrics").appendingPathComponent(song.cacheKey + ".json")
        if let data = try? Data(contentsOf: file), let cached = try? JSONDecoder().decode(Cached.self, from: data) {
            return cached.lyrics
        }
        var found = try await exact(song)
        if found?.hasSynced != true, let searched = try await search(song), searched.hasSynced || found == nil {
            found = searched
        }
        let lyrics = found.flatMap(convert)
        if let data = try? JSONEncoder().encode(Cached(lyrics: lyrics)) {
            try? data.write(to: file, options: .atomic)
        }
        return lyrics
    }

    private static func exact(_ song: GoSong) async throws -> Record? {
        var items = [
            URLQueryItem(name: "track_name", value: song.title),
            URLQueryItem(name: "artist_name", value: song.artist),
        ]
        if !song.album.isEmpty { items.append(URLQueryItem(name: "album_name", value: song.album)) }
        if song.duration > 0 { items.append(URLQueryItem(name: "duration", value: String(Int(song.duration.rounded())))) }
        guard let record: Record = try await get("get", items) else { return nil }
        return matches(record, song) ? record : nil
    }

    private static func search(_ song: GoSong) async throws -> Record? {
        let items = [
            URLQueryItem(name: "track_name", value: song.title),
            URLQueryItem(name: "artist_name", value: song.artist),
        ]
        guard let records: [Record] = try await get("search", items) else { return nil }
        let same = records.filter { matches($0, song) }
        return same.first(where: \.hasSynced) ?? same.first
    }

    /// 曲名とアーティストが同じで（大文字・空白・全角半角は無視）、長さも分かれば同じ
    private static func matches(_ record: Record, _ song: GoSong) -> Bool {
        guard normalize(record.trackName ?? "") == normalize(song.title),
              artistMatches(record.artistName ?? "", song.artist) else { return false }
        if let length = record.duration, song.duration > 0 {
            return abs(length - song.duration) <= lengthTolerance
        }
        return true
    }

    static func artistMatches(_ found: String, _ wanted: String) -> Bool {
        let a = normalize(found)
        let b = normalize(wanted)
        return a == b || (!a.isEmpty && !b.isEmpty && (a.contains(b) || b.contains(a)))
    }

    static func normalize(_ text: String) -> String {
        text.applyingTransform(.fullwidthToHalfwidth, reverse: false)?
            .lowercased()
            .filter { !$0.isWhitespace && !"・-_'’\"".contains($0) } ?? text.lowercased()
    }

    private static func convert(_ record: Record) -> GoLyrics? {
        if record.instrumental == true { return nil }
        let lyrics = GoLyrics(
            synced: GoLyrics.parseLRC(record.syncedLyrics ?? ""),
            plain: (record.plainLyrics ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        )
        return lyrics.isEmpty ? nil : lyrics
    }

    /// 404（歌詞がない）なら nil
    private static func get<T: Decodable>(_ path: String, _ items: [URLQueryItem]) async throws -> T? {
        var components = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false)
        components?.queryItems = items
        // URLQueryItemは「+」をそのまま残すが、サーバーは空白と読む
        let query = components?.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        components?.percentEncodedQuery = query
        guard let url = components?.url else { return nil }
        guard let (data, response) = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 15)),
              let http = response as? HTTPURLResponse else { throw Failure.network }
        if http.statusCode == 404 { return nil }
        guard (200..<300).contains(http.statusCode) else { throw Failure.network }
        return try? JSONDecoder().decode(T.self, from: data)
    }
}

/// ジャケットを持たない曲（ストリーミングなど）の画像を、Appleのカタログ（iTunes Search API）から探す。
enum GoArtwork {
    private struct Response: Decodable {
        struct Result: Decodable {
            let trackName: String?
            let artistName: String?
            let artworkUrl100: String?
        }

        let results: [Result]
    }

    static func image(for song: GoSong) async -> UIImage? {
        let file = goCache("GoArtwork").appendingPathComponent(song.cacheKey + ".jpg")
        if let data = try? Data(contentsOf: file), let image = UIImage(data: data) { return image }
        guard !song.title.isEmpty else { return nil }
        var components = URLComponents(string: "https://itunes.apple.com/search")
        components?.queryItems = [
            URLQueryItem(name: "term", value: "\(song.title) \(song.artist)"),
            URLQueryItem(name: "entity", value: "song"),
            URLQueryItem(name: "limit", value: "15"),
            URLQueryItem(name: "country", value: Locale.current.region?.identifier ?? "JP"),
        ]
        guard let url = components?.url,
              let fetched = try? await URLSession.shared.data(from: url),
              let response = try? JSONDecoder().decode(Response.self, from: fetched.0) else { return nil }
        let title = LRCLIB.normalize(song.title)
        guard let match = response.results.first(where: {
            LRCLIB.normalize($0.trackName ?? "") == title && LRCLIB.artistMatches($0.artistName ?? "", song.artist)
        }), let small = match.artworkUrl100,
              let artURL = URL(string: small.replacingOccurrences(of: "100x100bb", with: "600x600bb")),
              let picture = try? await URLSession.shared.data(from: artURL),
              let image = UIImage(data: picture.0) else { return nil }
        try? picture.0.write(to: file, options: .atomic)
        return image
    }
}

/// Cachesの中のフォルダ（なければ作る）
private func goCache(_ name: String) -> URL {
    let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent(name, isDirectory: true)
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
}
