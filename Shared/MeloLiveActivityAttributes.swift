import ActivityKit
import Foundation

public struct MeloPlaybackActivityAttributes: ActivityAttributes, Sendable {
    public struct ContentState: Codable, Hashable, Sendable {
        public let isPlaying: Bool
        public let progress: Double
        public let duration: Double
        public let qualityBadge: String

        public init(isPlaying: Bool, progress: Double, duration: Double, qualityBadge: String) {
            self.isPlaying = isPlaying
            self.progress = progress
            self.duration = duration
            self.qualityBadge = qualityBadge
        }
    }

    public let trackID: String
    public let title: String
    public let artist: String
    public let album: String
    public let sourceBadge: String

    public init(trackID: String, title: String, artist: String, album: String, sourceBadge: String) {
        self.trackID = trackID
        self.title = title
        self.artist = artist
        self.album = album
        self.sourceBadge = sourceBadge
    }
}
