import Foundation

/// HTTP error carrying the Go core's contract error body.
public struct CoreException: Error, LocalizedError {
    public let status: Int
    public let detail: ErrorDetail
    public var errorDescription: String? { detail.message.isEmpty ? "HTTP \(status)" : detail.message }
}

/// Typed client for the Go core's loopback API, mirroring tv/android CoreClient.kt.
/// Every `/api/v1` request carries `Authorization: Bearer <token>` and bypasses any system proxy.
public final class CoreClient: @unchecked Sendable {
    public let endpoint: CoreEndpoint
    private let api: URL
    private let session: URLSession
    private let decoder = CoreJson.decoder
    private let encoder = CoreJson.encoder

    public init(endpoint: CoreEndpoint) throws {
        guard let url = URL(string: endpoint.apiBaseUrl.trimmedTrailingSlash()), url.scheme != nil else {
            throw CoreClientError.badEndpoint(endpoint.apiBaseUrl)
        }
        self.endpoint = endpoint
        self.api = url
        // No proxy: the core listens on this device's loopback only.
        let cfg = URLSessionConfiguration.ephemeral
        cfg.connectionProxyDictionary = [:]
        cfg.timeoutIntervalForRequest = 45
        cfg.timeoutIntervalForResource = 60
        cfg.httpMaximumConnectionsPerHost = 16
        self.session = URLSession(configuration: cfg)
    }

    public enum CoreClientError: Error, LocalizedError {
        case badEndpoint(String)
        case badURL(String)
        public var errorDescription: String? {
            switch self {
            case .badEndpoint(let s): return "内核地址无效：\(s)"
            case .badURL(let s): return "URL 无效：\(s)"
            }
        }
    }

    // MARK: - URL helpers

    private func v1(_ segments: [String]) throws -> URL {
        var url = api.appendingPathComponent("api", isDirectory: true)
            .appendingPathComponent("v1", isDirectory: true)
        for s in segments { url = url.appendingPathComponent(s) }
        return url
    }

    private func v1(_ segments: String...) throws -> URL { try v1(segments) }

