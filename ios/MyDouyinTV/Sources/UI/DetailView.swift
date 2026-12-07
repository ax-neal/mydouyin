import SwiftUI

struct DetailView: View {
    @ObservedObject var state: AppState
    let detail: Detail
    @Environment(\.dismiss) private var dismiss
    @State private var selectedRouteId: String = ""
    @State private var showComments = false

    private var card: MediaCard? { detail.card }

    var body: some View {
        NavigationStack {
            ScrollView {
                if let card {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack(alignment: .top, spacing: 16) {
                            CoverImage(card: card)
                                .frame(width: 160, height: 210)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                            VStack(alignment: .leading, spacing: 8) {
                                Text(card.title).font(.title2).foregroundColor(.white)
                                if !card.author.isEmpty {
                                    Label(card.author, systemImage: "person.circle")
                                        .foregroundColor(AppTheme.textDim)
                                }
                                if !card.score.isEmpty {
                                    Label(card.score, systemImage: "star.fill")
                                        .foregroundColor(.yellow)
                                }
                                HStack {
                                    if detail.canCollect {
                                        Button(detail.collected ? "已收藏" : "收藏") {
                                            Task { await toggle(.collect, on: !detail.collected) }
                                        }
                                    }
                                    if detail.canFollow {
                                        Button(detail.followed ? "已关注" : "关注") {
                                            Task { await toggle(.follow, on: !detail.followed) }
                                        }
                                    }
                                }
                                .buttonStyle(.bordered)
                            }
                        }

                        Button {
                            Task {
                                await state.play(
                                    card: card,
                                    episodeIndex: detail.resumeEpisodeIndex,
                                    routeId: selectedRouteId.isEmpty ? (detail.routes.first?.id ?? "") : selectedRouteId,
                                )
                            }
                            dismiss()
                        } label: {
                            Label(detail.resumePositionSec > 0 ? "继续播放" : "开始播放", systemImage: "play.fill")
                                .frame(maxWidth: .infinity)
                                .padding(12)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(AppTheme.accent(card.source))

                        if !detail.description.isEmpty {
                            Text(detail.description).font(.body).foregroundColor(AppTheme.textDim)
                        }
                        if !detail.tags.isEmpty {
                            ScrollView(.horizontal) {
                                HStack {
                                    ForEach(detail.tags, id: \.self) { tag in
                                        Text(tag).font(.caption).padding(6)
                                            .background(AppTheme.surfaceHigh)
                                            .foregroundColor(AppTheme.textDim)
                                            .clipShape(Capsule())
                                    }
                                }
                            }
                        }
                        if !detail.actors.isEmpty {
                            Text("主演：\(detail.actors.joined(separator: "、"))")
                                .font(.subheadline).foregroundColor(AppTheme.textDim)
                        }

                        // Routes + episodes
                        ForEach(detail.routes) { route in
                            VStack(alignment: .leading, spacing: 8) {
                                Button {
                                    selectedRouteId = route.id
                                } label: {
                                    HStack {
                                        Text(route.name.isEmpty ? "默认线路" : route.name)
                                        if selectedRouteId == route.id || (selectedRouteId.isEmpty && route.id == detail.routes.first?.id) {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 56))], spacing: 8) {
                                    ForEach(route.episodes, id: \.idKey) { ep in
                                        Button {
                                            selectedRouteId = route.id
                                            Task {
                                                await state.play(card: card, episodeIndex: ep.index, routeId: route.id, episodeId: ep.id)
                                            }
                                            dismiss()
                                        } label: {
                                            Text("\(ep.index + 1)")
                                                .frame(width: 44, height: 36)
                                                .background(AppTheme.surfaceHigh)
                                                .foregroundColor(.white)
                                                .clipShape(RoundedRectangle(cornerRadius: 6))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }

                        if !detail.related.isEmpty {
                            Text("相关推荐").font(.title3).foregroundColor(.white)
                            ScrollView(.horizontal) {
                                LazyHStack(spacing: 12) {
                                    ForEach(detail.related) { related in
                                        MediaCardTile(card: related, width: 140) {
                                            Task { await state.openDetail(related) }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(20)
                }
            }
            .background(AppTheme.ground)
            .navigationTitle(card?.title ?? "详情")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("评论") { showComments = true }
                }
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("关闭") { dismiss() }
                }
            }
            .sheet(isPresented: $showComments) {
                CommentsView(state: state, card: card)
            }
        }
    }

    private func toggle(_ action: InteractAction, on: Bool) async {
        guard let card else { return }
        guard let client = state.client else { return }
        _ = try? await client.interact(InteractRequest(source: card.source, id: card.id, action: action, on: on, authorId: card.authorId))
        await state.openDetail(card)
    }
}

struct CommentsView: View {
    @ObservedObject var state: AppState
    let card: MediaCard?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(state.comments) { comment in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(comment.author).font(.subheadline).foregroundColor(AppTheme.textDim)
                        Spacer()
                        Text(comment.timeText).font(.caption2).foregroundColor(AppTheme.textFaint)
                    }
                    Text(comment.text).foregroundColor(.white)
                    HStack(spacing: 12) {
                        Label("\(comment.likeCount)", systemImage: "heart")
                        Label("\(comment.replyCount)", systemImage: "bubble.right")
                    }
                    .font(.caption).foregroundColor(AppTheme.textFaint)
                }
                .padding(.vertical, 4)
            }
            .listStyle(.plain)
            .background(AppTheme.ground)
            .navigationTitle("评论")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { state.comments = []; dismiss() }
                }
            }
        }
    }
}
