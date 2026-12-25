import ActivityKit
import AVFoundation
import Foundation
import FrontAMCore
import FrontAMPlayer
import MediaPlayer
import UIKit
import WidgetKit

@MainActor @Observable
public final class MeloPlaybackEngine: PlayerPlaybackSource, FrontAMTrackPlayback {
    private struct QueueEntry: Identifiable {
        let id = UUID()
        let track: MeloTrack
    }

    public typealias StreamURLResolver = @MainActor (MeloTrack) async throws -> URL
    public typealias ArtworkDataProvider = @MainActor (MeloTrack) async -> (image: UIImage?, data: Data?, backdrop: MeloWidgetBackdrop?)

    private var queue: [QueueEntry] = []
    private var sourceOrder: [UUID] = []
    public private(set) var currentQueueIndex = 0
    public private(set) var playbackGeneration: UInt64 = 0
    private var queueRevision: UInt64 = 0

    public private(set) var timelineAnchor: PlayerTimelineAnchor = .zero
    public private(set) var visualHandoff: PlayerVisualHandoff?
    public private(set) var playbackHistory: [PlayerHistoryEntry] = []
    public private(set) var playbackSourceTitle: String?
    public private(set) var isLoading = false
    public var issue: String?
    public var errorMessage: String?

    public private(set) var isShuffled = false
    public private(set) var repeatMode: PlayerRepeatMode = .off

    public var isCrossfadeEnabled: Bool {
        didSet { UserDefaults.standard.set(isCrossfadeEnabled, forKey: MeloDefaultsKey.crossfadeEnabled) }
    }
    public var crossfadeSeconds: Double {
        didSet { UserDefaults.standard.set(crossfadeSeconds, forKey: MeloDefaultsKey.crossfadeSeconds) }
    }
    public var loudnessNormalization: Bool {
        didSet {
            UserDefaults.standard.set(loudnessNormalization, forKey: MeloDefaultsKey.loudnessNormalization)
            applyVolumeBaseline()
        }
    }

    @ObservationIgnored private var activeDeck = AVPlayer()
    @ObservationIgnored private var standbyDeck = AVPlayer()
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var endObserver: NSObjectProtocol?
    @ObservationIgnored private var activeLoadTask: Task<Void, Never>?
    @ObservationIgnored private var crossfadeTask: Task<Void, Never>?
    @ObservationIgnored private var isCrossfading = false
    @ObservationIgnored private var liveActivity: Activity<MeloPlaybackActivityAttributes>?

    @ObservationIgnored public var resolveStreamURL: StreamURLResolver?
    @ObservationIgnored public var loadArtworkData: ArtworkDataProvider?
    @ObservationIgnored public var onActiveTrackChanged: ((MeloTrack?) -> Void)?

    public init() {
        let defaults = UserDefaults.standard
        self.isCrossfadeEnabled = defaults.object(forKey: MeloDefaultsKey.crossfadeEnabled) as? Bool ?? true
        let storedFade = defaults.double(forKey: MeloDefaultsKey.crossfadeSeconds)
        self.crossfadeSeconds = storedFade > 0 ? min(max(storedFade, 1.5), 10.0) : 4.0
        self.loudnessNormalization = defaults.object(forKey: MeloDefaultsKey.loudnessNormalization) as? Bool ?? true

        configureAudioSession()
        configureRemoteCommands()
        attachDeckObservers()
    }

    // MARK: - PlayerPlaybackSource & FrontAMTrackPlayback

    public var tracks: [PlayerTrack] { queue.map { $0.track.toPlayerTrack() } }
    public var currentMeloTrack: MeloTrack? {
        queue.indices.contains(currentQueueIndex) ? queue[currentQueueIndex].track : nil
    }
    public var currentTrack: PlayerTrack? { currentMeloTrack?.toPlayerTrack() }
    public var currentSongID: String? { currentMeloTrack?.id }
    public var hasCurrent: Bool { currentMeloTrack != nil }

