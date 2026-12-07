import Foundation

/// One JSON configuration shared with the Go core (mirrors tv/android Core Models.kt + internal/core Config).
public struct CoreJson: Sendable {
    public static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .useDefaultKeys
        return d
    }()

    public static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.keyEncodingStrategy = .useDefaultKeys
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return e
    }()
}

// MARK: - Modes

public enum Mode: String, Codable, Sendable, CaseIterable, Identifiable {
    case tvbox, bili, hongguo, renren, youtube, douyin, tiktok

    public var id: String { rawValue }

    public var fallbackName: String {
        switch self {
        case .tvbox: return "MyTV"
        case .bili: return "MyBili"
        case .hongguo: return "MyHongguo"
        case .renren: return "MyRenren"
        case .youtube: return "MyYouTube"
        case .douyin: return "MyDouyin"
        case .tiktok: return "MyTikTok"
        }
    }

    public var fallbackLabel: String {
        switch self {
        case .tvbox: return "影视"
        case .bili: return "哔哩哔哩"
        case .hongguo: return "红果短剧"
        case .renren: return "人人视频"
        case .youtube: return "YouTube"
        case .douyin: return "抖音"
        case .tiktok: return "TikTok"
        }
    }

    public var fallbackAccent: UInt64 {
        switch self {
        case .tvbox: return 0xFF7C5CFF
        case .bili: return 0xFFFB7299
        case .hongguo: return 0xFFFF4D3D
        case .renren: return 0xFF0A84FF
        case .youtube: return 0xFFFF0033
        case .douyin: return 0xFFFE2C55
        case .tiktok: return 0xFF25F4EE
        }
    }

    public var isVertical: Bool {
        switch self {
        case .hongguo, .douyin, .tiktok: return true
        default: return false
        }
    }
}

public struct ModeInfo: Codable, Sendable {
    public var id: Mode
    public var name: String = ""
    public var label: String = ""
    public var accentColor: String = ""
    public var isVertical: Bool = false
    public var ready: Bool = true
    public var signedIn: Bool = false
    public var needsLogin: Bool = false
    public var needsProxy: Bool = false
}

public struct ModesResponse: Codable, Sendable { public var modes: [ModeInfo] = [] }

// MARK: - Media / Feed

public enum Aspect: String, Codable, Sendable {
    case landscape = "16:9"
    case poster = "2:3"
    case portrait = "3:4"
    case vertical = "9:16"

    public var ratio: Double {
        switch self {
        case .landscape: return 16.0 / 9.0
        case .poster: return 2.0 / 3.0
        case .portrait: return 3.0 / 4.0
        case .vertical: return 9.0 / 16.0
        }
    }
}

public enum CoverFormat: String, Codable, Sendable { case auto, heic }

public struct MediaCard: Codable, Identifiable, Hashable, Sendable {
    public var source: Mode
    public var id: String
    public var title: String = ""
    public var subtitle: String = ""
    public var author: String = ""
    public var authorId: String = ""
    public var cover: String = ""
    public var coverFormat: CoverFormat = .auto
    public var aspect: Aspect = .landscape
    public var badge: String = ""
    public var score: String = ""
    public var durationSec: Int = 0
    public var progressSec: Int = 0
    public var episode: Int = 0
    public var totalEpisodes: Int = 0
    public var ref: Int64 = 0
    public var isLive: Bool = false
    public var isVertical: Bool = false
    public var watchedAt: String?
    public var extra: [String: AnyCodable] = [:]

    public var episodeIndex: Int { max(0, episode - 1) }
}

/// Type-erased JSON value so unknown `extra` keys round-trip through the core.
public enum AnyCodable: Codable, Hashable, Sendable {
    case string(String), int(Int), double(Double), bool(Bool), null
    case array([AnyCodable]), object([String: AnyCodable])

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Int.self) { self = .int(v) }
        else if let v = try? c.decode(Double.self) { self = .double(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([AnyCodable].self) { self = .array(v) }
        else if let v = try? c.decode([String: AnyCodable].self) { self = .object(v) }
        else { self = .null }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let v): try c.encode(v)
        case .int(let v): try c.encode(v)
        case .double(let v): try c.encode(v)
        case .bool(let v): try c.encode(v)
        case .null: try c.encodeNil()
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        }
    }
}

public enum ChannelKind: String, Codable, Sendable {
    case shelves, grid, short_feed, live, mine, sources, disk
}

