import SwiftUI
import AVKit
import Combine

/// Native AVPlayer screen driven by a Go-core PlaySession (mirrors PlayerScreens.kt).
@MainActor
struct PlayerView: View {
    @ObservedObject var state: AppState
    let session: PlaySession
    @Environment(\.dismiss) private var dismiss

    @StateObject private var controller: PlayerController
    @State private var showDrawer = false
    @State private var drawerTab: DrawerTab = .episodes

    init(state: AppState, session: PlaySession) {
        self.state = state
        self.session = session
        _controller = StateObject(wrappedValue: PlayerController(session: session))
    }

    enum DrawerTab: String, CaseIterable { case episodes, comments, danmaku, subtitles }

    var body: some View {
        ZStack {
            AppTheme.ground.ignoresSafeArea()
            VStack(spacing: 0) {
                // Video
                ZStack {
                    if let player = controller.player {
                        VideoPlayer(player: player)
                            .onAppear { controller.applyHeaders(); controller.play() }
                    } else {
                        Color.black
                    }
                    DanmakuOverlay(items: controller.danmakuItems, time: controller.currentTime)
                        .allowsHitTesting(false)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .aspectRatio(CGFloat(session.aspectRatio), contentMode: .fit)

                // Controls
                HStack(spacing: 18) {
                    Button { controller.togglePlay() } label: {
                        Image(systemName: controller.isPlaying ? "pause.fill" : "play.fill")
                    }
                    Text(formatTime(controller.currentTime)).foregroundColor(.white)
                    Slider(value: Binding(
                        get: { controller.currentTime },
                        set: { controller.seek(to: $0) }
                    ), in: 0...max(1, controller.duration))
                    .tint(AppTheme.accent(session.source))
                    Text(formatTime(controller.duration)).foregroundColor(AppTheme.textDim)

                    Menu {
                        ForEach(session.qualities) { q in
                            Button { Task { await switchQuality(q.id) } } label: {
                                Label(q.label.isEmpty ? q.id : q.label, systemImage: q.active ? "checkmark" : "")
                            }
                        }
                    } label: { Image(systemName: "gearshape") }

                    Menu {
                        ForEach(session.subtitles) { track in
                            Button { controller.selectSubtitle(track) } label: { Text(track.label) }
                        }
                    } label: { Image(systemName: "captions.bubble") }

                    Button { showDrawer.toggle() } label: { Image(systemName: "sidebar.right") }
                }
                .padding(.horizontal, 20)
                .frame(height: 56)
                .foregroundColor(.white)
                .background(AppTheme.surface)

                // Title bar
                HStack {
                    VStack(alignment: .leading) {
                        Text(session.title).font(.headline).foregroundColor(.white)
                        Text(session.author).font(.caption).foregroundColor(AppTheme.textDim)
                    }
                    Spacer()
                    HStack(spacing: 14) {
                        ActionButton(icon: "heart.fill", active: session.actions.liked, count: session.actions.likeCount) {
                            Task { await interact(.like, on: !session.actions.liked) }
                        }
                        ActionButton(icon: "bookmark.fill", active: session.actions.collected, count: 0) {
                            Task { await interact(.collect, on: !session.actions.collected) }
                        }
                        if session.actions.canFollow {
                            ActionButton(icon: "person.badge.plus", active: session.actions.followed, count: 0) {
                                Task { await interact(.follow, on: !session.actions.followed) }
                            }
                        }
                    }
                }
                .padding(16)
            }

            // Right drawer
            if showDrawer {
                HStack {
                    Spacer()
                    DrawerView(state: state, session: session, tab: $drawerTab, controller: controller)
                        .frame(width: 360)
                        .transition(.move(edge: .trailing))
                }
            }
        }
        .animation(.easeInOut, value: showDrawer)
        .task {
            await controller.startDanmaku(client: state.client)
        }
        .onDisappear {
            controller.reportProgressIfNeeded(client: state.client, state: state)
            controller.stop()
        }
        .overlay(alignment: .topLeading) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left").font(.title2).foregroundColor(.white)
                    .padding(10).background(.black.opacity(0.5)).clipShape(Circle())
            }
            .buttonStyle(.plain)
            .padding(16)
        }
    }

    private func formatTime(_ seconds: Double) -> String {
        let total = Int(seconds), m = total / 60, s = total % 60
        return String(format: "%d:%02d", m, s)
    }

    private func switchQuality(_ id: String) async {
        guard let client = state.client else { return }
        guard let card = state.playbackQueue?.current else { return }
        let request = PlayRequest(
            source: card.source, id: card.id, routeId: "", episodeIndex: session.currentEpisodeIndex,
            quality: id, extra: card.extra,
        )
        if let next = try? await client.play(request) {
            state.playSession = next
        }
    }

    private func interact(_ action: InteractAction, on: Bool) async {
        guard let client = state.client else { return }
        guard let result = try? await client.interact(InteractRequest(
            source: session.source, id: session.id, action: action, on: on, authorId: "",
        )) else { return }
        // Refresh the session so action buttons (liked / collected / followed) update.
        state.playSession = updatedSession(with: result)
    }

    private func updatedSession(with actions: PlayActions) -> PlaySession {
        var copy = session
        copy.actions = actions
        return copy
    }
}

