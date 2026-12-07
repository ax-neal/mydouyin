import Foundation
import Combine

// MARK: - UI state types

public enum CoreUIState: Sendable {
    case starting, ready
    case failed(String)
}

public enum Page: String, Sendable {
    case feed, search, history, settings, companion
}

public enum Load<T: Sendable>: Sendable {
    case loading
    case ready(T)
    case failed(String)
}

public struct FeedState: Sendable {
    public var load: Load<FeedPage> = .loading
    public var filter: [String: String] = [:]
    public var loadingMore: Bool = false
}

public struct PlaybackQueue: Sendable {
    public var cards: [MediaCard]
    public var index: Int
    public var feedKey: String? = nil
    public var current: MediaCard { cards[index] }

    public func step(_ delta: Int) -> PlaybackQueue? {
        let next = index + delta
        return (0..<cards.count).contains(next) ? PlaybackQueue(cards: cards, index: next, feedKey: feedKey) : nil
    }

    public mutating func append(_ items: [MediaCard]) {
        cards.append(contentsOf: items)
    }
}

public struct ToastItem: Identifiable, Sendable {
    public var id = UUID()
    public var message: String
    public var level: ToastLevel
}

public struct LoginUI: Identifiable, Sendable {
    public var id: Mode { mode }
    public var mode: Mode
    public var start: QrStart?
    public var message: String = ""
}

/// Central observable state, mirroring the Android AppViewModel's responsibilities.
@MainActor
public final class AppState: ObservableObject {
    public static let shared = AppState()

    @Published public var coreState: CoreUIState = .starting
    @Published public var client: CoreClient?
    @Published public var mode: Mode = .tvbox
    @Published public var modes: [ModeInfo] = []
    @Published public var channels: [ChannelTab] = []
    @Published public var channel: String = ""
    @Published public var page: Page = .feed
    @Published public var feed: FeedState = FeedState()
    @Published public var detail: Detail?
    @Published public var playSession: PlaySession?
    @Published public var playbackQueue: PlaybackQueue?
    @Published public var comments: [Comment] = []
    @Published public var history: [MediaCard] = []
    @Published public var searchText: String = ""
    @Published public var searchResults: SearchResponse?
    @Published public var suggestions: SuggestResponse?
    @Published public var authStatus: AuthStatus?
    @Published public var settings: TvSettings?
    @Published public var login: LoginUI?
    @Published public var toast: ToastItem?
    @Published public var companionStatus: CompanionStatus?
    @Published public var tvSources: TvboxSources?
    @Published public var endpoint: CoreEndpoint?

    private var eventTask: Task<Void, Never>?
    private var toastSequence = 0

    private init() {}

    // MARK: - Lifecycle

    public func startCore() async {
        coreState = .starting
        // The synchronous C bridge is quick (loopback listener); hop off main for safety.
        let result = await Task.detached(priority: .userInitiated) { CoreRuntime.start() }.value
        switch result {
        case .failed(let message):
            coreState = .failed(message)
        case .ready(let endpoint):
            self.endpoint = endpoint
            guard let client = try? CoreClient(endpoint: endpoint) else {
                coreState = .failed("内核地址无效")
                return
            }
            self.client = client
            coreState = .ready
            await loadBootstrap()
            startEventStream(client: client)
        }
    }

    public func stopCore() {
        eventTask?.cancel()
        eventTask = nil
        CoreRuntime.stop()
        coreState = .starting
    }

    private func loadBootstrap() async {
        guard let client else { return }
        let loadedModes = try? await client.modes()
        let loadedSettings = try? await client.settings()
        if let loadedModes { modes = loadedModes }
        if let loadedSettings { settings = loadedSettings }
        let preferred = loadedSettings?.defaultMode ?? .tvbox
        let initial = loadedModes?.first { $0.id == preferred }?.id ?? preferred
        await switchMode(initial)
        await refreshHistory()
        await refreshAuth()
    }

