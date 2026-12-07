import SwiftUI

// MARK: - Search

struct SearchView: View {
    @ObservedObject var state: AppState
    @State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                TextField("搜索 \(state.mode.fallbackLabel)…", text: $text)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { Task { await state.search(text) } }
                Button("搜索") { Task { await state.search(text) } }
                    .buttonStyle(.borderedProminent)
                Button("全部来源") { Task { await state.searchAll(text) } }
                    .buttonStyle(.bordered)
            }
            .padding(.horizontal, 24).padding(.top, 16)

            if let suggest = state.suggestions, text.isEmpty == false {
                ScrollView(.horizontal) {
                    HStack {
                        ForEach(suggest.suggestions + suggest.hot, id: \.self) { word in
                            Button(word) { text = word; Task { await state.search(word) } }
                                .buttonStyle(.bordered)
                        }
                    }
                }
                .padding(.horizontal, 24)
            }

            ScrollView {
                if let results = state.searchResults {
                    ForEach(results.sections, id: \.source) { section in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(section.label.isEmpty ? section.source.fallbackLabel : section.label)
                                    .font(.title3).foregroundColor(.white)
                                if !section.error.isEmpty {
                                    Text(section.error).font(.caption).foregroundColor(AppTheme.danger)
                                }
                            }
                            ScrollView(.horizontal) {
                                LazyHStack(spacing: 12) {
                                    ForEach(section.items) { card in
                                        MediaCardTile(card: card, width: 150) {
                                            Task { await state.openDetail(card) }
                                        }
                                    }
                                }
                            }
                        }
                        .padding(.top, 8)
                    }
                    .padding(24)
                } else {
                    Text("输入关键词开始搜索").foregroundColor(AppTheme.textFaint).padding(40)
                }
            }
        }
        .onChange(of: text) { newValue in
            Task { await state.suggest(newValue) }
        }
    }
}

// MARK: - History

struct HistoryView: View {
    @ObservedObject var state: AppState

    var body: some View {
        VStack(alignment: .leading) {
            HStack {
                Text("观看历史").font(.title2).foregroundColor(.white)
                Spacer()
                Button("刷新") { Task { await state.refreshHistory() } }
            }
            .padding(.horizontal, 24).padding(.top, 16)

            ScrollView {
                let columns = [GridItem(.adaptive(minimum: 190), spacing: 14)]
                LazyVGrid(columns: columns, spacing: 16) {
                    ForEach(state.history) { card in
                        VStack(alignment: .leading, spacing: 6) {
                            ZStack(alignment: .bottomLeading) {
                                CoverImage(card: card)
                                    .aspectRatio(card.aspect.ratio, contentMode: .fit)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                if card.progressSec > 0 {
                                    Rectangle().fill(AppTheme.accent(card.source))
                                        .frame(height: 4)
                                }
                            }
                            Text(card.title.isEmpty ? card.author : card.title)
                                .font(.subheadline).foregroundColor(.white).lineLimit(2)
                            if let watched = card.watchedAt {
                                Text(watched).font(.caption2).foregroundColor(AppTheme.textFaint)
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { Task { await state.openDetail(card) } }
                        .contextMenu {
                            Button(role: .destructive) {
                                Task { await state.deleteHistory(card) }
                            } label: { Label("删除记录", systemImage: "trash") }
                        }
                    }
                }
                .padding(24)
            }
        }
    }
}

// MARK: - Settings

struct SettingsView: View {
    @ObservedObject var state: AppState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("设置").font(.title2).foregroundColor(.white)
                if let settings = state.settings {
                    GroupBox("播放") {
                        Toggle("自动连播", isOn: binding(for: \.autoplayNext))
                        Toggle("跳过直播", isOn: binding(for: \.skipLive))
                        Toggle("跳过片头片尾", isOn: binding(for: \.skipIntroOutro))
                    }
                    GroupBox("字幕") {
                        Toggle("字幕", isOn: binding(for: \.subtitles))
                        Toggle("双语字幕", isOn: binding(for: \.subtitleBilingual))
                    }
                    GroupBox("弹幕") {
                        Toggle("弹幕", isOn: binding(for: \.danmaku))
                        Slider(value: binding(for: \.danmakuOpacity), in: 0...1) { Text("不透明度") }
                    }
                    GroupBox("网络") {
                        TextField("海外代理（http:// 或 socks5://）", text: binding(for: \.proxyUrl))
                            .textFieldStyle(.roundedBorder)
                        Picker("默认模式", selection: binding(for: \.defaultMode)) {
                            ForEach(Mode.allCases, id: \.self) { Text($0.fallbackName).tag($0) }
                        }
                    }
                    Button("保存设置") {
                        Task {
                            if let settings = state.settings {
                                state.settings = try? await state.client?.saveSettings(settings)
                            }
                        }
                    }
                    .buttonStyle(.borderedProminent)
                } else {
                    Text("设置加载中…").foregroundColor(AppTheme.textDim)
                }
                Spacer(minLength: 40)
            }
            .padding(24)
        }
        .task {
            if state.settings == nil { state.settings = try? await state.client?.settings() }
        }
    }

    private func binding<T>(for keyPath: WritableKeyPath<TvSettings, T>) -> Binding<T> {
        Binding(
            get: { state.settings?[keyPath: keyPath] ?? defaultSettings[keyPath: keyPath] },
            set: { if state.settings != nil { state.settings?[keyPath: keyPath] = $0 } }
        )
    }

    private var defaultSettings: TvSettings { TvSettings() }
}

