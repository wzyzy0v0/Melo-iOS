import Foundation

public enum MeloAppGroup {
    public static let identifier = "group.com.wzyzy0v0.melo"
}

public struct MeloWidgetBackdrop: Codable, Equatable, Sendable {
    public let red: Double
    public let green: Double
    public let blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = min(max(red, 0), 1)
        self.green = min(max(green, 0), 1)
        self.blue = min(max(blue, 0), 1)
    }
}

public struct MeloWidgetSnapshot: Codable, Equatable, Sendable {
    public let trackID: String?
    public let title: String
    public let artist: String
    public let album: String
    public let sourceLabel: String
    public let isPlaying: Bool
    public let coverFileName: String?
    public let backdrop: MeloWidgetBackdrop?
    public let updatedAt: Date

    public init(
        trackID: String?,
        title: String,
        artist: String,
        album: String,
        sourceLabel: String,
        isPlaying: Bool,
        coverFileName: String?,
        backdrop: MeloWidgetBackdrop?,
        updatedAt: Date = Date()
    ) {
        self.trackID = trackID
        self.title = title
        self.artist = artist
        self.album = album
        self.sourceLabel = sourceLabel
        self.isPlaying = isPlaying
        self.coverFileName = coverFileName
        self.backdrop = backdrop
        self.updatedAt = updatedAt
    }

    public static let placeholder = MeloWidgetSnapshot(
        trackID: nil,
        title: "Melo",
        artist: "未在播放",
        album: "轻点打开音乐库",
        sourceLabel: "本地",
        isPlaying: false,
        coverFileName: nil,
        backdrop: nil,
        updatedAt: Date(timeIntervalSince1970: 0)
    )
}

public enum MeloWidgetStore {
    private static let snapshotFileName = "now-playing.json"
    private static let coversDirectoryName = "widget-covers"

    public static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: MeloAppGroup.identifier)
    }

    public static var snapshotURL: URL? {
        containerURL?.appending(path: snapshotFileName)
    }

    public static var coversDirectoryURL: URL? {
        containerURL?.appending(path: coversDirectoryName, directoryHint: .isDirectory)
    }

    public static func artworkFileURL(named fileName: String?) -> URL? {
        guard let fileName, !fileName.isEmpty,
              !fileName.contains("/"), !fileName.contains(".."),
              let directory = coversDirectoryURL else {
            return nil
        }
        return directory.appending(path: fileName)
    }

    public static func load() -> MeloWidgetSnapshot {
        guard let url = snapshotURL,
              let data = try? Data(contentsOf: url),
              let snapshot = try? JSONDecoder().decode(MeloWidgetSnapshot.self, from: data) else {
            return .placeholder
        }
        return snapshot
    }

    @discardableResult
    public static func save(_ snapshot: MeloWidgetSnapshot, artworkData: Data? = nil) -> Bool {
        guard let containerURL, let snapshotURL, let coversDirectoryURL else {
            return false
        }
        do {
            try FileManager.default.createDirectory(at: containerURL, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: coversDirectoryURL, withIntermediateDirectories: true)

            if let artworkData, let fileName = snapshot.coverFileName,
               let target = artworkFileURL(named: fileName) {
                try artworkData.write(to: target, options: .atomic)
                // Clean up stale cover files to keep App Group storage small.
                if let entries = try? FileManager.default.contentsOfDirectory(
                    at: coversDirectoryURL,
                    includingPropertiesForKeys: nil
                ) {
                    for entry in entries where entry.lastPathComponent != fileName {
                        try? FileManager.default.removeItem(at: entry)
                    }
                }
            }

            let data = try JSONEncoder().encode(snapshot)
            try data.write(to: snapshotURL, options: .atomic)
            return true
        } catch {
            return false
        }
    }
}
