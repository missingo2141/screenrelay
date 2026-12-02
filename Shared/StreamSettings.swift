import Foundation

/// A saved destination, e.g. "Home OBS (SRT)" or "Twitch".
///
/// The stream key can live either inside `url` or in `streamKey`; if both are
/// given and the URL doesn't already contain the key, the key is added:
///  - RTMP/RTMPS: appended as the last path part  (rtmp://host/app + key → rtmp://host/app/key)
///  - SRT:        added as `streamid=` unless the URL already has a streamid
struct ServerPreset: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var name: String
    var url: String
    /// RTMP stream key, or SRT stream ID.
    var streamKey: String = ""
    /// SRT encryption passphrase (optional, SRT only).
    var passphrase: String = ""

    enum Kind: String { case srt = "SRT", rtmp = "RTMP", rtmps = "RTMPS", unknown = "?" }

    init(id: UUID = UUID(), name: String, url: String, streamKey: String = "", passphrase: String = "") {
        self.id = id
        self.name = name
        self.url = url
        self.streamKey = streamKey
        self.passphrase = passphrase
    }

    // Tolerates presets saved before newer fields existed.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Server"
        url = try c.decodeIfPresent(String.self, forKey: .url) ?? ""
        streamKey = try c.decodeIfPresent(String.self, forKey: .streamKey) ?? ""
        passphrase = try c.decodeIfPresent(String.self, forKey: .passphrase) ?? ""
    }

    private var trimmedURL: String { url.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var trimmedKey: String { streamKey.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var trimmedPassphrase: String { passphrase.trimmingCharacters(in: .whitespacesAndNewlines) }

    var kind: Kind {
        let lower = trimmedURL.lowercased()
        if lower.hasPrefix("srt://") { return .srt }
        if lower.hasPrefix("rtmps://") { return .rtmps }
        if lower.hasPrefix("rtmp://") { return .rtmp }
        return .unknown
    }

    /// The full address after merging in the key/passphrase fields.
    var resolvedString: String {
        var base = trimmedURL
        let key = trimmedKey
        switch kind {
        case .rtmp, .rtmps:
            if !key.isEmpty, !base.hasSuffix("/" + key) {
                while base.hasSuffix("/") { base.removeLast() }
                base += "/" + key
            }
        case .srt:
            var params: [String] = []
            if !key.isEmpty, !base.lowercased().contains("streamid=") {
                params.append("streamid=" + key)
            }
            if !trimmedPassphrase.isEmpty, !base.lowercased().contains("passphrase=") {
                params.append("passphrase=" + trimmedPassphrase)
            }
            if !params.isEmpty {
                base += (base.contains("?") ? "&" : "?") + params.joined(separator: "&")
            }
        case .unknown:
            break
        }
        return base
    }

    /// The URL handed to the streaming library.
    var resolvedURL: URL? {
        guard kind != .unknown, let url = URL(string: resolvedString), url.host != nil else { return nil }
        return url
    }

    /// Why `resolvedURL` is nil, for showing in the editor.
    var validationMessage: String? {
        if trimmedURL.isEmpty { return "Enter an srt:// or rtmp:// address." }
        if kind == .unknown { return "Address must start with srt://, rtmp:// or rtmps://" }
        if trimmedURL.contains(" ") || trimmedKey.contains(" ") { return "Remove the spaces from the address or key." }
        guard let url = URL(string: resolvedString), url.host != nil else { return "That address doesn't look right (no host name)." }
        if kind == .srt, url.port == nil { return "SRT addresses need a port, e.g. srt://192.168.1.10:9000" }
        if kind != .srt, url.pathComponents.filter({ $0 != "/" }).count < 2 {
            return "RTMP needs an app and a stream key, e.g. rtmp://host/live + your key."
        }
        return nil
    }
}

enum OutputResolution: String, Codable, CaseIterable, Identifiable {
    case p720, p1080, native
    var id: String { rawValue }
    var label: String {
        switch self {
        case .p720: return "720p"
        case .p1080: return "1080p"
        case .native: return "Native"
        }
    }
    /// Target length of the *short* edge in pixels, nil = keep native size.
    var shortEdge: Int? {
        switch self {
        case .p720: return 720
        case .p1080: return 1080
        case .native: return nil
        }
    }
}

enum VideoCodecChoice: String, Codable, CaseIterable, Identifiable {
    case h264, hevc
    var id: String { rawValue }
    var label: String { self == .h264 ? "H.264" : "HEVC (H.265)" }
}

struct EncoderSettings: Codable, Hashable {
    var resolution: OutputResolution = .p1080
    var frameRate: Int = 30
    var bitrateKbps: Int = 6000
    var codec: VideoCodecChoice = .h264
    /// Seconds between keyframes. Shorter = faster recovery after packet loss.
    var keyframeInterval: Int = 1
    /// Lower the bitrate automatically when the connection struggles.
    var adaptiveBitrate: Bool = true
}

struct AudioSettings: Codable, Hashable {
    var includeAppAudio: Bool = true
    var includeMic: Bool = true
    var appVolume: Double = 1.0
    var micVolume: Double = 1.0
    var bitrateKbps: Int = 128
}

struct ReconnectSettings: Codable, Hashable {
    /// Keep retrying forever while the broadcast is running.
    var enabled: Bool = true
    /// Upper bound for the back-off delay between attempts, in seconds.
    var maxDelaySeconds: Int = 10
    /// Force a reconnect if the connection is stuck (data queued but nothing sent) for this long.
    var stallTimeoutSeconds: Int = 8
}

struct AppSettings: Codable, Hashable {
    var presets: [ServerPreset] = []
    var activePresetID: UUID?
    var encoder = EncoderSettings()
    var audio = AudioSettings()
    var reconnect = ReconnectSettings()

    var activePreset: ServerPreset? {
        presets.first { $0.id == activePresetID } ?? presets.first
    }

    // Tolerate settings saved by older versions that lack newer keys.
    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        presets = (try? c.decode([ServerPreset].self, forKey: .presets)) ?? []
        activePresetID = try? c.decode(UUID.self, forKey: .activePresetID)
        encoder = (try? c.decode(EncoderSettings.self, forKey: .encoder)) ?? EncoderSettings()
        audio = (try? c.decode(AudioSettings.self, forKey: .audio)) ?? AudioSettings()
        reconnect = (try? c.decode(ReconnectSettings.self, forKey: .reconnect)) ?? ReconnectSettings()
    }
}
