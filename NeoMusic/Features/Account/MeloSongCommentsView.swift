import SwiftUI

struct MeloSongCommentsView: View {
    let songID: Int64
    let songTitle: String
    let artistName: String
    let music: NeteaseMusicStore

    @Environment(\.dismiss) private var dismiss
    @State private var selectedTab = 0 // 0 = hot, 1 = latest
    @State private var hotComments: [MeloSongComment] = []
    @State private var latestComments: [MeloSongComment] = []
    @State private var totalCount = 0
    @State private var hasMore = false
    @State private var isLoading = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                VStack(spacing: 6) {
                    if !artistName.isEmpty {
                        Text(artistName)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Picker("评论分类", selection: $selectedTab) {
                        Text("精彩评论\(hotComments.isEmpty ? "" : " (\(hotComments.count))")").tag(0)
                        Text("最新评论\(totalCount > 0 ? " (\(totalCount))" : "")").tag(1)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 16)
                }
                .padding(.top, artistName.isEmpty ? 8 : 2)
                .padding(.bottom, 10)
                .frame(maxWidth: .infinity)
                .background(.bar)
                Divider()

                contentBody
            }
            .navigationTitle(songTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭", systemImage: "xmark", role: .close) { dismiss() }
                }
            }
            .task(id: songID) {
                await loadPage(reset: true)
            }
        }
    }

    @ViewBuilder
    private var contentBody: some View {
        let items = selectedTab == 0 ? hotComments : latestComments
        if isLoading && items.isEmpty {
            VStack(spacing: 12) {
                ProgressView()
                Text("正在加载评论…")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let errorMessage, items.isEmpty {
            ContentUnavailableView {
                Label("加载评论失败", systemImage: "exclamationmark.bubble")
            } description: {
                Text(errorMessage)
            } actions: {
                Button("重试") {
                    Task { await loadPage(reset: true) }
                }
            }
        } else if items.isEmpty {
            ContentUnavailableView(
                selectedTab == 0 ? "暂无精彩评论" : "暂无评论",
                systemImage: "bubble.left",
                description: Text("换个分类看看吧。")
            )
        } else {
            List {
                ForEach(items) { comment in
                    CommentRowView(comment: comment)
                }

                if selectedTab == 1 && hasMore {
                    HStack {
                        Spacer()
                        if isLoading {
                            ProgressView()
                        } else {
                            Button("加载更多评论") {
                                Task { await loadPage(reset: false) }
                            }
                        }
                        Spacer()
                    }
                    .listRowSeparator(.hidden)
                }
            }
            .listStyle(.plain)
            .refreshable {
                await loadPage(reset: true)
            }
        }
    }

    private func loadPage(reset: Bool) async {
        guard !isLoading else { return }
        isLoading = true
        if reset { errorMessage = nil }
        defer { isLoading = false }

        do {
            let offset = reset ? 0 : latestComments.count
            let page = try await music.fetchComments(songID: songID, offset: offset)
            if reset {
                hotComments = page.hotComments
                latestComments = page.comments
                if hotComments.isEmpty && !latestComments.isEmpty {
                    selectedTab = 1
                }
            } else {
                let existingIDs = Set(latestComments.map(\.id))
                latestComments.append(contentsOf: page.comments.filter { !existingIDs.contains($0.id) })
            }
            totalCount = page.totalCount
            hasMore = page.hasMore
            MeloCommentCountStore.shared.update(songID: songID, count: page.totalCount)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct CommentRowView: View {
    let comment: MeloSongComment

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Group {
                if let avatarURL = comment.avatarURL {
                    AsyncImage(url: avatarURL) { phase in
                        if let image = phase.image {
                            image.resizable().scaledToFill()
                        } else {
                            avatarFallback
                        }
                    }
                } else {
                    avatarFallback
                }
            }
            .frame(width: 34, height: 34)
            .clipShape(Circle())

            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(comment.userName)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.primary)
                        HStack(spacing: 6) {
                            if !comment.timeText.isEmpty {
                                Text(comment.timeText)
                            }
                            if let ip = comment.ipLocation {
                                Text("IP属地：\(ip)")
                            }
                        }
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    if comment.likedCount > 0 {
                        HStack(spacing: 3) {
                            Text(formattedLikes(comment.likedCount))
                                .font(.caption)
                                .monospacedDigit()
                            Image(systemName: "hand.thumbsup")
                                .font(.caption2)
                        }
                        .foregroundStyle(.secondary)
                    }
                }

                Text(comment.content)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)

                if let repliedText = comment.repliedContent, !repliedText.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        if let repliedUser = comment.repliedUserName, !repliedUser.isEmpty {
                            Text("@\(repliedUser)")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                        Text(repliedText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(.secondarySystemFill), in: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
        .padding(.vertical, 4)
    }

    private var avatarFallback: some View {
        Circle()
            .fill(Color(.tertiarySystemFill))
            .overlay {
                Image(systemName: "person.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
    }

    private func formattedLikes(_ count: Int) -> String {
        if count >= 10_000 {
            return String(format: "%.1fw", Double(count) / 10_000.0)
        }
        return "\(count)"
    }
}