private struct ActionButton: View {
    let icon: String, active: Bool, count: Int64
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: icon).foregroundColor(active ? AppTheme.danger : .white)
                if count > 0 { Text("\(count)").font(.caption2).foregroundColor(AppTheme.textDim) }
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Player controller

@MainActor
final class PlayerController: ObservableObject {
    @Published private(set) var isPlaying = false
    @Published private(set) var currentTime: Double = 0
    @Published private(set) var duration: Double = 0
    @Published var danmakuItems: [DanmakuItem] = []

    let player: AVPlayer?
    private let session: PlaySession
    private var timeObserver: Any?
    private var danmakuTask: Task<Void, Never>?
    private var lastReported: Double = 0

    init(session: PlaySession) {
        self.session = session
        if let url = URL(string: session.streamUrl) {
            self.player = AVPlayer(url: url)
        } else {
            self.player = nil
        }
        duration = Double(session.durationSec)
        if session.resumePositionSec > 0 { seek(to: Double(session.resumePositionSec)) }
        timeObserver = player?.addPeriodicTimeObserver(
            forInterval: CMTime(value: 1, timescale: 2), queue: .main
        ) { [weak self] time in
            guard let self else { return }
            let seconds = time.seconds.isFinite ? time.seconds : 0
            Task { @MainActor in self.currentTime = seconds }
        }
    }

    func applyHeaders() {
        // AVPlayer headers for HLS: use AVURLAsset with httpHeaders when available.
        guard !session.headers.isEmpty, let url = URL(string: session.streamUrl) else { return }
        let asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": session.headers])
        let item = AVPlayerItem(asset: asset)
        player?.replaceCurrentItem(with: item)
    }

    func play() { player?.play(); isPlaying = true }
    func pause() { player?.pause(); isPlaying = false }
    func togglePlay() { isPlaying ? pause() : play() }
    func seek(to seconds: Double) {
        let time = CMTime(value: Int64(seconds * 1000), timescale: 1000)
        player?.seek(to: time)
        currentTime = seconds
    }

    func selectSubtitle(_ track: SubtitleTrack) {
        guard let player, let group = player.currentItem?.asset.mediaSelectionGroup(forMediaCharacteristic: .legible),
              let option = group.options.first(where: { $0.displayName?.contains(track.label) == true }) else { return }
        player.currentItem?.select(option, in: group)
    }

    func startDanmaku(client: CoreClient?) async {
        guard session.danmaku.supported, session.danmaku.mode == .vod,
              !session.danmaku.endpoint.isEmpty, let client else { return }
        danmakuTask = Task {
            while !Task.isCancelled {
                let segment = Int(currentTime / 360) + 1
                if let items = try? await client.danmaku(endpoint: session.danmaku.endpoint, segment: segment) {
                    await MainActor.run { danmakuItems = items }
                }
                try? await Task.sleep(nanoseconds: 340_000_000_000)
            }
        }
    }

