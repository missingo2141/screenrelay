import CoreMedia
import Foundation
import HaishinKit
import Network
import ReplayKit
import RTMPHaishinKit
import SRTHaishinKit
import VideoToolbox

/// Owns the encoder and the network session for one broadcast, and keeps
/// the stream alive through network drops, Wi-Fi/cellular switches and
/// stalled connections.
///
/// Design notes:
/// - The MediaMixer (capture + encode input) lives for the whole broadcast.
///   Network sessions come and go; on every reconnect a fresh session is built
///   and attached to the mixer.
/// - While disconnected, frames are simply dropped rather than queued, which
///   keeps memory flat (broadcast extensions are limited to ~50 MB).
/// - Every session gets a `generation` number so late callbacks from an old,
///   torn-down session can't disturb the current one.
actor StreamController {
    enum ControllerError: LocalizedError {
        case unsupportedURL
        case timedOut

        var errorDescription: String? {
            switch self {
            case .unsupportedURL: return "Unsupported stream URL"
            case .timedOut: return "Connection timed out"
            }
        }
    }

    nonisolated let settings: AppSettings
    nonisolated let preset: ServerPreset
    nonisolated let mixer = MediaMixer(captureSessionMode: .manual, multiTrackAudioMixingEnabled: true)

    /// Audio track numbers in the mixer. Track 0 is the "main" track whose
    /// timing drives the output, so it goes to the source that always flows:
    /// app audio when enabled (ReplayKit sends it continuously, even silence).
    nonisolated let appAudioTrack: UInt8?
    nonisolated let micTrack: UInt8?

    private let url: URL
    private let onFatal: @Sendable (String) -> Void

    private var running = false
    private var session: (any StreamSession)?
    private var generation = 0
    private var connectTask: Task<Void, Never>?
    private var heartbeatTask: Task<Void, Never>?
    private var status = BroadcastStatus()
    private var videoSettings: VideoCodecSettings?

    // Network path tracking
    private var pathMonitor: NWPathMonitor?
    private var networkAvailable = true
    private var currentInterfaces: [String] = []
    private var interfaceAtConnect: String?

    // Stall detection
    private var stalledSeconds = 0

    init(settings: AppSettings, preset: ServerPreset, url: URL, onFatal: @escaping @Sendable (String) -> Void) {
        self.settings = settings
        self.preset = preset
        self.url = url
        self.onFatal = onFatal
        let audio = settings.audio
        if audio.includeAppAudio {
            appAudioTrack = 0
            micTrack = audio.includeMic ? 1 : nil
        } else {
            appAudioTrack = nil
            micTrack = audio.includeMic ? 0 : nil
        }
    }

    // MARK: - Lifecycle

    func start() async {
        guard !running else { return }
        running = true
        SharedLog.write("ext", "Controller starting, connecting to \(SharedLog.redact(url))")
        status = BroadcastStatus()
        status.state = .starting
        status.destination = preset.name
        status.startedAt = Date()
        status.targetKbps = settings.encoder.bitrateKbps
        status.message = "Starting…"
        publishStatus()

        await StreamSessionBuilderFactory.shared.register(RTMPSessionFactory())
        await StreamSessionBuilderFactory.shared.register(SRTSessionFactory())

        var videoMixer = await mixer.videoMixerSettings
        videoMixer.mode = .passthrough
        await mixer.setVideoMixerSettings(videoMixer)

        var audioMixer = await mixer.audioMixerSettings
        audioMixer.mainTrack = 0
        audioMixer.isMuted = (appAudioTrack == nil && micTrack == nil)
        if let appAudioTrack {
            audioMixer.tracks[appAudioTrack] = AudioMixerTrackSettings(volume: Float(settings.audio.appVolume))
        }
        if let micTrack {
            audioMixer.tracks[micTrack] = AudioMixerTrackSettings(volume: Float(settings.audio.micVolume))
        }
        await mixer.setAudioMixerSettings(audioMixer)
        await mixer.startRunning()

        startPathMonitor()
        startHeartbeat()
        scheduleConnect(after: 0)
    }

    func stop(message: String = "Stopped") async {
        guard running else { return }
        running = false
        generation += 1
        connectTask?.cancel()
        heartbeatTask?.cancel()
        pathMonitor?.cancel()
        pathMonitor = nil
        await teardownSession()
        await mixer.stopRunning()
        status.state = .stopped
        status.message = message
        status.currentKbps = 0
        publishStatus()
    }

    // MARK: - Media input (called from ReplayKit's sample queue)

    nonisolated func appendVideo(_ sampleBuffer: CMSampleBuffer) {
        let mixer = self.mixer
        Task { await mixer.append(sampleBuffer) }
    }

    nonisolated func appendAppAudio(_ sampleBuffer: CMSampleBuffer) {
        guard let track = appAudioTrack, sampleBuffer.dataReadiness == .ready else { return }
        let mixer = self.mixer
        Task { await mixer.append(sampleBuffer, track: track) }
    }

    nonisolated func appendMicAudio(_ sampleBuffer: CMSampleBuffer) {
        guard let track = micTrack, sampleBuffer.dataReadiness == .ready else { return }
        let mixer = self.mixer
        Task { await mixer.append(sampleBuffer, track: track) }
    }

    /// Called once, with the size of the first captured frame.
    func configureVideo(sourceWidth: Int, sourceHeight: Int) async {
        guard videoSettings == nil else { return }
        let encoder = settings.encoder
        let size = Self.outputSize(sourceWidth: sourceWidth, sourceHeight: sourceHeight, shortEdge: encoder.resolution.shortEdge)
        let profile = encoder.codec == .hevc
            ? kVTProfileLevel_HEVC_Main_AutoLevel as String
            : kVTProfileLevel_H264_Main_AutoLevel as String
        var video = VideoCodecSettings(
            videoSize: CGSize(width: size.width, height: size.height),
            bitRate: encoder.bitrateKbps * 1000,
            profileLevel: profile,
            maxKeyFrameIntervalDuration: Int32(max(1, encoder.keyframeInterval)),
            allowFrameReordering: false,
            expectedFrameRate: Double(encoder.frameRate)
        )
        // ReplayKit can deliver up to 60 fps; throttle when 30 is selected.
        video.frameInterval = encoder.frameRate >= 60 ? 0 : VideoCodecSettings.frameInterval30
        videoSettings = video
        if let stream = await session?.stream {
            try? await stream.setVideoSettings(video)
        }
    }

    /// Scales so the short edge matches the target, keeping aspect ratio,
    /// never upscaling, and rounding to even numbers (encoders require it).
    static func outputSize(sourceWidth: Int, sourceHeight: Int, shortEdge: Int?) -> (width: Int, height: Int) {
        let srcShort = min(sourceWidth, sourceHeight)
        guard let shortEdge, srcShort > shortEdge, srcShort > 0 else {
            return (sourceWidth & ~1, sourceHeight & ~1)
        }
        let scale = Double(shortEdge) / Double(srcShort)
        let w = Int((Double(sourceWidth) * scale).rounded()) & ~1
        let h = Int((Double(sourceHeight) * scale).rounded()) & ~1
        return (w, h)
    }

    // MARK: - Connecting

    private func scheduleConnect(after delay: TimeInterval) {
        connectTask?.cancel()
        connectTask = Task { [weak self] in
            if delay > 0 {
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            }
            guard !Task.isCancelled else { return }
            await self?.connectOnce()
        }
    }

    private func connectOnce() async {
        guard running else { return }
        generation += 1
        let gen = generation
        await teardownSession()

        guard networkAvailable else {
            setState(.waitingForNetwork, "No network — will reconnect automatically")
            return // the path monitor calls scheduleConnect when the network returns
        }

        status.attempt += 1
        let isRetry = status.attempt > 1 || status.reconnectCount > 0
        setState(isRetry ? .reconnecting : .connecting,
                 status.attempt > 1 ? "Connecting (attempt \(status.attempt))…" : "Connecting…")

        do {
            guard let newSession = try await StreamSessionBuilderFactory.shared.make(url).build() else {
                throw ControllerError.unsupportedURL
            }
            // We run our own unlimited retry loop, so disable the library's.
            await newSession.setMaxRetryCount(0)

            let stream = await newSession.stream
            await stream.setVideoInputBufferCounts(5)
            var audio = await stream.audioSettings
            audio.bitRate = settings.audio.bitrateKbps * 1000
            try await stream.setAudioSettings(audio)
            if let videoSettings {
                try await stream.setVideoSettings(videoSettings)
            }
            let monitor = TrafficMonitor(
                maximumVideoBitRate: settings.encoder.bitrateKbps * 1000,
                adaptive: settings.encoder.adaptiveBitrate
            ) { [weak self] report in
                await self?.handleReport(report, generation: gen)
            }
            await stream.setBitRateStrategy(monitor)
            session = newSession

            try await Self.withTimeout(seconds: 15) {
                try await newSession.connect { [weak self] in
                    Task { await self?.handleDisconnect(generation: gen) }
                }
            }

            // A newer attempt (or stop) may have happened while we waited.
            guard running, gen == generation else {
                try? await newSession.close()
                return
            }

            await mixer.addOutput(stream)
            interfaceAtConnect = currentInterfaces.first
            stalledSeconds = 0
            status.attempt = 0
            setState(.live, "Live")
        } catch {
            SharedLog.write("ext", "Connect failed: \(String(describing: error))")
            guard running, gen == generation else { return }
            await teardownSession()
            guard settings.reconnect.enabled else {
                setState(.failed, Self.describe(error))
                onFatal("Couldn't connect: \(Self.describe(error))")
                return
            }
            let delay = backoffDelay()
            setState(.reconnecting, "\(Self.describe(error)) — retrying in \(Int(delay.rounded()))s")
            scheduleConnect(after: delay)
        }
    }

    private func handleDisconnect(generation gen: Int) async {
        guard running, gen == generation else { return }
        status.reconnectCount += 1
        status.attempt = 0
        setState(.reconnecting, "Connection lost — reconnecting…")
        scheduleConnect(after: 0.5)
    }

    private func forceReconnect(reason: String) {
        guard running else { return }
        status.reconnectCount += 1
        status.attempt = 0
        setState(.reconnecting, reason)
        scheduleConnect(after: 0)
    }

    private func teardownSession() async {
        guard let old = session else { return }
        session = nil
        let stream = await old.stream
        await mixer.removeOutput(stream)
        // Closing a dead TCP/SRT socket can hang; don't let it block reconnecting.
        try? await Self.withTimeout(seconds: 3) {
            try await old.close()
        }
    }

    /// 1s, 2s, 4s, 8s… capped by the user's setting, with a little jitter so a
    /// flapping network doesn't sync up with our retries.
    private func backoffDelay() -> TimeInterval {
        let exponent = Double(max(0, status.attempt - 1))
        let base = min(Double(settings.reconnect.maxDelaySeconds), pow(2, exponent))
        return max(0.5, base * Double.random(in: 0.8...1.2))
    }

    // MARK: - Health monitoring

    private func handleReport(_ report: NetworkMonitorReport, generation gen: Int) async {
        guard running, gen == generation else { return }
        status.currentKbps = report.currentBytesOutPerSecond * 8 / 1000
        if let stream = await session?.stream {
            status.targetKbps = await stream.videoSettings.bitRate / 1000
        }

        // Data is piling up in the send queue but nothing is leaving: the
        // connection is dead even if the socket hasn't noticed yet.
        if status.state == .live, report.currentBytesOutPerSecond == 0, report.currentQueueBytesOut > 0 {
            stalledSeconds += 1
        } else {
            stalledSeconds = 0
        }
        if stalledSeconds >= max(3, settings.reconnect.stallTimeoutSeconds) {
            stalledSeconds = 0
            forceReconnect(reason: "Connection stalled — reconnecting…")
        }
    }

    private func startHeartbeat() {
        heartbeatTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard let self else { return }
                await self.publishStatus()
            }
        }
    }

    private func startPathMonitor() {
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let available = path.status == .satisfied
            let interfaces = path.availableInterfaces.map(\.name)
            Task { await self?.pathChanged(available: available, interfaces: interfaces) }
        }
        monitor.start(queue: DispatchQueue(label: "screenrelay.path"))
        pathMonitor = monitor
    }

    private func pathChanged(available: Bool, interfaces: [String]) {
        SharedLog.write("ext", "Network path: \(available ? "up" : "down") \(interfaces.joined(separator: ","))")
        let wasAvailable = networkAvailable
        networkAvailable = available
        currentInterfaces = interfaces
        guard running else { return }

        if !available {
            // Don't tear down on a blip: SRT and TCP both ride out short gaps.
            // If the outage lasts, the session reports a disconnect and the
            // reconnect loop parks in "waiting for network".
            if status.state == .live {
                status.message = "Network lost — holding connection…"
                publishStatus()
            }
            return
        }

        switch status.state {
        case .waitingForNetwork, .reconnecting:
            // Network is back (or changed) — retry right away, resetting the back-off.
            if !wasAvailable || status.state == .waitingForNetwork {
                status.attempt = 0
                scheduleConnect(after: 0.3)
            }
        case .live:
            // If the interface our socket was using disappeared (e.g. walked
            // out of Wi-Fi onto cellular), the old socket is doomed: switch now
            // instead of waiting for a timeout.
            if let used = interfaceAtConnect, !interfaces.contains(used) {
                forceReconnect(reason: "Network changed — switching connection…")
            } else if status.message.hasPrefix("Network lost") {
                status.message = "Live"
                publishStatus()
            }
        default:
            break
        }
    }

    // MARK: - Status

    private func setState(_ state: BroadcastStatus.State, _ message: String) {
        if state != status.state || message != status.message {
            SharedLog.write("ext", "[\(state.rawValue)] \(message)")
        }
        status.state = state
        status.message = message
        if state != .live { status.currentKbps = 0 }
        publishStatus()
    }

    private func publishStatus() {
        SharedStore.saveStatus(status)
    }

    // MARK: - Helpers

    static func describe(_ error: Error) -> String {
        if let error = error as? LocalizedError, let text = error.errorDescription { return text }
        let text = String(describing: error)
        return text.count > 80 ? String(text.prefix(80)) + "…" : text
    }

    /// Runs `operation`, giving up after `seconds`. Unlike a task group this
    /// returns on time even if the operation ignores cancellation (a stuck
    /// socket call), which is exactly the case we need to escape from.
    static func withTimeout<T: Sendable>(seconds: Double, _ operation: @escaping @Sendable () async throws -> T) async throws -> T {
        let gate = ResumeOnce<T>()
        return try await withCheckedThrowingContinuation { continuation in
            gate.set(continuation)
            let work = Task {
                do { gate.resume(with: .success(try await operation())) }
                catch { gate.resume(with: .failure(error)) }
            }
            Task {
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                work.cancel()
                gate.resume(with: .failure(ControllerError.timedOut))
            }
        }
    }
}

/// Resumes a continuation exactly once, from whichever side finishes first.
private final class ResumeOnce<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T, Error>?

    func set(_ continuation: CheckedContinuation<T, Error>) {
        lock.lock(); defer { lock.unlock() }
        self.continuation = continuation
    }

    func resume(with result: Result<T, Error>) {
        lock.lock()
        let continuation = self.continuation
        self.continuation = nil
        lock.unlock()
        continuation?.resume(with: result)
    }
}