    public var duration: Double {
        let itemDur = activeDeck.currentItem?.duration.seconds ?? 0
        if itemDur.isFinite && itemDur > 0 { return itemDur }
        return currentMeloTrack?.durationSeconds ?? 0
    }

    public var progress: Double { timelineAnchor.elapsed() }
    public var playbackSpectrum: (any FrontAMSpectrumSource)? { nil }
    public func spectrumLevels() -> [Float] { [] }

    public var isPlaying: Bool {
        get { timelineAnchor.rate > 0 }
        set {
            guard currentMeloTrack != nil else { return }
            if newValue {
                activeDeck.play()
                updateTimeline(elapsed: currentDeckSeconds(), playing: true)
            } else {
                activeDeck.pause()
                standbyDeck.pause()
                cancelCrossfade()
                updateTimeline(elapsed: currentDeckSeconds(), playing: false)
            }
            refreshNowPlayingInfo()
            syncExternalSurfaces()
        }
    }

    public var previousInOrder: PlayerAdjacentTrack? { adjacent(at: currentQueueIndex - 1) }
    public var nextInOrder: PlayerAdjacentTrack? {
        adjacent(at: currentQueueIndex + 1) ?? (repeatMode == .all ? adjacent(at: 0) : nil)
    }
    public var canPlayNext: Bool { nextInOrder != nil }
    public var canPlayPrevious: Bool { currentMeloTrack != nil }
    public var canAutomaticallyContinue: Bool { false }
    public var isAutomaticContinuationEnabled: Bool { false }
    public var automaticContinuationDescription: String { "" }

    public var upcoming: [PlayerAdjacentTrack] {
        queue.indices.dropFirst(currentQueueIndex + 1).map {
            PlayerAdjacentTrack(index: $0, track: queue[$0].track.toPlayerTrack())
        }
    }

    public var upcomingQueueVersion: PlayerQueueVersion {
        PlayerQueueVersion(revision: queueRevision, index: currentQueueIndex, repeatMode: repeatMode)
    }

    public var upcomingQueueEntries: [PlayerQueueEntry] {
        upcoming.map {
            PlayerQueueEntry(id: queue[$0.index].id, queueIndex: $0.index, song: $0.track)
        }
    }

    // MARK: - Playback Controls

    public func play(_ items: [MeloTrack], at index: Int = 0, source: String?, shuffled: Bool = false) {
        guard !items.isEmpty else { return }
        let safeIndex = items.indices.contains(index) ? index : 0
        let entries = items.map(QueueEntry.init)
        sourceOrder = entries.map(\.id)
        if shuffled {
            var remaining = entries
            let picked = remaining.remove(at: safeIndex)
            remaining.shuffle()
            queue = [picked] + remaining
            currentQueueIndex = 0
        } else {
            queue = entries
            currentQueueIndex = safeIndex
        }
        isShuffled = shuffled
        playbackSourceTitle = source
        queueRevision &+= 1
        start(at: currentQueueIndex)
    }

    public func retryCurrentPlayback() {
        guard queue.indices.contains(currentQueueIndex) else { return }
        errorMessage = nil
        issue = nil
        start(at: currentQueueIndex)
    }

    public func togglePlayback() {
        isPlaying.toggle()
    }

    public func seek(to value: Double) {
        let clamped = min(max(0, value), max(duration, 0))
        let target = CMTime(seconds: clamped, preferredTimescale: 600)
        cancelCrossfade()
        activeDeck.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
        updateTimeline(elapsed: clamped, playing: isPlaying)
        refreshNowPlayingInfo()
        syncLiveActivity()
    }

    public func next() {
        guard let nextInOrder else { return }
        cancelCrossfade()
        start(at: nextInOrder.index)
    }

    public func previous() {
        if currentDeckSeconds() > 3 || previousInOrder == nil {
            seek(to: 0)
        } else if let previousInOrder {
            cancelCrossfade()
            start(at: previousInOrder.index)
        }
    }

