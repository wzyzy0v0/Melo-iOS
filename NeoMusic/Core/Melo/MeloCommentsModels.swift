import Foundation
import Observation

public struct MeloSongComment: Identifiable, Equatable, Sendable {
    public let id: Int64
    public let userName: String
    public let avatarURL: URL?
    public let content: String
    public let likedCount: Int
    public let timeText: String
    public let ipLocation: String?
    public let repliedUserName: String?
    public let repliedContent: String?

    public init(
        id: Int64,
        userName: String,
        avatarURL: URL?,
        content: String,
        likedCount: Int,
        timeText: String,
        ipLocation: String? = nil,
        repliedUserName: String? = nil,
        repliedContent: String? = nil
    ) {
        self.id = id
        self.userName = userName
        self.avatarURL = avatarURL
        self.content = content
        self.likedCount = likedCount
        self.timeText = timeText
        self.ipLocation = ipLocation
        self.repliedUserName = repliedUserName
        self.repliedContent = repliedContent
    }
}

public struct MeloSongCommentsPage: Sendable {
    public let hotComments: [MeloSongComment]
    public let comments: [MeloSongComment]
    public let totalCount: Int
    public let hasMore: Bool

    public init(
        hotComments: [MeloSongComment],
        comments: [MeloSongComment],
        totalCount: Int,
        hasMore: Bool
    ) {
        self.hotComments = hotComments
        self.comments = comments
        self.totalCount = totalCount
        self.hasMore = hasMore
    }
}

@MainActor @Observable
public final class MeloCommentCountStore {
    public static let shared = MeloCommentCountStore()

    public private(set) var counts: [Int64: Int] = [:]

    private init() {}

    public func count(for songID: Int64) -> Int? {
        counts[songID]
    }

    public func update(songID: Int64, count: Int) {
        guard songID > 0, count >= 0 else { return }
        if counts[songID] != count {
            counts[songID] = count
        }
    }

    public func formattedBadge(for songID: Int64) -> String? {
        guard let count = counts[songID], count > 0 else { return nil }
        if count >= 10_000 {
            return "\(count / 10_000)w+"
        }
        return "\(count)"
    }
}
