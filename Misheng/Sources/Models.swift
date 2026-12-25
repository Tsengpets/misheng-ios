import Foundation

struct Track: Decodable, Identifiable, Hashable {
    let token: String
    let source: String
    let sourceLabel: String
    let songName: String
    let singers: String
    let album: String
    let ext: String
    let fileSize: String
    let duration: String
    let coverURL: String
    let hasLyric: Bool
    let lossless: Bool
    let quality: String
    let qualityLabel: String

    var id: String { token }

    enum CodingKeys: String, CodingKey {
        case token, source, singers, album, ext, duration, lossless, quality
        case sourceLabel = "source_label"
        case songName = "song_name"
        case fileSize = "file_size"
        case coverURL = "cover_url"
        case hasLyric = "has_lyric"
        case qualityLabel = "quality_label"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        token = (try? c.decode(String.self, forKey: .token)) ?? ""
        source = (try? c.decode(String.self, forKey: .source)) ?? ""
        sourceLabel = (try? c.decode(String.self, forKey: .sourceLabel)) ?? ""
        songName = (try? c.decode(String.self, forKey: .songName)) ?? "未知曲目"
        singers = (try? c.decode(String.self, forKey: .singers)) ?? "未知艺人"
        album = (try? c.decode(String.self, forKey: .album)) ?? ""
        ext = (try? c.decode(String.self, forKey: .ext)) ?? ""
        fileSize = (try? c.decode(String.self, forKey: .fileSize)) ?? ""
        duration = (try? c.decode(String.self, forKey: .duration)) ?? ""
        coverURL = (try? c.decode(String.self, forKey: .coverURL)) ?? ""
        hasLyric = (try? c.decode(Bool.self, forKey: .hasLyric)) ?? false
        lossless = (try? c.decode(Bool.self, forKey: .lossless)) ?? false
        quality = (try? c.decode(String.self, forKey: .quality)) ?? ""
        qualityLabel = (try? c.decode(String.self, forKey: .qualityLabel)) ?? ""
    }
}

struct SourceInfo: Decodable, Identifiable, Hashable {
    let id: String
    let label: String
    let short: String
    let isDefault: Bool

    enum CodingKeys: String, CodingKey {
        case id, label, short
        case isDefault = "default"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(String.self, forKey: .id)) ?? ""
        label = (try? c.decode(String.self, forKey: .label)) ?? ""
        short = (try? c.decode(String.self, forKey: .short)) ?? ""
        isDefault = (try? c.decode(Bool.self, forKey: .isDefault)) ?? false
    }
}

struct StatusResult: Decodable {
    let ok: Bool?
    let bootId: String?
    let apiVersion: Int?
    let serverVersion: String?

    enum CodingKeys: String, CodingKey {
        case ok
        case bootId = "boot_id"
        case apiVersion = "api_version"
        case serverVersion = "server_version"
    }
}

struct LyricResult: Decodable {
    let lyric: String
}

struct QualityResult: Decodable {
    let token: String
    let quality: String
    let qualityLabel: String?
    let ext: String?
    let lossless: Bool?
    let message: String?

    enum CodingKeys: String, CodingKey {
        case token, quality, ext, lossless, message
        case qualityLabel = "quality_label"
    }
}
