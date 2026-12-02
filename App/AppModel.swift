import Combine
import UIKit
import Foundation

@MainActor
final class AppModel: ObservableObject {
    @Published var settings: AppSettings {
        didSet { SharedStore.saveSettings(settings) }
    }
    @Published private(set) var status: BroadcastStatus
    /// True when iOS reports the screen is being recorded/broadcast by anyone.
    @Published private(set) var screenCaptured = false
    let appGroupAvailable: Bool

    private var timer: AnyCancellable?

    init() {
        settings = SharedStore.loadSettings()
        status = SharedStore.loadStatus()
        appGroupAvailable = SharedStore.isAppGroupAvailable
        let group = SharedStore.appGroupID
        let ext = SystemBroadcastPicker.extensionBundleID ?? "nil"
        SharedLog.write("app", "Launched. App Group \(group) available=\(appGroupAvailable), extension=\(ext)")
        timer = Timer.publish(every: 1, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in self?.refreshStatus() }
    }

    var isBroadcasting: Bool { status.isActive }

    /// Status as the UI should show it (a stale "live" means the extension died).
    var displayStatus: BroadcastStatus {
        var shown = status
        let claimsActive: Set<BroadcastStatus.State> = [.starting, .connecting, .live, .reconnecting, .waitingForNetwork]
        if !status.isFresh, claimsActive.contains(status.state) {
            shown.state = .idle
            shown.message = ""
        }
        return shown
    }

    func refreshStatus() {
        // Assign every tick (even if unchanged) so uptime and staleness refresh.
        status = SharedStore.loadStatus()
        let captured = UIScreen.main.isCaptured
        if captured != screenCaptured {
            screenCaptured = captured
            SharedLog.write("app", "Screen capture active: \(captured)")
        }
    }

    /// Something (another app, or a stuck session) is capturing the screen
    /// but it isn't our extension.
    var otherCaptureActive: Bool { screenCaptured && !isBroadcasting }

    func stopBroadcast() {
        SharedStore.postStop()
    }

    // MARK: Presets

    var activePresetID: UUID? {
        get { settings.activePreset?.id }
        set { settings.activePresetID = newValue }
    }

    func upsert(_ preset: ServerPreset) {
        if let index = settings.presets.firstIndex(where: { $0.id == preset.id }) {
            settings.presets[index] = preset
        } else {
            settings.presets.append(preset)
            if settings.presets.count == 1 { settings.activePresetID = preset.id }
        }
    }

    func deletePresets(at offsets: IndexSet) {
        settings.presets.remove(atOffsets: offsets)
        if settings.activePreset == nil || !settings.presets.contains(where: { $0.id == settings.activePresetID }) {
            settings.activePresetID = settings.presets.first?.id
        }
    }
}
