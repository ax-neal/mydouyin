import SwiftUI

@MainActor
public struct AppRootView: View {
    @ObservedObject public var state: AppState
    @Environment(\.scenePhase) private var scenePhase

    public init(state: AppState = .shared) {
        self.state = state
    }

    public var body: some View {
        ZStack {
            AppTheme.ground.ignoresSafeArea()
            switch state.coreState {
            case .starting:
                StatusView(title: "正在启动 MyDouyin 内核…")
            case .failed(let message):
                CoreProblemView(message: message) {
                    Task { await state.startCore() }
                }
            case .ready:
                ReadyView(state: state)
            }
        }
        .task {
            if case .starting = state.coreState {
                await state.startCore()
            }
        }
        .onChange(of: scenePhase) { phase in
            if phase == .background {
                CoreRuntime.trimMemory()
            }
        }
    }
}

private struct StatusView: View {
    let title: String
    var body: some View {
        VStack(spacing: 16) {
            ProgressView()
            Text(title).foregroundColor(AppTheme.textDim)
        }
    }
}

private struct CoreProblemView: View {
    let message: String
    let retry: () -> Void
    var body: some View {
        VStack(spacing: 20) {
            Text("内核启动失败").font(.title2).foregroundColor(AppTheme.text)
            Text(message)
                .font(.system(.body, design: .monospaced))
                .foregroundColor(AppTheme.textDim)
                .multilineTextAlignment(.center)
            Button("重试", action: retry).buttonStyle(.borderedProminent)
        }
        .padding(32)
    }
}

private struct ReadyView: View {
    @ObservedObject var state: AppState

    var body: some View {
        VStack(spacing: 0) {
            TopBar(state: state)
            Divider().background(Color.white.opacity(0.1))
            HStack(spacing: 0) {
                RailView(state: state)
                    .frame(width: 210)
                Group {
                    switch state.page {
                    case .feed: FeedView(state: state)
                    case .search: SearchView(state: state)
                    case .history: HistoryView(state: state)
                    case .settings: SettingsView(state: state)
                    case .companion: CompanionView(state: state)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .overlay(alignment: .bottom) {
            if let toast = state.toast {
                ToastView(item: toast)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .animation(.easeInOut, value: state.toast?.id)
                    .padding(.bottom, 24)
                    .task {
                        try? await Task.sleep(nanoseconds: 3_000_000_000)
                        if state.toast?.id == toast.id { state.toast = nil }
                    }
            }
        }
        .accentColor(AppTheme.accent(state.mode, info: state.modes.first { $0.id == state.mode }))
        .sheet(item: Binding(
            get: { state.login.map { LoginSheet(item: $0) } },
            set: { _ in state.login = nil }
        )) { item in
            LoginView(state: state, item: item)
        }
        .fullScreenCover(item: Binding(
            get: { state.playSession.map { PlayerSheet(item: $0) } },
            set: { _ in state.playSession = nil }
        )) { item in
            PlayerView(state: state, session: item.item)
        }
    }
}

struct LoginSheet: Identifiable { let item: LoginUI; var id: Mode { item.mode } }
struct PlayerSheet: Identifiable { let item: PlaySession; var id: String { item.sessionId } }

private struct ToastView: View {
    let item: ToastItem
    var body: some View {
        Text(item.message)
            .font(.subheadline)
            .foregroundColor(.white)
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .background(item.level == .error ? AppTheme.danger : AppTheme.surfaceHigh.opacity(0.95))
            .clipShape(Capsule())
    }
}