// MARK: - Companion

struct CompanionView: View {
    @ObservedObject var state: AppState
    @State private var peers: [CompanionPeer] = []
    @State private var code = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("客厅伴侣").font(.title2).foregroundColor(.white)
            if let status = state.companionStatus {
                Label(status.paired ? (status.online ? "已配对 · 在线" : "已配对 · 离线") : "未配对",
                      systemImage: status.online ? "checkmark.circle.fill" : "circle")
                    .foregroundColor(status.online ? AppTheme.ok : AppTheme.textDim)
                if status.paired {
                    Button("断开配对") { Task { await state.unpairCompanion() } }
                        .buttonStyle(.bordered)
                }
            }
            ForEach(peers) { peer in
                HStack {
                    VStack(alignment: .leading) {
                        Text(peer.name.isEmpty ? "设备 \(peer.port)" : peer.name).foregroundColor(.white)
                        Text("\(peer.host):\(peer.port)").font(.caption).foregroundColor(AppTheme.textFaint)
                    }
                    Spacer()
                    TextField("配对码", text: $code).textFieldStyle(.roundedBorder).frame(width: 100)
                    Button("配对") { Task { await state.pair(host: peer.host, port: peer.port, code: code) } }
                        .buttonStyle(.bordered)
                }
            }
            Spacer()
        }
        .padding(24)
        .task {
            peers = (try? await state.client?.discoverCompanions()) ?? []
            await state.refreshCompanion()
        }
    }
}

// MARK: - Login

struct LoginView: View {
    @ObservedObject var state: AppState
    let item: LoginSheet
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 20) {
            Text("登录 \(item.item.mode.fallbackName)").font(.title2).foregroundColor(.white)
            if let start = item.item.start {
                if let url = URL(string: start.qrUrl.isEmpty ? start.verificationUrl : start.qrUrl) {
                    AsyncImage(url: url) { phase in
                        if case .success(let image) = phase { image.resizable().scaledToFit().frame(width: 220, height: 220) }
                        else { ProgressView() }
                    }
                }
                if !start.userCode.isEmpty {
                    Text("验证码：\(start.userCode)").foregroundColor(.white)
                }
                Text(item.item.message.isEmpty ? "请使用手机扫描二维码" : item.item.message)
                    .foregroundColor(AppTheme.textDim)
            } else if !item.item.message.isEmpty {
                Text(item.item.message).foregroundColor(AppTheme.danger)
            } else {
                ProgressView()
            }
            Button("取消") { dismiss() }.buttonStyle(.bordered)
        }
        .padding(32)
        .background(AppTheme.surface)
        .task {
            while !Task.isCancelled, state.login != nil {
                await state.pollLogin()
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
    }
}