    private func query(_ url: URL, _ items: [String: String?]) throws -> URL {
        guard var comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            throw CoreClientError.badURL(url.absoluteString)
        }
        comps.queryItems = items.compactMap { key, value in
            value.map { URLQueryItem(name: key, value: $0) }
        }
        guard let result = comps.url else { throw CoreClientError.badURL(url.absoluteString) }
        return result
    }

    public func isCoreURL(_ url: URL) -> Bool {
        url.host == api.host && url.port == api.port
    }

    /// URL of the core's image proxy (handles Referer, overseas proxy, HEIC conversion).
    public func imageURL(_ urlString: String, source: Mode) -> String {
        guard let parsed = URL(string: urlString), isCoreURL(parsed) == false else { return urlString }
        guard let base = try? v1("image") else { return urlString }
        let withQuery = (try? query(base, ["url": urlString, "source": source.id])) ?? base
        return withQuery.absoluteString
    }

    // MARK: - Request plumbing

    private func data(_ request: URLRequest) async throws -> Data {
        var req = request
        if req.value(forHTTPHeaderField: "Authorization") == nil {
            req.setValue("Bearer \(endpoint.token)", forHTTPHeaderField: "Authorization")
        }
        let (body, response) = try await session.data(for: req)
        let http = response as? HTTPURLResponse
        let status = http?.statusCode ?? 0
        if !(200..<300).contains(status) {
            let detail = (try? decoder.decode(ErrorBody.self, from: body))?.error ?? ErrorDetail()
            throw CoreException(status: status, detail: detail.message.isEmpty ? ErrorDetail(message: "HTTP \(status)") : detail)
        }
        return body
    }

    private func get<T: Decodable>(_ url: URL) async throws -> T {
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        return try decoder.decode(T.self, from: try await data(req))
    }

    private func send<T: Decodable>(_ method: String, _ url: URL, body: Data? = nil) async throws -> T {
        var req = URLRequest(url: url)
        req.httpMethod = method
        if let body {
            req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
            req.httpBody = body
        }
        return try decoder.decode(T.self, from: try await data(req))
    }

    private func sendVoid(_ method: String, _ url: URL, body: Data? = nil) async throws {
        var req = URLRequest(url: url)
        req.httpMethod = method
        if let body {
            req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
            req.httpBody = body
        }
        _ = try await data(req)
    }

    private func jsonBody<T: Encodable>(_ value: T) throws -> Data { try encoder.encode(value) }

    // MARK: - Health / modes

    public func health() async throws -> Health { try await get(try v1("health")) }

    public func modes() async throws -> [ModeInfo] {
        let response: ModesResponse = try await get(try v1("modes"))
        return response.modes
    }

    public func channels(mode: Mode) async throws -> [ChannelTab] {
        let response: ChannelsResponse = try await get(try v1("modes", mode.id, "channels"))
        return response.channels
    }

    // MARK: - Browsing

    public func feed(mode: Mode, channel: String, cursor: String = "", filter: [String: String] = [:]) async throws -> FeedPage {
        let filterString = filter.filter { !$0.value.isEmpty }
            .map { key, value in
                let k = key.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? key
                let v = value.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? value
                return "\(k)=\(v)"
            }
            .joined(separator: "&")
        let url = try query(try v1("modes", mode.id, "feed"), [
            "channel": channel, "cursor": cursor, "filter": filterString,
        ])
        return try await get(url)
    }

    public func detail(card: MediaCard) async throws -> Detail {
        let siteKey = card.extra["siteKey"]?.stringValue ?? ""
        let extra = card.extra.isEmpty ? "" : (try? String(data: encoder.encode(card.extra), encoding: .utf8)) ?? ""
        let url = try query(try v1("modes", card.source.id, "detail"), [
            "id": card.id, "siteKey": siteKey, "extra": extra,
        ])
        return try await get(url)
    }

    public func comments(mode: Mode, id: String, cursor: String = "") async throws -> CommentPage {
        try await get(try query(try v1("modes", mode.id, "comments"), ["id": id, "cursor": cursor]))
    }

    // MARK: - Search

    public func search(_ q: String, mode: Mode? = nil, cursor: String = "") async throws -> SearchResponse {
        try await get(try query(try v1("search"), ["q": q, "mode": mode?.id ?? "all", "cursor": cursor]))
    }

    public func suggest(_ q: String, mode: Mode) async throws -> SuggestResponse {
        try await get(try query(try v1("search", "suggest"), ["q": q, "mode": mode.id]))
    }

    public func deleteRecent(_ q: String = "") async throws {
        try await sendVoid("DELETE", try query(try v1("search", "recent"), ["q": q]))
    }

    // MARK: - Playback

    public func play(_ request: PlayRequest) async throws -> PlaySession {
        try await send("POST", try v1("play"), body: try jsonBody(request))
    }

    public func reportProgress(_ report: ProgressReport) async throws {
        try await sendVoid("POST", try v1("play", "progress"), body: try jsonBody(report))
    }

    public func interact(_ request: InteractRequest) async throws -> PlayActions {
        try await send("POST", try v1("play", "interact"), body: try jsonBody(request))
    }

    public func danmaku(endpoint: String, segment: Int) async throws -> [DanmakuItem] {
        let resolved = resolve(endpoint)
        let withQuery = try query(resolved, ["seg": String(segment)])
        let page: DanmakuPage = try await get(withQuery)
        return page.items
    }

    public func subtitleText(_ urlString: String) async throws -> String {
        let data = try await data(URLRequest(url: resolve(urlString)))
        return String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
    }

    private func resolve(_ pathOrURL: String) -> URL {
        if let absolute = URL(string: pathOrURL), absolute.scheme != nil { return absolute }
        return URL(string: pathOrURL, relativeTo: api)?.absoluteURL ?? api.appendingPathComponent(pathOrURL)
    }

    // MARK: - History

    public func history(limit: Int = 60) async throws -> [MediaCard] {
        let response: HistoryResponse = try await get(try query(try v1("hub", "history"), ["limit": String(limit)]))
        return response.items
    }

    public func deleteHistory(source: Mode, id: String) async throws {
        try await sendVoid("DELETE", try query(try v1("hub", "history"), ["source": source.id, "id": id]))
    }

    // MARK: - MyTV sources / disk / live

    public func tvboxSources() async throws -> TvboxSources { try await get(try v1("tvbox", "sources")) }

    public func deleteSource(id: String, kind: String) async throws {
        try await sendVoid("DELETE", try query(try v1("tvbox", "sources", id), ["kind": kind]))
    }

    public func activateSource(id: String) async throws {
        try await sendVoid("POST", try v1("tvbox", "sources", id, "activate"), body: Data())
    }

    public func diskList(sourceId: String, path: String) async throws -> [DiskEntry] {
        let response: DiskListing = try await get(try query(try v1("tvbox", "disk", "list"), ["sourceId": sourceId, "path": path]))
        return response.entries
    }

    public func liveGroups() async throws -> [LiveGroup] {
        let response: LiveGroups = try await get(try v1("tvbox", "live", "groups"))
        return response.groups
    }

    // MARK: - Auth

    public func authStatus() async throws -> AuthStatus { try await get(try v1("auth", "status")) }

    public func qrStart(mode: Mode) async throws -> QrStart {
        try await send("POST", try v1("auth", mode.id, "qr", "start"), body: Data())
    }

    public func qrPoll(mode: Mode, sessionId: String) async throws -> QrPoll {
        try await get(try query(try v1("auth", mode.id, "qr", "poll"), ["sessionId": sessionId]))
    }

    public func importAuth(mode: Mode, cookies: [WebAuthCookie]) async throws -> AuthModeStatus {
        try await send("POST", try v1("auth", mode.id, "import"), body: try jsonBody(cookies))
    }

    public func logout(mode: Mode) async throws {
        try await sendVoid("POST", try v1("auth", mode.id, "logout"), body: Data())
    }

    // MARK: - Settings / native

    public func settings() async throws -> TvSettings { try await get(try v1("settings")) }

    public func saveSettings(_ settings: TvSettings) async throws -> TvSettings {
        try await send("PUT", try v1("settings"), body: try jsonBody(settings))
    }

    public func reportProxy(_ proxy: String) async throws {
        try await sendVoid("POST", try v1("native", "proxy"), body: try jsonBody(ProxyUpdate(proxyUrl: proxy)))
    }

    // MARK: - Companion

    public func discoverCompanions() async throws -> [CompanionPeer] {
        let response: CompanionPeers = try await get(try v1("companion", "discover"))
        return response.peers
    }

    public func pair(_ request: PairRequest) async throws -> PairResult {
        try await send("POST", try v1("companion", "pair"), body: try jsonBody(request))
    }

    public func companionStatus() async throws -> CompanionStatus { try await get(try v1("companion", "status")) }

    public func companionSync() async throws {
        try await sendVoid("POST", try v1("companion", "sync"), body: Data())
    }

    public func unpair() async throws { try await sendVoid("DELETE", try v1("companion", "pair")) }
}

// MARK: - Helpers

private extension String {
    func trimmedTrailingSlash() -> String {
        var s = self
        while s.hasSuffix("/") { s.removeLast() }
        return s
    }
}

private extension AnyCodable {
    var stringValue: String? {
        if case .string(let v) = self { return v }
        return nil
    }
}

