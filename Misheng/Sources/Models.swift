import Foundation
struct Track: Decodable, Identifiable, Hashable, Sendable {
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
init(token: String, source: String, sourceLabel: String, songName: String, singers: String,
album: String, ext: String, fileSize: String, duration: String, coverURL: String,
hasLyric: Bool, lossless: Bool, quality: String, qualityLabel: String) {
self.token = token
self.source = source
self.sourceLabel = sourceLabel
self.songName = songName
self.singers = singers
self.album = album
self.ext = ext
self.fileSize = fileSize
self.duration = duration
self.coverURL = coverURL
self.hasLyric = hasLyric
self.lossless = lossless
self.quality = quality
self.qualityLabel = qualityLabel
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
struct SourceInfo: Decodable, Identifiable, Hashable, Sendable {
let id: String
let label: String
let short: String
let isDefault: Bool
enum CodingKeys: String, CodingKey {
case id, label, short
case isDefault = "default"
}
init(id: String, label: String, short: String, isDefault: Bool) {
self.id = id
self.label = label
self.short = short
self.isDefault = isDefault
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
struct PlaylistTrack: Decodable, Identifiable, Sendable {
let title: String
let artists: [String]
let album: String
let durationMs: Int
let coverURL: String
var id: String { "\(title)|\(artists.joined(separator: "/"))|\(album)|\(durationMs)" }
enum CodingKeys: String, CodingKey {
case title, artists, album
case durationMs = "duration_ms"
case coverURL = "cover_url"
}
init(title: String, artists: [String], album: String, durationMs: Int, coverURL: String) {
self.title = title
self.artists = artists
self.album = album
self.durationMs = durationMs
self.coverURL = coverURL
}
init(from decoder: Decoder) throws {
let c = try decoder.container(keyedBy: CodingKeys.self)
title = (try? c.decode(String.self, forKey: .title)) ?? ""
if let list = try? c.decode([String].self, forKey: .artists) {
artists = list
} else if let text = try? c.decode(String.self, forKey: .artists) {
artists = text.components(separatedBy: CharacterSet(charactersIn: "/、,&，;；"))
.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
.filter { !$0.isEmpty }
} else {
artists = []
}
album = (try? c.decode(String.self, forKey: .album)) ?? ""
durationMs = (try? c.decode(Int.self, forKey: .durationMs)) ?? 0
coverURL = (try? c.decode(String.self, forKey: .coverURL)) ?? ""
}
var durationText: String {
guard durationMs > 0 else { return "" }
let total = durationMs / 1000
return String(format: "%d:%02d", total / 60, total % 60)
}
}
struct PlaylistParseResult: Decodable, Sendable {
let source: String?
let name: String?
let coverURL: String?
let description: String?
let trackCount: Int?
let tracks: [PlaylistTrack]
enum CodingKeys: String, CodingKey {
case source, name, description, tracks
case coverURL = "cover_url"
case trackCount = "track_count"
}
init(source: String?, name: String?, coverURL: String?, description: String?, trackCount: Int?, tracks: [PlaylistTrack]) {
self.source = source
self.name = name
self.coverURL = coverURL
self.description = description
self.trackCount = trackCount
self.tracks = tracks
}
}
extension Track {
static let playlistTokenPrefix = "__playlist__"
var isPlaylistPlaceholder: Bool { token.hasPrefix(Self.playlistTokenPrefix) }
init(playlistItem: PlaylistTrack, index: Int) {
token = "\(Self.playlistTokenPrefix)\(index)"
source = "歌单"
sourceLabel = "歌单"
songName = playlistItem.title
singers = playlistItem.artists.isEmpty ? "未知艺人" : playlistItem.artists.joined(separator: " / ")
album = playlistItem.album
ext = ""
fileSize = ""
duration = playlistItem.durationText
coverURL = playlistItem.coverURL
hasLyric = false
lossless = false
quality = ""
qualityLabel = ""
}
}