public struct ChannelTab: Codable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var kind: ChannelKind = .shelves
}

public struct ChannelsResponse: Codable, Sendable { public var channels: [ChannelTab] = [] }

public struct FilterOption: Codable, Sendable { public var value: String, label: String }
public struct FilterGroup: Codable, Sendable { public var key: String, label: String, options: [FilterOption] = [] }

public struct Shelf: Codable, Identifiable, Sendable {
    public var id: String, title: String
    public var aspect: Aspect = .landscape
    public var items: [MediaCard] = []
    public var hasMore: Bool = false
    public var cursor: String = ""
}

public struct FeedPage: Codable, Sendable {
    public var hero: MediaCard?
    public var shelves: [Shelf] = []
    public var items: [MediaCard] = []
    public var filters: [FilterGroup] = []
    public var nextCursor: String = ""
    public var hasMore: Bool = false
}

// MARK: - Detail / Playback

public struct Episode: Codable, Identifiable, Sendable {
    public var index: Int
    public var id: String = ""
    public var title: String = ""
    public var ref: Int64 = 0
    public var durationSec: Int = 0
    public var url: String = ""
    public var extra: [String: AnyCodable] = [:]
    public var idKey: String { id.isEmpty ? String(index) : id }
}

public struct Route: Codable, Identifiable, Sendable {
    public var id: String, name: String = "", episodes: [Episode] = []
}

public struct Detail: Codable, Sendable {
    public var card: MediaCard?
    public var description: String = ""
    public var tags: [String] = []
    public var year: String = ""
    public var area: String = ""
    public var actors: [String] = []
    public var routes: [Route] = []
    public var resumeRouteId: String = ""
    public var resumeEpisodeIndex: Int = 0
    public var resumePositionSec: Int = 0
    public var related: [MediaCard] = []
    public var canCollect: Bool = false, collected: Bool = false
    public var canFollow: Bool = false, followed: Bool = false

    private enum CodingKeys: String, CodingKey {
        case card, description, tags, year, area, actors, routes
        case resumeRouteId, resumeEpisodeIndex, resumePositionSec, related
        case canCollect, collected, canFollow, followed
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // The core may send `{}` as a placeholder card (contract section 5).
        card = try? c.decode(MediaCard.self, forKey: .card)
        description = (try? c.decode(String.self, forKey: .description)) ?? ""
        tags = (try? c.decode([String].self, forKey: .tags)) ?? []
        year = (try? c.decode(String.self, forKey: .year)) ?? ""
        area = (try? c.decode(String.self, forKey: .area)) ?? ""
        actors = (try? c.decode([String].self, forKey: .actors)) ?? []
        routes = (try? c.decode([Route].self, forKey: .routes)) ?? []
        resumeRouteId = (try? c.decode(String.self, forKey: .resumeRouteId)) ?? ""
        resumeEpisodeIndex = (try? c.decode(Int.self, forKey: .resumeEpisodeIndex)) ?? 0
        resumePositionSec = (try? c.decode(Int.self, forKey: .resumePositionSec)) ?? 0
        related = (try? c.decode([MediaCard].self, forKey: .related)) ?? []
        canCollect = (try? c.decode(Bool.self, forKey: .canCollect)) ?? false
        collected = (try? c.decode(Bool.self, forKey: .collected)) ?? false
        canFollow = (try? c.decode(Bool.self, forKey: .canFollow)) ?? false
        followed = (try? c.decode(Bool.self, forKey: .followed)) ?? false
    }
}

public struct PlayRequest: Codable, Sendable {
    public var source: Mode
    public var id: String
    public var routeId: String = ""
    public var episodeIndex: Int = 0
    public var episodeId: String = ""
    public var quality: String = ""
    public var extra: [String: AnyCodable] = [:]
}

public enum StreamType: String, Sendable { case hls, dash, progressive }

public struct QualityOption: Codable, Identifiable, Sendable {
    public var id: String, label: String = "", active: Bool = false
}

public struct RouteOption: Codable, Identifiable, Sendable {
    public var id: String, name: String = "", active: Bool = false
}

public enum SubtitleFormat: String, Codable, Sendable { case vtt, srt }

public struct SubtitleTrack: Codable, Identifiable, Sendable {
    public var id: String, label: String = "", lang: String = "", url: String = ""
    public var format: SubtitleFormat = .vtt, bilingual: Bool = false
}

public enum DanmakuMode: String, Codable, Sendable { case vod, live, none }

