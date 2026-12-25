import Foundation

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