    public func switchMode(_ newMode: Mode) async {
        guard let client else { return }
        mode = newMode
        page = .feed
        detail = nil
        playSession = nil
        playbackQueue = nil
        do {
            let tabs = try await client.channels(mode: newMode)
            channels = tabs
            channel = tabs.first?.id ?? "recommend"
            await loadFeed()
        } catch {
            showToast(error.localizedDescription, level: .error)
        }
    }

    public func loadFeed(cursor: String = "", append: Bool = false) async {
        guard let client else { return }
        if append { feed.loadingMore = true }
        do {
            let result = try await client.feed(
                mode: mode, channel: channel, cursor: cursor, filter: feed.filter,
            )
            if append {
                switch feed.load {
                case .ready(var existing):
                    existing.items.append(contentsOf: result.items)
                    existing.shelves.append(contentsOf: result.shelves)
                    existing.nextCursor = result.nextCursor
                    existing.hasMore = result.hasMore
                    feed.load = .ready(existing)
                default:
                    feed.load = .ready(result)
                }
            } else {
                feed.load = .ready(result)
            }
        } catch {
            feed.load = .failed(error.localizedDescription)
        }
        feed.loadingMore = false
    }

    public func openDetail(_ card: MediaCard) async {
        guard let client else { return }
        detail = nil
        do {
            detail = try await client.detail(card: card)
        } catch {
            showToast(error.localizedDescription, level: .error)
        }
    }

    public func play(card: MediaCard, episodeIndex: Int = 0, routeId: String = "", episodeId: String = "") async {
        guard let client else { return }
        let request = PlayRequest(
            source: card.source, id: card.id, routeId: routeId,
            episodeIndex: episodeIndex, episodeId: episodeId,
            quality: settings?.preferredQuality ?? "",
            extra: card.extra,
        )
        do {
            let session = try await client.play(request)
            playSession = session
            if playbackQueue?.feedKey != "\(mode)-\(channel)" {
                let feedCards = currentFeedCards()
                playbackQueue = PlaybackQueue(
                    cards: feedCards,
                    index: max(0, feedCards.firstIndex { $0.id == card.id } ?? 0),
                    feedKey: "\(mode)-\(channel)",
                )
            }
            await loadComments(id: card.id)
        } catch {
            showToast(error.localizedDescription, level: .error)
        }
    }

    private func currentFeedCards() -> [MediaCard] {
        guard case .ready(let page) = feed.load else { return [] }
        if !page.items.isEmpty { return page.items }
        return page.shelves.flatMap { $0.items }
    }

    public func loadComments(id: String) async {
        guard let client else { return }
        do { comments = try await client.comments(mode: mode, id: id).items }
        catch { comments = [] }
    }

    public func advance(_ delta: Int) async {
        guard let queue = playbackQueue, let next = queue.step(delta) else { return }
        playbackQueue = next
        await play(card: next.current)
    }

    public func refreshHistory() async {
        guard let client else { return }
        history = (try? await client.history()) ?? []
    }

    public func refreshAuth() async {
        guard let client else { return }
        authStatus = try? await client.authStatus()
    }

    public func search(_ text: String, mode searchMode: Mode? = nil) async {
        guard let client, !text.isEmpty else { return }
        do {
            searchResults = try await client.search(text, mode: searchMode ?? mode)
        } catch {
            showToast(error.localizedDescription, level: .error)
        }
    }

    public func searchAll(_ text: String) async {
        await search(text, mode: nil)
    }

    public func deleteHistory(_ card: MediaCard) async {
        guard let client else { return }
        do {
            try await client.deleteHistory(source: card.source, id: card.id)
            history.removeAll { $0.id == card.id && $0.source == card.source }
        } catch {
            showToast(error.localizedDescription, level: .error)
        }
    }

    public func refreshCompanion() async {
        guard let client else { return }
        companionStatus = try? await client.companionStatus()
    }