public struct DanmakuInfo: Codable, Sendable {
    public var supported: Bool = false
    public var mode: DanmakuMode = .none
    public var endpoint: String = ""
    public var wsEndpoint: String = ""
}

public struct PlayActions: Codable, Sendable {
    public var canLike: Bool = false, liked: Bool = false
    public var canCollect: Bool = false, collected: Bool = false
    public var canFollow: Bool = false, followed: Bool = false
    public var likeCount: Int64 = 0, commentCount: Int64 = 0
}

public struct PlaySession: Codable, Identifiable, Sendable {
    public var sessionId: String
    public var source: Mode
    public var id: String
    public var title: String = "", subtitle: String = "", author: String = "", cover: String = ""
    public var isLive: Bool = false, isVertical: Bool = false
    public var aspectRatio: Float = 16.0 / 9.0
    public var streamUrl: String
    public var streamType: String = ""
    public var headers: [String: String] = [:]
    public var audioUrl: String = ""
    public var durationSec: Int = 0, resumePositionSec: Int = 0
    public var skipIntroSec: Int = 0, skipOutroSec: Int = 0
    public var qualities: [QualityOption] = [], routes: [RouteOption] = [], episodes: [Episode] = []
    public var currentEpisodeIndex: Int = 0
    public var subtitles: [SubtitleTrack] = []
    public var danmaku: DanmakuInfo = DanmakuInfo()
    public var actions: PlayActions = PlayActions()
    public var nextCard: MediaCard?

    public var streamKind: StreamType {
        switch streamType.lowercased() {
        case "hls", "m3u8": return .hls
        case "dash", "mpd": return .dash
        case "mp4", "progressive", "flv", "mkv", "ts": return .progressive
        default:
            let path = streamUrl.components(separatedBy: "?").first?.lowercased() ?? ""
            if path.hasSuffix(".m3u8") { return .hls }
            if path.hasSuffix(".mpd") { return .dash }
            return .progressive
        }
    }
}

public struct ProgressReport: Codable, Sendable {
    public var sessionId: String, source: Mode, id: String
    public var episodeIndex: Int = 0, ref: Int64 = 0
    public var positionSec: Int, durationSec: Int
    public var finished: Bool = false
    public var card: MediaCard
}

public enum InteractAction: String, Codable, Sendable { case like, collect, follow, coin, triple }

public struct InteractRequest: Codable, Sendable {
    public var source: Mode, id: String, action: InteractAction
    public var on: Bool = true, authorId: String = ""
}

public struct Comment: Codable, Identifiable, Sendable {
    public var id: String, author: String = "", avatar: String = "", text: String = ""
    public var timeText: String = "", likeCount: Int64 = 0, replyCount: Int64 = 0
}

public struct CommentPage: Codable, Sendable {
    public var items: [Comment] = [], nextCursor: String = "", hasMore: Bool = false
}

// MARK: - Search / History / TV / Auth / Settings

public struct SearchSection: Codable, Sendable {
    public var source: Mode, label: String = "", items: [MediaCard] = [], error: String = ""
}

public struct SearchResponse: Codable, Sendable { public var sections: [SearchSection] = [] }

public struct SuggestResponse: Codable, Sendable {
    public var suggestions: [String] = [], hot: [String] = [], recent: [String] = []
}

public struct DanmakuItem: Codable, Identifiable, Sendable {
    public var timeSec: Double = 0, text: String
    public var color: String = "", mode: String = "", size: Int = 25
    public var id: String { "\(timeSec)-\(text)" }
}

public struct DanmakuPage: Codable, Sendable { public var items: [DanmakuItem] = [] }
public struct HistoryResponse: Codable, Sendable { public var items: [MediaCard] = [] }

public struct SourceEntry: Codable, Identifiable, Sendable {
    public var id: String, name: String = "", url: String = "", kind: String = "", active: Bool = false
}

public struct TvboxSources: Codable, Sendable {
    public var subscriptions: [SourceEntry] = [], disks: [SourceEntry] = [], lives: [SourceEntry] = []
    public var activeSubId: String = "", tmdbKey: String = "", skippedType3: [String] = []
}

public struct DiskEntry: Codable, Identifiable, Sendable {
    public var id: String = "", cover: String = "", name: String, path: String
    public var isDir: Bool = false, size: Int64 = 0, isVideo: Bool = false, url: String = ""
    public var idKey: String { id.isEmpty ? path : id }
}

public struct DiskListing: Codable, Sendable { public var entries: [DiskEntry] = [] }

