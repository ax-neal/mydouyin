import SwiftUI

// MARK: - Top bar (brand mode picker)

struct TopBar: View {
    @ObservedObject var state: AppState
    @State private var showModes = false

    var body: some View {
        HStack {
            Button {
                showModes.toggle()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "square.grid.2x2.fill")
                    Text(state.modes.first { $0.id == state.mode }?.name ?? state.mode.fallbackName)
                        .fontWeight(.semibold)
                    Image(systemName: "chevron.down").font(.caption)
                }
                .foregroundColor(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(AppTheme.accent(state.mode, info: state.modes.first { $0.id == state.mode }).opacity(0.85))
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .popover(isPresented: $showModes) {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Mode.allCases, id: \.self) { m in
                        Button {
                            showModes = false
                            Task { await state.switchMode(m) }
                        } label: {
                            Label(m.fallbackName, systemImage: m == state.mode ? "checkmark.circle.fill" : "circle")
                        }
                        .buttonStyle(.plain)
                        .foregroundColor(.white)
                        .padding(8)
                    }
                }
                .padding()
                .background(AppTheme.surfaceHigh)
            }

            Spacer()

            Text(state.channels.first { $0.id == state.channel }?.title ?? state.mode.fallbackLabel)
                .foregroundColor(AppTheme.textDim)

            Spacer()

            HStack(spacing: 18) {
                Button { state.page = .search } label: {
                    Image(systemName: "magnifyingglass")
                }
                Button { Task { await state.refreshHistory() }; state.page = .history } label: {
                    Image(systemName: "clock.arrow.circlepath")
                }
                if state.authStatus?.modes[state.mode.rawValue]?.signedIn == true {
                    Image(systemName: "person.crop.circle.fill")
                        .foregroundColor(AppTheme.ok)
                } else {
                    Button { Task { await state.startLogin(state.mode) } } label: {
                        Image(systemName: "person.crop.circle")
                    }
                }
            }
            .font(.title3)
            .foregroundColor(.white)
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 24)
        .frame(height: 56)
        .background(AppTheme.surface)
    }
}

// MARK: - Left rail

struct RailView: View {
    @ObservedObject var state: AppState

    private var items: [(Page, String, String)] {
        [
            (.feed, "square.grid.2x2", "浏览"),
            (.search, "magnifyingglass", "搜索"),
            (.history, "clock.arrow.circlepath", "历史"),
            (.companion, "iphone.and.arrow.forward", "伴侣"),
            (.settings, "gearshape", "设置"),
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(items, id: \.0) { page, icon, label in
                Button {
                    state.page = page
                    if page == .history { Task { await state.refreshHistory() } }
                    if page == .companion { Task { await state.refreshCompanion() } }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: icon).frame(width: 22)
                        Text(label)
                    }
                    .foregroundColor(state.page == page ? .white : AppTheme.textDim)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(state.page == page ? AppTheme.accent(state.mode).opacity(0.22) : Color.clear)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
            }

            Divider().background(Color.white.opacity(0.1)).padding(.vertical, 10)

            Text("频道").font(.caption).foregroundColor(AppTheme.textFaint).padding(.horizontal, 12)
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(state.channels) { tab in
                        Button {
                            state.channel = tab.id
                            Task { await state.loadFeed() }
                        } label: {
                            Text(tab.title)
                                .foregroundColor(state.channel == tab.id ? .white : AppTheme.textDim)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(10)
                                .background(state.channel == tab.id ? AppTheme.accent(state.mode).opacity(0.16) : Color.clear)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(12)
        .background(AppTheme.surface.opacity(0.6))
    }
}