    public func skip(toQueueIndex index: Int) {
        cancelCrossfade()
        start(at: index)
    }

    public func playFromQueue(at index: Int) {
        cancelCrossfade()
        start(at: index)
    }

    public func playFromHistory(_ eventID: UUID) {
        guard let entry = playbackHistory.first(where: { $0.id == eventID }) else { return }
        if let idx = queue.firstIndex(where: { $0.track.id == entry.song.id }) {
            start(at: idx)
        }
    }

    public func clearPlaybackHistory() {
        playbackHistory.removeAll()
    }

    public func enqueue(_ track: PlayerTrack, next: Bool) {
        // Fallback enqueue if invoked directly from FrontAM menus with a track snapshot.
        let synthetic = MeloTrack(
            id: track.id,
            source: track.id.hasPrefix("local:") ? .local : .netease,
            title: track.title,
            artist: track.artists,
            album: track.albumTitle,
            durationMs: Int(track.duration * 1000),
            coverUrl: track.coverURL?.absoluteString
        )
        enqueueMelo(synthetic, next: next)
    }

    public func enqueueMelo(_ track: MeloTrack, next: Bool) {
        guard currentMeloTrack != nil else {
            play([track], source: track.album)
            return
        }
        let entry = QueueEntry(track: track)
        queue.insert(entry, at: next ? currentQueueIndex + 1 : queue.count)
        if next, let curID = queue.indices.contains(currentQueueIndex) ? queue[currentQueueIndex].id : nil,
           let orderIdx = sourceOrder.firstIndex(of: curID) {
            sourceOrder.insert(entry.id, at: orderIdx + 1)
        } else {
            sourceOrder.append(entry.id)
        }
        queueRevision &+= 1
    }

    public func toggleShuffle() {
        guard queue.indices.contains(currentQueueIndex) else { return }
        let firstUpcoming = currentQueueIndex + 1
        guard firstUpcoming < queue.count else {
            isShuffled.toggle()
            queueRevision &+= 1
            return
        }
        let tail = queue[firstUpcoming...]
        if isShuffled {
            let positions = Dictionary(uniqueKeysWithValues: sourceOrder.enumerated().map { ($1, $0) })
            queue.replaceSubrange(firstUpcoming..., with: tail.sorted {
                positions[$0.id, default: 0] < positions[$1.id, default: 0]
            })
        } else {
            queue.replaceSubrange(firstUpcoming..., with: tail.shuffled())
        }
        isShuffled.toggle()
        queueRevision &+= 1
    }

    public func cycleRepeatMode() {
        repeatMode = switch repeatMode {
        case .off: .all
        case .all: .one
        case .one: .off
        }
    }

    public func toggleCrossfade() {
        isCrossfadeEnabled.toggle()
    }

    public func toggleAutomaticContinuation() {}

    public func moveUpcomingQueueItems(fromOffsets source: IndexSet, toOffset destination: Int) {
        let firstUpcoming = currentQueueIndex + 1
        guard currentMeloTrack != nil, firstUpcoming <= queue.count else { return }
        var tail = Array(queue[firstUpcoming...])
        guard source.allSatisfy(tail.indices.contains), (0...tail.count).contains(destination) else { return }
        tail.move(fromOffsets: source, toOffset: destination)
        queue.replaceSubrange(firstUpcoming..., with: tail)
        if !isShuffled { sourceOrder = queue.map(\.id) }
        queueRevision &+= 1
    }

    public func removeFromQueue(at index: Int) {
        guard index > currentQueueIndex, queue.indices.contains(index) else { return }
        let entry = queue.remove(at: index)
        sourceOrder.removeAll { $0 == entry.id }
        queueRevision &+= 1
    }