public struct LiveChannel: Codable, Identifiable, Sendable {
    public var id: String, name: String, logo: String = "", urls: [String] = [], group: String = ""
}

public struct LiveGroup: Codable, Identifiable, Sendable { public var name: String, channels: [LiveChannel] = [] }
public struct LiveGroups: Codable, Sendable { public var groups: [LiveGroup] = [] }

public struct AuthModeStatus: Codable, Sendable {
    public var signedIn: Bool = false, account: String = "", needsLogin: Bool = false
}

public struct AuthStatus: Codable, Sendable { public var modes: [String: AuthModeStatus] = [:] }

public struct QrStart: Codable, Sendable {
    public var sessionId: String, qrUrl: String = "", userCode: String = ""
    public var verificationUrl: String = "", expiresInSec: Int = 180, pollIntervalSec: Int = 2, hint: String = ""
}

public struct QrPoll: Codable, Sendable {
    public var status: String = "waiting", account: String = "", message: String = ""
    public var qrUrl: String = "", slowDown: Bool = false
    public var done: Bool { ["confirmed", "success", "ok"].contains(status) }
    public var dead: Bool { ["expired", "failed", "canceled"].contains(status) }
}

public struct TvSettings: Codable, Sendable {
    public var theme: String = "dark"
    public var oledPureBlack: Bool = false
    public var proxyUrl: String = ""
    public var skipLive: Bool = false
    public var autoplayNext: Bool = true
    public var danmaku: Bool = true
    public var danmakuDensity: Float = 0.6
    public var danmakuSize: Float = 1.0
    public var danmakuOpacity: Float = 0.85
    public var danmakuArea: Float = 0.35
    public var danmakuBlock: [String] = []
    public var subtitles: Bool = true
    public var subtitleBilingual: Bool = true
    public var subtitleSize: Float = 1.0
    public var skipIntroOutro: Bool = true
    public var tiktokRegion: String = "US"
    public var defaultMode: Mode = .tvbox
    public var preferredQuality: String = ""

    enum CodingKeys: String, CodingKey {
        case theme, oledPureBlack, proxyUrl, skipLive
        case autoplayNext = "autoNext"
        case danmaku, danmakuDensity
        case danmakuSize = "danmakuSize"
        case danmakuOpacity, danmakuArea, danmakuBlock, subtitles
        case subtitleBilingual = "subtitleBilingual"
        case subtitleSize = "subtitleSize"
        case skipIntroOutro, tiktokRegion, defaultMode, preferredQuality
    }
}

public struct Health: Codable, Sendable {
    public var ok: Bool = false, version: String = "", remoteWebUrl: String = "", companionOnline: Bool = false
}

public struct WebAuthCookie: Codable, Sendable { public var name: String, value: String }

public struct CompanionPeer: Codable, Identifiable, Sendable {
    public var id: String = "", name: String = "", host: String, port: Int
    public var version: String = ""
    enum CodingKeys: String, CodingKey { case id, name, host, port, version = "ver" }
}

public struct CompanionPeers: Codable, Sendable { public var peers: [CompanionPeer] = [] }
public struct PairRequest: Codable, Sendable { public var host: String, port: Int, code: String }
public struct PairResult: Codable, Sendable { public var paired: Bool = false, peerId: String = "", peerName: String = "" }
public struct CompanionStatus: Codable, Sendable {
    public var paired: Bool = false, online: Bool = false, peerId: String = "", peerName: String = ""
    public var capabilities: [String] = [], lastSyncAt: String = ""
}
public struct ProxyUpdate: Codable, Sendable { public var proxyUrl: String }

// MARK: - Errors / Core lifecycle

public enum ErrorAction: String, Codable, Sendable { case none, login, proxy, companion, retry }

public struct ErrorDetail: Codable, Sendable {
    public var code: String = "", message: String = "", action: ErrorAction = .none
}

public struct ErrorBody: Codable, Sendable { public var error: ErrorDetail = ErrorDetail() }

public struct CoreStartConfig: Codable, Sendable {
    public var deviceId: String, deviceName: String, appVersion: String
    public var systemProxy: String = ""
    public var enableRemoteWeb: Bool = true
    public var apiPort: Int = 0, remotePort: Int = 0

    enum CodingKeys: String, CodingKey {
        case deviceId, deviceName, appVersion, systemProxy, enableRemoteWeb
        case apiPort, remotePort
    }
}