    public func unpairCompanion() async {
        guard let client else { return }
        do {
            try await client.unpair()
            await refreshCompanion()
        } catch {
            showToast(error.localizedDescription, level: .error)
        }
    }

    public func pair(host: String, port: Int, code: String) async {
        guard let client else { return }
        do {
            let result = try await client.pair(PairRequest(host: host, port: port, code: code))
            if result.paired {
                await refreshCompanion()
                showToast("已配对：\(result.peerName)", level: .info)
            } else {
                showToast("配对失败", level: .error)
            }
        } catch {
            showToast(error.localizedDescription, level: .error)
        }
    }

    public func suggest(_ text: String) async {
        guard let client, !text.isEmpty else { return }
        suggestions = try? await client.suggest(text, mode: mode)
    }

    public func startLogin(_ mode: Mode) async {
        guard let client else { return }
        login = LoginUI(mode: mode)
        do {
            let start = try await client.qrStart(mode: mode)
            login?.start = start
        } catch {
            login?.message = error.localizedDescription
        }
    }

    public func pollLogin() async {
        guard let client, let current = login, let start = current.start else { return }
        do {
            let poll = try await client.qrPoll(mode: current.mode, sessionId: start.sessionId)
            if poll.done {
                login = nil
                await refreshAuth()
                showToast("登录成功", level: .info)
            } else if poll.dead {
                login?.message = poll.message.isEmpty ? "二维码已失效" : poll.message
            } else if !poll.message.isEmpty {
                login?.message = poll.message
            }
        } catch {
            login?.message = error.localizedDescription
        }
    }

    public func showToast(_ message: String, level: ToastLevel = .info) {
        toastSequence += 1
        toast = ToastItem(message: message, level: level)
    }

    // MARK: - Event stream

    private func startEventStream(client: CoreClient) {
        eventTask?.cancel()
        eventTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                await self.consumeEvents(client: client)
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
    }

    private func consumeEvents(client: CoreClient) async {
        guard let endpoint = self.endpoint,
              let base = URL(string: endpoint.apiBaseUrl.trimmedSlash()),
              let wsURL = URL(string: "ws://\(base.host ?? "127.0.0.1"):\(base.port ?? 0)/api/v1/events") else { return }
        var request = URLRequest(url: wsURL)
        request.setValue("Bearer \(endpoint.token)", forHTTPHeaderField: "Authorization")
        let session = URLSession(configuration: .ephemeral)
        let socket = session.webSocketTask(with: request)
        socket.resume()
        while !Task.isCancelled {
            do {
                let message = try await socket.receive()
                switch message {
                case .string(let text): await handle(CoreEvent.parse(text))
                case .data(let data):
                    if let text = String(data: data, encoding: .utf8) { await handle(CoreEvent.parse(text)) }
                @unknown default: break
                }
            } catch {
                break
            }
        }
        socket.cancel(with: .goingAway, reason: nil)
    }

    private func handle(_ event: CoreEvent) async {
        switch event {
        case .toast(let message, let level):
            showToast(message, level: level)
        case .authUpdated(_, _, _):
            await refreshAuth()
        case .sourceAdded(_, _):
            if let client { tvSources = try? await client.tvboxSources() }
        case .proxyUpdated(let url):
            settings?.proxyUrl = url
        case .remoteSearch(let query, _):
            searchText = query
            page = .search
            await search(query)
        case .remoteOpen(let source, let id, _):
            guard let client else { return }
            if let card = history.first(where: { $0.id == id }) ?? currentFeedCards().first(where: { $0.id == id }) {
                if source != mode { await switchMode(source) }
                await play(card: card)
            }
        case .companionChanged(let paired, let online, _):
            if var status = companionStatus {
                status.paired = paired
                status.online = online
                companionStatus = status
            }
        default:
            break
        }
    }
}

private extension String {
    var trimmedSlash: String {
        var s = self
        while s.hasSuffix("/") { s.removeLast() }
        return s
    }
}
