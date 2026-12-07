import SwiftUI

struct FeedView: View {
    @ObservedObject var state: AppState

    var body: some View {
        ScrollView {
            switch state.feed.load {
            case .loading:
                ProgressView("加载中…").frame(maxWidth: .infinity, minHeight: 200)
            case .failed(let error):
                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle").font(.largeTitle)
                    Text(error).foregroundColor(AppTheme.textDim)
                    Button("重试") { Task { await state.loadFeed() } }
                }
                .padding(40)
            case .ready(let page):
                LazyVStack(alignment: .leading, spacing: 24) {
                    if let hero = page.hero {
                        HeroCard(card: hero) { Task { await state.openDetail(hero) } }
                    }

                    ForEach(page.shelves) { shelf in
                        VStack(alignment: .leading, spacing: 10) {
                            Text(shelf.title).font(.title3).foregroundColor(.white)
                            ScrollView(.horizontal) {
                                LazyHStack(spacing: 14) {
                                    ForEach(shelf.items) { card in
                                        MediaCardTile(card: card, width: 200) {
                                            Task { await state.openDetail(card) }
                                        }
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                        }
                    }

                    if !page.items.isEmpty {
                        let columns = [GridItem(.adaptive(minimum: 200), spacing: 14)]
                        LazyVGrid(columns: columns, spacing: 18) {
                            ForEach(page.items) { card in
                                MediaCardTile(card: card, width: nil) {
                                    Task { await state.openDetail(card) }
                                }
                            }
                        }
                    }

                    if page.hasMore {
                        Button {
                            Task { await state.loadFeed(cursor: page.nextCursor, append: true) }
                        } label: {
                            if state.feed.loadingMore {
                                ProgressView()
                            } else {
                                Text("加载更多").foregroundColor(AppTheme.accent(state.mode))
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding()
                    }
                }
                .padding(24)
            }
        }
        .id("\(state.mode)-\(state.channel)")
        .sheet(item: Binding(
            get: { state.detail.map { DetailSheet(item: $0) } },
            set: { _ in state.detail = nil }
        )) { sheet in
            DetailView(state: state, detail: sheet.item)
        }
    }
}

private struct DetailSheet: Identifiable {
    let item: Detail
    var id: String { item.card?.id ?? UUID().uuidString }
}

// MARK: - Cards

struct HeroCard: View {
    let card: MediaCard
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .bottomLeading) {
                CoverImage(card: card)
                    .frame(height: 280)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .top, endPoint: .bottom)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                VStack(alignment: .leading, spacing: 6) {
                    if !card.badge.isEmpty {
                        Text(card.badge).font(.caption).padding(6)
                            .background(AppTheme.accent(card.source)).clipShape(Capsule())
                    }
                    Text(card.title.isEmpty ? card.author : card.title).font(.title2).foregroundColor(.white)
                    Text(card.subtitle).font(.subheadline).foregroundColor(AppTheme.textDim).lineLimit(2)
                }
                .padding(20)
            }
        }
        .buttonStyle(.plain)
    }
}

struct MediaCardTile: View {
    let card: MediaCard
    let width: CGFloat?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                CoverImage(card: card)
                    .aspectRatio(card.aspect.ratio, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(alignment: .topTrailing) {
                        if card.durationSec > 0 {
                            Text(formatDuration(card.durationSec))
                                .font(.caption2).padding(4)
                                .background(.black.opacity(0.7)).foregroundColor(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                                .padding(6)
                        }
                    }
                Text(card.title.isEmpty ? card.author : card.title)
                    .font(.subheadline).foregroundColor(.white).lineLimit(2)
                if !card.subtitle.isEmpty {
                    Text(card.subtitle).font(.caption).foregroundColor(AppTheme.textDim).lineLimit(1)
                }
            }
            .frame(width: width, alignment: .leading)
        }
        .buttonStyle(.plain)
    }
}

struct CoverImage: View {
    let card: MediaCard
    @ObservedObject var state = AppState.shared

    var body: some View {
        Group {
            if let urlString = coverURL, let url = URL(string: urlString) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    default:
                        Color.white.opacity(0.08)
                    }
                }
            } else {
                Color.white.opacity(0.08)
            }
        }
    }

    private var coverURL: String? {
        guard !card.cover.isEmpty else { return nil }
        if let client = state.client { return client.imageURL(card.cover, source: card.source) }
        return card.cover
    }
}

private func formatDuration(_ seconds: Int) -> String {
    let m = seconds / 60, s = seconds % 60
    return String(format: "%d:%02d", m, s)
}