    public func clearQueue() {
        activeLoadTask?.cancel()
        cancelCrossfade()
        activeDeck.pause()
        activeDeck.replaceCurrentItem(with: nil)
        queue.removeAll()
        sourceOrder.removeAll()
        currentQueueIndex = 0
        playbackSourceTitle = nil
        errorMessage = nil
        issue = nil
        isLoading = false
        queueRevision &+= 1
        playbackGeneration &+= 1
        timelineAnchor = .zero
        visualHandoff = nil
        onActiveTrackChanged?(nil)
        endLiveActivity()
        MeloWidgetStore.save(.placeholder)
        WidgetCenter.shared.reloadAllTimelines()
    }

    // MARK: - Internal Deck Loading & Crossfade

    private func start(at index: Int) {
        guard queue.indices.contains(index) else { return }
        activeLoadTask?.cancel()
        cancelCrossfade()
        currentQueueIndex = index
        playbackGeneration &+= 1
        let track = queue[index].track
        let generation = playbackGeneration
        playbackHistory.append(PlayerHistoryEntry(id: UUID(), song: track.toPlayerTrack()))
        if playbackHistory.count > 40 { playbackHistory.removeFirst() }
        errorMessage = nil
        issue = nil
        isLoading = true
        visualHandoff = nil
        onActiveTrackChanged?(track)
        updateTimeline(elapsed: 0, playing: false)

        activeLoadTask = Task { [weak self] in
            guard let self else { return }
            do {
                let url: URL
                if track.source == .local, let localPath = track.localPath {
                    url = URL(fileURLWithPath: localPath)
                } else if let resolver = self.resolveStreamURL {
                    url = try await resolver(track)
                } else {
                    throw NSError(domain: "MeloPlayback", code: -1, userInfo: [NSLocalizedDescriptionKey: "未配置音源解析器"])
                }
                guard !Task.isCancelled, self.playbackGeneration == generation else { return }
                let item = AVPlayerItem(url: url)
                self.activeDeck.replaceCurrentItem(with: item)
                self.applyVolumeBaseline()
                self.activeDeck.play()
                self.isLoading = false
                self.updateTimeline(elapsed: 0, playing: true)
                self.refreshNowPlayingInfo()
                self.syncExternalSurfaces()
            } catch {
                guard !Task.isCancelled, self.playbackGeneration == generation else { return }
                self.isLoading = false
                self.issue = error.localizedDescription
                self.errorMessage = error.localizedDescription
                self.updateTimeline(elapsed: 0, playing: false)
            }
        }
    }

