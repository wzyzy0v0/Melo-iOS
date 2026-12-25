import Foundation

/// Cross-platform backup schema compatible with desktop Melo-Music (`schemaVersion: 1`).
public struct MeloBackupEnvelope: Codable, Sendable {
    public let app: String
    public let schemaVersion: Int
    public let exportedAt: String
    public let data: MeloBackupData

    public init(app: String = "Melo", schemaVersion: Int = 1, exportedAt: String? = nil, data: MeloBackupData) {
        self.app = app
        self.schemaVersion = schemaVersion
        self.exportedAt = exportedAt ?? ISO8601DateFormatter().string(from: Date())
        self.data = data
    }
}

public struct MeloBackupPlaylist: Codable, Sendable, Equatable {
    public let id: String
    public let name: String
    public var tracks: [MeloBackupTrack]?
    public var coverUrl: String?
    public var description: String?

    public init(id: String, name: String, tracks: [MeloBackupTrack]? = nil, coverUrl: String? = nil, description: String? = nil) {
        self.id = id
        self.name = name
        self.tracks = tracks
        self.coverUrl = coverUrl
        self.description = description
    }
}

public struct MeloBackupTrack: Codable, Sendable, Equatable {
    public let id: String
    public let rawId: String?
    public let source: String?
    public let title: String
    public let artist: String
    public let album: String?
    public let durationMs: Int?
    public let coverUrl: String?
}

public struct MeloBackupPinnedPlaylist: Codable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let coverUrl: String?
    public let source: String?
}

public struct MeloBackupData: Codable, Sendable {
    public var localPlaylists: [MeloBackupPlaylist]?
    public var likedTrackIds: [String]?
    public var pinnedPlaylists: [MeloBackupPinnedPlaylist]?
    public var trackLyricOffsets: [String: Double]?
    public var transitionMode: String?
    public var crossfadeSeconds: Double?
    public var loudnessNormalization: Bool?
    public var audioCacheEnabled: Bool?
    public var playerSpectrumEnabled: Bool?

    public init(
        localPlaylists: [MeloBackupPlaylist]? = nil,
        likedTrackIds: [String]? = nil,
        pinnedPlaylists: [MeloBackupPinnedPlaylist]? = nil,
        trackLyricOffsets: [String: Double]? = nil,
        transitionMode: String? = nil,
        crossfadeSeconds: Double? = nil,
        loudnessNormalization: Bool? = nil,
        audioCacheEnabled: Bool? = nil,
        playerSpectrumEnabled: Bool? = nil
    ) {
        self.localPlaylists = localPlaylists
        self.likedTrackIds = likedTrackIds
        self.pinnedPlaylists = pinnedPlaylists
        self.trackLyricOffsets = trackLyricOffsets
        self.transitionMode = transitionMode
        self.crossfadeSeconds = crossfadeSeconds
        self.loudnessNormalization = loudnessNormalization
        self.audioCacheEnabled = audioCacheEnabled
        self.playerSpectrumEnabled = playerSpectrumEnabled
    }
}

public struct MeloBackupImportSummary: Equatable, Sendable {
    public let playlists: Int
    public let likes: Int
    public let lyricOffsets: Int
}

public enum MeloBackupService {
    public static func encode(_ data: MeloBackupData) throws -> Data {
        let envelope = MeloBackupEnvelope(data: data)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(envelope)
    }

    public static func decode(_ rawData: Data) throws -> MeloBackupData {
        let decoder = JSONDecoder()
        if let envelope = try? decoder.decode(MeloBackupEnvelope.self, from: rawData) {
            return envelope.data
        }
        return try decoder.decode(MeloBackupData.self, from: rawData)
    }
}
