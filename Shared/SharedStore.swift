import Foundation

/// Live state the broadcast extension reports back to the app.
struct BroadcastStatus: Codable, Equatable {
    enum State: String, Codable {
        case idle, starting, connecting, live, reconnecting, waitingForNetwork, stopped, failed
    }

    var state: State = .idle
    var message: String = ""
    var destination: String = ""
    var attempt: Int = 0
    var reconnectCount: Int = 0
    var currentKbps: Int = 0
    var targetKbps: Int = 0
    var startedAt: Date?
    var updatedAt: Date = Date()

    /// The extension can be killed by iOS without saying goodbye, so treat
    /// stale "live" reports as stopped.
    var isFresh: Bool { Date().timeIntervalSince(updatedAt) < 6 }

    var isActive: Bool {
        guard isFresh else { return false }
        switch state {
        case .starting, .connecting, .live, .reconnecting, .waitingForNetwork: return true
        default: return false
        }
    }
}

/// Settings and status shared between the app and the extension via the App Group.
enum SharedStore {
    private static let settingsKey = "settings.v1"
    private static let statusKey = "status.v1"

    /// Darwin notification the app posts to ask the extension to stop.
    static let stopNotification = "screenrelay.stop"

    static var appGroupID: String {
        Bundle.main.object(forInfoDictionaryKey: "AppGroupIdentifier") as? String ?? ""
    }

    static var defaults: UserDefaults {
        UserDefaults(suiteName: appGroupID) ?? .standard
    }

    /// False if the App Group isn't provisioned (settings then won't reach the extension).
    static var isAppGroupAvailable: Bool {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) != nil
    }

    static func loadSettings() -> AppSettings {
        guard let data = defaults.data(forKey: settingsKey),
              let settings = try? JSONDecoder().decode(AppSettings.self, from: data) else {
            return AppSettings()
        }
        return settings
    }

    static func saveSettings(_ settings: AppSettings) {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        defaults.set(data, forKey: settingsKey)
    }

    static func loadStatus() -> BroadcastStatus {
        guard let data = defaults.data(forKey: statusKey),
              let status = try? JSONDecoder().decode(BroadcastStatus.self, from: data) else {
            return BroadcastStatus()
        }
        return status
    }

    static func saveStatus(_ status: BroadcastStatus) {
        var status = status
        status.updatedAt = Date()
        guard let data = try? JSONEncoder().encode(status) else { return }
        defaults.set(data, forKey: statusKey)
    }

    static func postStop() {
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            CFNotificationName(stopNotification as CFString),
            nil, nil, true
        )
    }
}
