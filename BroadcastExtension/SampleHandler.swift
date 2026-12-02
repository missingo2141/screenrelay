import CoreMedia
import Foundation
import ReplayKit

/// Entry point for the ReplayKit Broadcast Upload Extension. iOS launches this
/// when you pick ScreenRelay in the Screen Broadcast sheet (Control Center or
/// the in-app button) and feeds it every screen frame and audio buffer.
final class SampleHandler: RPBroadcastSampleHandler {
    private var controller: StreamController?
    private var videoConfigured = false

    override init() {
        super.init()
        SharedLog.write("ext", "Extension process launched")
    }

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        log("broadcastStarted (app group available: \(SharedStore.isAppGroupAvailable))")
        guard SharedStore.isAppGroupAvailable else {
            finish("App Group isn't set up, so ScreenRelay can't read your settings. See the README's setup steps.")
            return
        }
        let settings = SharedStore.loadSettings()
        guard let preset = settings.activePreset else {
            finish("No server set up yet. Open ScreenRelay and add a server first.")
            return
        }
        guard let url = preset.resolvedURL else {
            finish("The URL for \"\(preset.name)\" isn't valid. Check it in ScreenRelay.")
            return
        }

        log("Destination \"\(preset.name)\" \(preset.kind.rawValue): \(SharedLog.redact(url))")
        log("Video \(settings.encoder.resolution.label) \(settings.encoder.frameRate)fps \(settings.encoder.bitrateKbps)kbps \(settings.encoder.codec.label); audio app=\(settings.audio.includeAppAudio) mic=\(settings.audio.includeMic)")
        let controller = StreamController(settings: settings, preset: preset, url: url) { [weak self] message in
            self?.finish(message)
        }
        self.controller = controller
        observeStopRequests()
        Task { await controller.start() }
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with sampleBufferType: RPSampleBufferType) {
        guard let controller else { return }
        switch sampleBufferType {
        case .video:
            if !videoConfigured, let dimensions = sampleBuffer.formatDescription?.dimensions {
                videoConfigured = true
                log("First video frame \(dimensions.width)x\(dimensions.height)")
                let width = Int(dimensions.width)
                let height = Int(dimensions.height)
                Task { await controller.configureVideo(sourceWidth: width, sourceHeight: height) }
            }
            controller.appendVideo(sampleBuffer)
        case .audioApp:
            controller.appendAppAudio(sampleBuffer)
        case .audioMic:
            if !loggedMic {
                loggedMic = true
                log("Microphone audio is arriving")
            }
            controller.appendMicAudio(sampleBuffer)
        @unknown default:
            break
        }
    }

    private var loggedMic = false

    override func broadcastPaused() {
        log("broadcastPaused")
        // ReplayKit simply stops sending frames; the connection stays up.
    }

    override func broadcastResumed() {
        log("broadcastResumed")
    }

    override func broadcastFinished() {
        log("broadcastFinished (stopped by user/system)")
        stopObservingStopRequests()
        let controller = self.controller
        self.controller = nil
        // Give the controller a moment to close the connection cleanly before
        // iOS tears the extension down.
        let done = DispatchSemaphore(value: 0)
        Task {
            await controller?.stop()
            done.signal()
        }
        _ = done.wait(timeout: .now() + 2)
    }

    // MARK: - Stopping

    private func finish(_ message: String) {
        log("Finishing broadcast: \(message)")
        stopObservingStopRequests()
        if let controller {
            self.controller = nil
            Task { await controller.stop(message: message) }
        }
        var status = SharedStore.loadStatus()
        status.state = .stopped
        status.message = message
        status.currentKbps = 0
        SharedStore.saveStatus(status)

        let error = NSError(domain: "ScreenRelay", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
        finishBroadcastWithError(error)
    }

    /// The app's Stop button posts a Darwin notification; end the broadcast
    /// when we hear it.
    private func observeStopRequests() {
        let observer = Unmanaged.passUnretained(self).toOpaque()
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            observer,
            { _, observer, _, _, _ in
                guard let observer else { return }
                let handler = Unmanaged<SampleHandler>.fromOpaque(observer).takeUnretainedValue()
                handler.finish("Stopped from the ScreenRelay app.")
            },
            SharedStore.stopNotification as CFString,
            nil,
            .deliverImmediately
        )
    }

    private func stopObservingStopRequests() {
        CFNotificationCenterRemoveEveryObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            Unmanaged.passUnretained(self).toOpaque()
        )
    }

    private func log(_ message: String) {
        SharedLog.write("ext", message)
    }

    deinit {
        stopObservingStopRequests()
    }
}