    func reportProgressIfNeeded(client: CoreClient?, state: AppState) {
        guard let client, currentTime - lastReported >= 2 else { return }
        lastReported = currentTime
        guard let card = state.playbackQueue?.current else { return }
        let report = ProgressReport(
            sessionId: session.sessionId, source: session.source, id: session.id,
            episodeIndex: session.currentEpisodeIndex, ref: card.ref,
            positionSec: Int(currentTime), durationSec: Int(duration),
            finished: duration > 0 && currentTime >= duration - 1,
            card: card,
        )
        Task { try? await client.reportProgress(report) }
    }

    func stop() {
        danmakuTask?.cancel()
        if let timeObserver { player?.removeTimeObserver(timeObserver) }
        player?.pause()
    }
}

// MARK: - Danmaku overlay

struct DanmakuOverlay: View {
    let items: [DanmakuItem]
    let time: Double

    var body: some View {
        GeometryReader { geo in
            ZStack {
                ForEach(visible.prefix(24), id: \.id) { item in
                    Text(item.text)
                        .font(.system(size: max(14, CGFloat(item.size))))
                        .foregroundColor(.white)
                        .shadow(radius: 2)
                        .position(x: geo.size.width - CGFloat((item.timeSec - time).truncatingRemainder(dividingBy: 8)) / 8 * geo.size.width,
                                  y: CGFloat(hash(item.id) % 8) * 34 + 40)
                }
            }
        }
        .allowsHitTesting(false)
    }

    private var visible: [DanmakuItem] {
        items.filter { $0.timeSec >= time - 1 && $0.timeSec <= time + 8 }
    }

    private func hash(_ s: String) -> Int {
        var h = 0
        for c in s.unicodeScalars { h = (h &* 31) &+ Int(c.value) }
        return abs(h)
    }
}

// MARK: - Drawer

private struct DrawerView: View {
    @ObservedObject var state: AppState
    let session: PlaySession
    @Binding var tab: PlayerView.DrawerTab
    @ObservedObject var controller: PlayerController

    var body: some View {
        VStack(spacing: 0) {
            Picker("抽屉", selection: $tab) {
                ForEach(PlayerView.DrawerTab.allCases, id: \.self) { t in
                    Text(t.rawValue).tag(t)
                }
            }
            .pickerStyle(.segmented)
            .padding()

            ScrollView {
                switch tab {
                case .episodes:
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 52))], spacing: 8) {
                        ForEach(session.episodes, id: \.idKey) { ep in
                            Button {
                                Task { await state.play(card: currentCard, episodeIndex: ep.index) }
                            } label: {
                                Text("\(ep.index + 1)").frame(width: 46, height: 36)
                                    .background(ep.index == session.currentEpisodeIndex ? AppTheme.accent(session.source) : AppTheme.surfaceHigh)
                                    .foregroundColor(.white).clipShape(RoundedRectangle(cornerRadius: 6))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding()
                case .comments:
                    ForEach(state.comments) { c in
                        VStack(alignment: .leading) {
                            Text(c.author).font(.caption).foregroundColor(AppTheme.textDim)
                            Text(c.text).foregroundColor(.white)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 4)
                    }
                    .padding()
                case .danmaku:
                    ForEach(controller.danmakuItems.prefix(100)) { d in
                        Text("\(formatTime(d.timeSec))  \(d.text)")
                            .font(.caption).foregroundColor(AppTheme.textDim)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding()
                case .subtitles:
                    ForEach(session.subtitles) { track in
                        Button { controller.selectSubtitle(track) } label: {
                            HStack {
                                Text(track.label).foregroundColor(.white)
                                if track.bilingual { Text("双语").font(.caption2).foregroundColor(AppTheme.textFaint) }
                            }
                        }
                        .buttonStyle(.plain).padding(.vertical, 4)
                    }
                    .padding()
                }
            }
        }
        .background(AppTheme.surfaceHigh)
    }

    private var currentCard: MediaCard {
        state.playbackQueue?.current ?? MediaCard(source: session.source, id: session.id, title: session.title, cover: session.cover)
    }

    private func formatTime(_ seconds: Double) -> String {
        let total = Int(seconds)
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
