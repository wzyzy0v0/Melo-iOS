import AVFoundation
import Foundation
import FrontAMCore
import UIKit

public struct LocalScanResult: Sendable {
    public let tracks: [MeloTrack]
    public let backdrops: [String: AlbumArtworkBackdrop]
    public let totalBytes: Int64
}

public enum LocalMusicScanner {
    public static let supportedExtensions: Set<String> = [
        "flac", "m4a", "mp3", "wav", "aiff", "aif", "alac", "caf"
    ]

    private static let coverBaseNames: Set<String> = ["cover", "folder", "front", "album"]
    private static let coverExtensions: Set<String> = ["jpg", "jpeg", "png", "webp"]

    public static var musicDirectoryURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL.documentsDirectory
        return docs.appending(path: "Music", directoryHint: .isDirectory)
    }

    public static var coversCacheDirectoryURL: URL {
        URL.cachesDirectory.appending(path: "MeloCovers", directoryHint: .isDirectory)
    }

    public static func ensureDirectoriesExist() {
        let fm = FileManager.default
        try? fm.createDirectory(at: musicDirectoryURL, withIntermediateDirectories: true)
        try? fm.createDirectory(at: coversCacheDirectoryURL, withIntermediateDirectories: true)
    }

    public static func scanLibrary() async -> LocalScanResult {
        ensureDirectoriesExist()
        let root = musicDirectoryURL
        let fm = FileManager.default
        let collected = collectAudioFiles(under: root)
        let audioFiles = collected.files
        let totalBytes = collected.totalBytes

        var tracks: [MeloTrack] = []
        var backdrops: [String: AlbumArtworkBackdrop] = [:]
        var folderCoverCache: [String: URL?] = [:]

        for (index, item) in audioFiles.enumerated() {
            let fileURL = item.url
            let relativePath = fileURL.path.replacingOccurrences(of: root.path + "/", with: "")
            let parentDir = fileURL.deletingLastPathComponent()
            let folderName = parentDir.lastPathComponent == "Music" ? "本地音乐" : parentDir.lastPathComponent

            let asset = AVURLAsset(url: fileURL)
            let durationSeconds = (try? await asset.load(.duration).seconds) ?? 0
            let metadata = (try? await asset.load(.commonMetadata)) ?? []

            var title = fileURL.deletingPathExtension().lastPathComponent
            var artist = "未知艺人"
            var album = folderName
            var embeddedCoverData: Data?

            for entry in metadata {
                guard let key = entry.commonKey else { continue }
                switch key {
                case .commonKeyTitle:
                    if let val = try? await entry.load(.stringValue), !val.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        title = val.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                case .commonKeyArtist:
                    if let val = try? await entry.load(.stringValue), !val.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        artist = val.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                case .commonKeyAlbumName:
                    if let val = try? await entry.load(.stringValue), !val.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        album = val.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                case .commonKeyArtwork:
                    if embeddedCoverData == nil, let data = try? await entry.load(.dataValue), !data.isEmpty {
                        embeddedCoverData = data
                    }
                default:
                    break
                }
            }

            let format = fileURL.pathExtension.uppercased()
            let lossless = ["FLAC", "WAV", "AIFF", "AIF", "ALAC"].contains(format)
            let stableID = "local:\(relativePath)"

            var sampleRateHz: Int?
            var bitrateKbps: Int?
            if let audioTrack = try? await asset.loadTracks(withMediaType: .audio).first {
                if let rate = try? await audioTrack.load(.estimatedDataRate), rate > 0 {
                    bitrateKbps = Int((rate / 1000).rounded())
                }
                if let descriptions = try? await audioTrack.load(.formatDescriptions),
                   let desc = descriptions.first,
                   let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(desc) {
                    sampleRateHz = Int(asbd.pointee.mSampleRate.rounded())
                }
            }

            // Cover resolution: embedded artwork -> sidecar cover/folder image
            var coverURL: URL?
            if let data = embeddedCoverData {
                let hash = stableID.utf8.reduce(UInt64(14695981039346656037)) { ($0 ^ UInt64($1)) &* 1099511628211 }
                let cached = coversCacheDirectoryURL.appending(path: String(format: "%016llx.jpg", hash))
                if !fm.fileExists(atPath: cached.path) {
                    try? data.write(to: cached, options: .atomic)
                }
                coverURL = cached
                if let backdrop = AlbumArtworkBackdrop.extract(from: data) {
                    backdrops[stableID] = backdrop
                }
            } else {
                let dirKey = parentDir.path
                if let cachedSidecar = folderCoverCache[dirKey] {
                    coverURL = cachedSidecar
                } else {
                    let found = findFolderCover(in: parentDir)
                    folderCoverCache[dirKey] = found
                    coverURL = found
                }
                if let coverURL, let data = try? Data(contentsOf: coverURL),
                   let backdrop = AlbumArtworkBackdrop.extract(from: data) {
                    backdrops[stableID] = backdrop
                }
            }

            let addedOrder = Int(item.modDate.timeIntervalSince1970) + index
            let track = MeloTrack(
                id: stableID,
                rawId: relativePath,
                source: .local,
                title: title,
                artist: artist,
                album: album,
                albumId: "local-folder:\(parentDir.path == root.path ? album : relativePath.split(separator: "/").dropLast().joined(separator: "/"))",
                durationMs: durationSeconds.isFinite && durationSeconds > 0 ? Int(durationSeconds * 1000) : 0,
                localCoverPath: coverURL?.path,
                localPath: fileURL.path,
                format: format,
                bitrateKbps: bitrateKbps,
                sampleRateHz: sampleRateHz,
                lossless: lossless,
                addedOrder: addedOrder
            )
            tracks.append(track)
        }

        return LocalScanResult(tracks: tracks, backdrops: backdrops, totalBytes: totalBytes)
    }

    private static func collectAudioFiles(under root: URL) -> (files: [(url: URL, size: Int64, modDate: Date)], totalBytes: Int64) {
        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return ([], 0)
        }

        var audioFiles: [(url: URL, size: Int64, modDate: Date)] = []
        var totalBytes: Int64 = 0
        for case let fileURL as URL in enumerator {
            guard let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]),
                  values.isRegularFile == true else { continue }
            let ext = fileURL.pathExtension.lowercased()
            guard supportedExtensions.contains(ext) else { continue }
            let size = Int64(values.fileSize ?? 0)
            totalBytes += size
            audioFiles.append((fileURL, size, values.contentModificationDate ?? .distantPast))
        }
        audioFiles.sort { $0.url.path < $1.url.path }
        return (audioFiles, totalBytes)
    }

    private static func findFolderCover(in directory: URL) -> URL? {
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }
        return items.first { url in
            let base = url.deletingPathExtension().lastPathComponent.lowercased()
            let ext = url.pathExtension.lowercased()
            return coverBaseNames.contains(base) && coverExtensions.contains(ext)
        }
    }

    public static func importAudioFiles(_ urls: [URL]) throws -> Int {
        ensureDirectoriesExist()
        let fm = FileManager.default
        var imported = 0
        for url in urls {
            let needsStop = url.startAccessingSecurityScopedResource()
            defer { if needsStop { url.stopAccessingSecurityScopedResource() } }
            let ext = url.pathExtension.lowercased()
            guard supportedExtensions.contains(ext) else { continue }
            var destination = musicDirectoryURL.appending(path: url.lastPathComponent)
            if fm.fileExists(atPath: destination.path) {
                let stem = url.deletingPathExtension().lastPathComponent
                destination = musicDirectoryURL.appending(path: "\(stem)-\(Int(Date().timeIntervalSince1970)).\(ext)")
            }
            try fm.copyItem(at: url, to: destination)
            imported += 1
        }
        return imported
    }

    public static func directorySizeBytes(at url: URL) -> Int64 {
        guard let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            guard let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  values.isRegularFile == true else { continue }
            total += Int64(values.fileSize ?? 0)
        }
        return total
    }

    public static func clearCoverCache() {
        try? FileManager.default.removeItem(at: coversCacheDirectoryURL)
        ensureDirectoriesExist()
    }
}
