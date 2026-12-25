import Foundation
import FrontAMCore
import FrontAMPages
import FrontAMPlayer

public enum MeloDefaultsKey {
    public static let immersiveModeEnabled = "melo.appearance.immersiveMode"
    public static let appTabOrder = "melo.tabs.order"
    public static let appTabHidden = "melo.tabs.hidden"
    public static let wifiQuality = "melo.audio.wifiQuality"
    public static let cellularQuality = "melo.audio.cellularQuality"
    public static let lxFallbackEnabled = "melo.audio.lxFallbackEnabled"
    public static let crossfadeEnabled = "melo.audio.crossfadeEnabled"
    public static let crossfadeSeconds = "melo.audio.crossfadeSeconds"
    public static let loudnessNormalization = "melo.audio.loudnessNormalization"
}

public enum MeloSourceKind: String, Codable, Hashable, Sendable {
    case local
    case netease
    case lx

    public var displayName: String {
        switch self {
        case .local: "本地"
        case .netease: "网易云"
        case .lx: "LX 音源"
        }
    }
}

public enum MeloAudioQualityPreference: String, CaseIterable, Codable, Identifiable, Sendable {
    case standard
    case high
    case lossless
    case hires

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .standard: "标准 (128k)"
        case .high: "高品质 (320k)"
        case .lossless: "无损 (FLAC)"
        case .hires: "Hi-Res (24-bit)"
        }
    }

    public var shortBadge: String {
        switch self {
        case .standard: "STD"
        case .high: "HQ"
        case .lossless: "SQ"
        case .hires: "Hi-Res"
        }
    }

    public var neteaseLevel: String {
        switch self {
        case .standard: "standard"
        case .high: "exhigh"
        case .lossless: "lossless"
        case .hires: "hires"
        }
    }

    /// LX quality fallback chain from requested tier down to standard.
    public var lxFallbackChain: [String] {
        switch self {
        case .hires: ["flac24bit", "flac", "320k", "128k"]
        case .lossless: ["flac", "320k", "128k"]
        case .high: ["320k", "128k"]
        case .standard: ["128k"]
        }
    }

    public var playerQualityKind: PlayerAudioQuality.Kind {
        switch self {
        case .standard: .standard
        case .high: .high
        case .lossless: .lossless
        case .hires: .hiRes
        }
    }
}

public struct MeloTrack: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public var rawId: String?
    public var source: MeloSourceKind
    public var title: String
    public var artist: String
    public var album: String
    public var albumId: String?
    public var trackNumber: Int?
    public var year: Int?
    public var durationMs: Int
    public var coverUrl: String?
    public var localCoverPath: String?
    public var localPath: String?
    public var format: String?
    public var bitrateKbps: Int?
    public var sampleRateHz: Int?
    public var bitDepth: Int?
    public var lossless: Bool
    /// Platform code for LX source resolution (wy / tx / kw / kg / mg).
    public var lxPlatform: String?
    public var addedOrder: Int

    public init(
        id: String,
        rawId: String? = nil,
        source: MeloSourceKind,
        title: String,
        artist: String,
        album: String,
        albumId: String? = nil,
        trackNumber: Int? = nil,
        year: Int? = nil,
        durationMs: Int,
        coverUrl: String? = nil,
        localCoverPath: String? = nil,
        localPath: String? = nil,
        format: String? = nil,
        bitrateKbps: Int? = nil,
        sampleRateHz: Int? = nil,
        bitDepth: Int? = nil,
        lossless: Bool = false,
        lxPlatform: String? = nil,
        addedOrder: Int = 0
    ) {
        self.id = id
        self.rawId = rawId
        self.source = source
        self.title = title
        self.artist = artist
        self.album = album
        self.albumId = albumId
        self.trackNumber = trackNumber
        self.year = year
        self.durationMs = max(0, durationMs)
        self.coverUrl = coverUrl
        self.localCoverPath = localCoverPath
        self.localPath = localPath
        self.format = format
        self.bitrateKbps = bitrateKbps
        self.sampleRateHz = sampleRateHz
        self.bitDepth = bitDepth
        self.lossless = lossless
        self.lxPlatform = lxPlatform
        self.addedOrder = addedOrder
    }

    public var durationSeconds: Double {
        Double(durationMs) / 1000.0
    }

    public var resolvedAlbumID: String {
        if let albumId, !albumId.isEmpty { return albumId }
        if source == .local { return "local-album:\(album)" }
        return "\(source.rawValue)-album:\(album)"
    }

    public var resolvedArtworkURL: URL? {
        if let localCoverPath, !localCoverPath.isEmpty {
            return URL(fileURLWithPath: localCoverPath)
        }
        if let coverUrl, let url = URL(string: coverUrl), !coverUrl.isEmpty {
            return url
        }
        return nil
    }

    public var resolvedArtistNames: [String] {
        let parts = artist
            .split(whereSeparator: { $0 == "/" || $0 == "," || $0 == "、" })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return parts.isEmpty ? [artist] : parts
    }

    public func toLibrarySongItem(
        artwork: Artwork,
        backdrop: AlbumArtworkBackdrop?,
        isFavorite: Bool
    ) -> LibrarySongItem {
        LibrarySongItem(
            id: id,
            title: title,
            artist: artist,
            album: album,
            albumArtist: resolvedArtistNames.first ?? artist,
            trackNumber: trackNumber ?? 0,
            artwork: artwork,
            albumDirectory: resolvedAlbumID,
            artworkURL: resolvedArtworkURL,
            artworkBackdrop: backdrop,
            duration: max(0, durationMs / 1000),
            addedOrder: addedOrder,
            isFavorite: isFavorite,
            year: year,
            displaySource: .init()
        )
    }

    public func toPlayerTrack() -> PlayerTrack {
        PlayerTrack(
            id: id,
            title: title,
            artists: artist,
            albumTitle: album,
            coverURL: resolvedArtworkURL,
            duration: durationSeconds,
            artworkLoadID: resolvedArtworkURL?.absoluteString
        )
    }

    public func toPlayerAudioQuality(fallbackPreference: MeloAudioQualityPreference) -> PlayerAudioQuality {
        if source == .local {
            let label = (format ?? "本地").uppercased()
            var parts: [String] = []
            if let sampleRateHz, sampleRateHz > 0 {
                let khz = Double(sampleRateHz) / 1000.0
                parts.append(khz.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(khz)) kHz" : String(format: "%.1f kHz", khz))
            }
            if let bitDepth, bitDepth > 0 {
                parts.append("\(bitDepth)-bit")
            } else if let bitrateKbps, bitrateKbps > 0 {
                parts.append("\(bitrateKbps) kbps")
            }
            let detail = parts.isEmpty ? "本地文件" : parts.joined(separator: " · ")
            return PlayerAudioQuality(title: label, detail: detail, kind: .localFile)
        }
        return PlayerAudioQuality(
            title: fallbackPreference.shortBadge,
            detail: "\(source.displayName) · \(fallbackPreference.title)",
            kind: fallbackPreference.playerQualityKind
        )
    }
}