    private func triggerCrossfadeIfNeeded(currentTime: Double) {
        guard isCrossfadeEnabled, !isCrossfading, repeatMode != .one,
              let nextEntry = nextInOrder,
              queue.indices.contains(nextEntry.index) else { return }
        let total = duration
        guard total > crossfadeSeconds + 4 else { return }
        let remaining = total - currentTime
        guard remaining > 0.2 && remaining <= crossfadeSeconds else { return }

        isCrossfading = true
        let outgoingTrack = currentMeloTrack
        let nextTrack = queue[nextEntry.index].track
        let nextIndex = nextEntry.index
        let fadeDuration = min(crossfadeSeconds, remaining)

        crossfadeTask = Task { [weak self] in
            guard let self else { return }
            do {
                let nextURL: URL
                if nextTrack.source == .local, let localPath = nextTrack.localPath {
                    nextURL = URL(fileURLWithPath: localPath)
                } else if let resolver = self.resolveStreamURL {
                    nextURL = try await resolver(nextTrack)
                } else {
                    self.isCrossfading = false
                    return
                }
                guard !Task.isCancelled else { self.isCrossfading = false; return }

                let incomingItem = AVPlayerItem(url: nextURL)
                self.standbyDeck.replaceCurrentItem(with: incomingItem)
                self.standbyDeck.volume = 0
                self.standbyDeck.play()

                if let outgoingTrack {
                    let dest = PlayerVisualHandoff.Destination(
                        track: nextTrack.toPlayerTrack(),
                        queueIndex: nextIndex,
                        playbackGeneration: self.playbackGeneration &+ 1,
                        timeline: PlayerTimelineAnchor(baseElapsed: 0, rate: 1, duration: nextTrack.durationSeconds)
                    )
                    self.visualHandoff = PlayerVisualHandoff(
                        outgoingTrack: outgoingTrack.toPlayerTrack(),
                        startedAt: ProcessInfo.processInfo.systemUptime,
                        outgoingFraction: 0.5,
                        destination: dest
                    )
                }

                let steps = 20
                let targetVol = self.baselineVolume()
                let stepNanos = UInt64((fadeDuration / Double(steps)) * 1_000_000_000)
                for step in 1...steps {
                    try await Task.sleep(nanoseconds: stepNanos)
                    guard !Task.isCancelled else { return }
                    let t = Double(step) / Double(steps)
                    // Equal-power crossfade curves
                    let outGain = Float(cos(t * .pi / 2)) * targetVol
                    let inGain = Float(sin(t * .pi / 2)) * targetVol
                    self.activeDeck.volume = outGain
                    self.standbyDeck.volume = inGain
                }

                // Promote standbyDeck -> activeDeck
                self.detachDeckObservers()
                self.activeDeck.pause()
                self.activeDeck.replaceCurrentItem(with: nil)
                swap(&self.activeDeck, &self.standbyDeck)
                self.activeDeck.volume = targetVol
                self.attachDeckObservers()

                self.currentQueueIndex = nextIndex
                self.playbackGeneration &+= 1
                self.visualHandoff = nil
                self.isCrossfading = false
                self.playbackHistory.append(PlayerHistoryEntry(id: UUID(), song: nextTrack.toPlayerTrack()))
                self.onActiveTrackChanged?(nextTrack)
                self.updateTimeline(elapsed: self.currentDeckSeconds(), playing: true)
                self.refreshNowPlayingInfo()
                self.syncExternalSurfaces()
            } catch {
                self.cancelCrossfade()
            }
        }
    }

    private func cancelCrossfade() {
        crossfadeTask?.cancel()
        crossfadeTask = nil
        if isCrossfading {
            standbyDeck.pause()
            standbyDeck.replaceCurrentItem(with: nil)
            applyVolumeBaseline()
            visualHandoff = nil
            isCrossfading = false
        }
    }

    private func baselineVolume() -> Float {
        loudnessNormalization ? 0.85 : 1.0
    }

    private func applyVolumeBaseline() {
        if !isCrossfading {
            activeDeck.volume = baselineVolume()
        }
    }

    private func currentDeckSeconds() -> Double {
        let s = activeDeck.currentTime().seconds
        return s.isFinite ? max(0, s) : 0
    }

    private func updateTimeline(elapsed: Double, playing: Bool) {
        timelineAnchor = PlayerTimelineAnchor(
            baseElapsed: elapsed,
            rate: playing ? 1 : 0,
            duration: duration
        )
    }

    private func adjacent(at index: Int) -> PlayerAdjacentTrack? {
        guard queue.indices.contains(index) else { return nil }
        return PlayerAdjacentTrack(index: index, track: queue[index].track.toPlayerTrack())
    }