public struct CoreEndpoint: Codable, Sendable {
    public var apiBaseUrl: String = "", mediaBaseUrl: String = "", remoteWebUrl: String = ""
    public var token: String = "", error: String = ""

    public init(apiBaseUrl: String = "", mediaBaseUrl: String = "", remoteWebUrl: String = "", token: String = "", error: String = "") {
        self.apiBaseUrl = apiBaseUrl
        self.mediaBaseUrl = mediaBaseUrl
        self.remoteWebUrl = remoteWebUrl
        self.token = token
        self.error = error
    }
}

// MARK: - Public memberwise initializers
// Swift synthesises memberwise initializers at internal access for public structs,
// so UI/App targets need explicit public inits for the types they construct.

public extension MediaCard {
    init(source: Mode, id: String, title: String = "", subtitle: String = "", author: String = "", authorId: String = "",
         cover: String = "", coverFormat: CoverFormat = .auto, aspect: Aspect = .landscape, badge: String = "",
         score: String = "", durationSec: Int = 0, progressSec: Int = 0, episode: Int = 0, totalEpisodes: Int = 0,
         ref: Int64 = 0, isLive: Bool = false, isVertical: Bool = false, watchedAt: String? = nil,
         extra: [String: AnyCodable] = [:]) {
        self.source = source
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.author = author
        self.authorId = authorId
        self.cover = cover
        self.coverFormat = coverFormat
        self.aspect = aspect
        self.badge = badge
        self.score = score
        self.durationSec = durationSec
        self.progressSec = progressSec
        self.episode = episode
        self.totalEpisodes = totalEpisodes
        self.ref = ref
        self.isLive = isLive
        self.isVertical = isVertical
        self.watchedAt = watchedAt
        self.extra = extra
    }
}

public extension PlayRequest {
    init(source: Mode, id: String, routeId: String = "", episodeIndex: Int = 0, episodeId: String = "",
         quality: String = "", extra: [String: AnyCodable] = [:]) {
        self.source = source
        self.id = id
        self.routeId = routeId
        self.episodeIndex = episodeIndex
        self.episodeId = episodeId
        self.quality = quality
        self.extra = extra
    }
}

public extension InteractRequest {
    init(source: Mode, id: String, action: InteractAction, on: Bool = true, authorId: String = "") {
        self.source = source
        self.id = id
        self.action = action
        self.on = on
        self.authorId = authorId
    }
}

public extension ProgressReport {
    init(sessionId: String, source: Mode, id: String, episodeIndex: Int = 0, ref: Int64 = 0,
         positionSec: Int, durationSec: Int, finished: Bool = false, card: MediaCard) {
        self.sessionId = sessionId
        self.source = source
        self.id = id
        self.episodeIndex = episodeIndex
        self.ref = ref
        self.positionSec = positionSec
        self.durationSec = durationSec
        self.finished = finished
        self.card = card
    }
}

public extension PairRequest {
    init(host: String, port: Int, code: String) {
        self.host = host
        self.port = port
        self.code = code
    }
}

public extension TvSettings {
    init(theme: String = "dark", oledPureBlack: Bool = false, proxyUrl: String = "", skipLive: Bool = false,
         autoplayNext: Bool = true, danmaku: Bool = true, danmakuDensity: Float = 0.6,
         danmakuSize: Float = 1.0, danmakuOpacity: Float = 0.85, danmakuArea: Float = 0.35,
         danmakuBlock: [String] = [], subtitles: Bool = true, subtitleBilingual: Bool = true,
         subtitleSize: Float = 1.0, skipIntroOutro: Bool = true, tiktokRegion: String = "US",
         defaultMode: Mode = .tvbox, preferredQuality: String = "") {
        self.theme = theme
        self.oledPureBlack = oledPureBlack
        self.proxyUrl = proxyUrl
        self.skipLive = skipLive
        self.autoplayNext = autoplayNext
        self.danmaku = danmaku
        self.danmakuDensity = danmakuDensity
        self.danmakuSize = danmakuSize
        self.danmakuOpacity = danmakuOpacity
        self.danmakuArea = danmakuArea
        self.danmakuBlock = danmakuBlock
        self.subtitles = subtitles
        self.subtitleBilingual = subtitleBilingual
        self.subtitleSize = subtitleSize
        self.skipIntroOutro = skipIntroOutro
        self.tiktokRegion = tiktokRegion
        self.defaultMode = defaultMode
        self.preferredQuality = preferredQuality
    }
}