    // MARK: - Observers & Audio Session

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default)
        try? session.setActive(true)
    }

    private func attachDeckObservers() {
        let interval = CMTime(seconds: 0.5, preferredTimescale: 600)
        timeObserver = activeDeck.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self else { return }
                let sec = time.seconds.isFinite ? max(0, time.seconds) : 0
                if self.activeDeck.rate > 0 {
                    self.updateTimeline(elapsed: sec, playing: true)
                    self.triggerCrossfadeIfNeeded(currentTime: sec)
                }
            }
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let endedItemID = (note.object as? AVPlayerItem).map(ObjectIdentifier.init)
            MainActor.assumeIsolated {
                guard let self, !self.isCrossfading,
                      let endedItemID,
                      self.activeDeck.currentItem.map(ObjectIdentifier.init) == endedItemID else { return }
                if self.repeatMode == .one {
                    self.seek(to: 0)
                    self.activeDeck.play()
                    self.updateTimeline(elapsed: 0, playing: true)
                } else if let nextInOrder = self.nextInOrder {
                    self.start(at: nextInOrder.index)
                } else {
                    self.updateTimeline(elapsed: self.duration, playing: false)
                    self.refreshNowPlayingInfo()
                    self.syncExternalSurfaces()
                }
            }
        }
    }

    private func detachDeckObservers() {
        if let timeObserver {
            activeDeck.removeTimeObserver(timeObserver)
            self.timeObserver = nil
        }
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
    }

    // MARK: - Remote Commands, Widget & Live Activity

    private func configureRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.isPlaying = true }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.isPlaying = false }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayback() }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.next() }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.previous() }
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let pos = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            Task { @MainActor in self?.seek(to: pos.positionTime) }
            return .success
        }
    }

    private func refreshNowPlayingInfo() {
        guard let track = currentMeloTrack else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPMediaItemPropertyAlbumTitle: track.album,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentDeckSeconds(),
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
        ]
        if let path = track.localCoverPath, let img = UIImage(contentsOfFile: path) {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func syncExternalSurfaces() {
        guard let track = currentMeloTrack else { return }
        let playing = isPlaying
        let curProgress = currentDeckSeconds()
        let curDuration = duration

        Task { [weak self] in
            guard let self else { return }
            let resolvedArt = await self.loadArtworkData?(track)
            if let img = resolvedArt?.image {
                var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
                info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
                MPNowPlayingInfoCenter.default().nowPlayingInfo = info
            }

            let fileName = resolvedArt?.data != nil ? "cover-\(abs(track.id.hashValue)).jpg" : nil
            let snapshot = MeloWidgetSnapshot(
                trackID: track.id,
                title: track.title,
                artist: track.artist,
                album: track.album,
                sourceLabel: track.source.displayName,
                isPlaying: playing,
                coverFileName: fileName,
                backdrop: resolvedArt?.backdrop
            )
            MeloWidgetStore.save(snapshot, artworkData: resolvedArt?.data)
            WidgetCenter.shared.reloadAllTimelines()
            self.updateLiveActivity(track: track, isPlaying: playing, progress: curProgress, duration: curDuration)
        }
    }

    private func syncLiveActivity() {
        guard let track = currentMeloTrack else { return }
        updateLiveActivity(track: track, isPlaying: isPlaying, progress: currentDeckSeconds(), duration: duration)
    }

    private func updateLiveActivity(track: MeloTrack, isPlaying: Bool, progress: Double, duration: Double) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let badge = (track.format ?? (track.lossless ? "SQ" : "HQ")).uppercased()
        let state = MeloPlaybackActivityAttributes.ContentState(
            isPlaying: isPlaying,
            progress: progress,
            duration: duration,
            qualityBadge: badge
        )
        if let existing = liveActivity, existing.attributes.trackID == track.id {
            let activityID = existing.id
            Task {
                await Self.updateActivity(id: activityID, state: state)
            }
            return
        }
        endLiveActivity()
        let attrs = MeloPlaybackActivityAttributes(
            trackID: track.id,
            title: track.title,
            artist: track.artist,
            album: track.album,
            sourceBadge: track.source.displayName
        )
        liveActivity = try? Activity.request(
            attributes: attrs,
            content: ActivityContent(state: state, staleDate: nil),
            pushType: nil
        )
    }

    private func endLiveActivity() {
        guard let existing = liveActivity else { return }
        let activityID = existing.id
        liveActivity = nil
        Task {
            await Self.endActivity(id: activityID)
        }
    }

    private nonisolated static func updateActivity(
        id: String,
        state: MeloPlaybackActivityAttributes.ContentState
    ) async {
        if let activity = Activity<MeloPlaybackActivityAttributes>.activities.first(where: { $0.id == id }) {
            await activity.update(ActivityContent(state: state, staleDate: nil))
        }
    }

    private nonisolated static func endActivity(id: String) async {
        if let activity = Activity<MeloPlaybackActivityAttributes>.activities.first(where: { $0.id == id }) {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }
}
