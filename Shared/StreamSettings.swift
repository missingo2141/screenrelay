import Foundation

/// A saved destination, e.g. "Home OBS (SRT)" or "Twitch".
struct ServerPreset: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var name: String
    /// Full ingest URL.
    ///  - SRT:  srt://host:port?streamid=...&passphrase=...&latency=2000
    ///  - RTMP: rtmp://host/app  (stream key goes in `streamKey`)
    var url: String
    /// Optional RTMP stream key. Appended to the URL path when set.
    var streamKey: String = ""

    enum Kind: String { case srt = "SRT", rtmp = "RTMP", rtmps = "RTMPS", unknown = "?" }

    var kind: Kind {
        let scheme = URL(string: url.trimmingCharacters(in: .whitespaces))?.scheme?.lowercased()
        switch scheme {
        case "srt": return .srt
        case "rtmp": return .rtmp
        case "rtmps": return .rtmps
        default: return .unknown
        }
    }

    /// The URL handed to the streaming library.
    var resolvedURL: URL? {
        var base = url.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = streamKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if kind != .srt, !key.isEmpty {
            if base.hasSuffix("/") { base.removeLast() }
            base += "/" + key
        }
        guard let url = URL(string: base), url.host != nil, kind != .unknown else { return nil }
        return url
    }

    /// Why `resolvedURL` is nil, for showing in the editor.
    var validationMessage: String? {
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "Enter an srt:// or rtmp:// URL." }
        if kind == .unknown { return "URL must start with srt://, rtmp:// or rtmps://" }
        if URL(string: trimmed)?.host == nil { return "That URL doesn't have a host name." }
        if kind == .srt, URL(string: trimmed)?.port == nil { return "SRT URLs need a port, e.g. srt://192.168.1.10:9000" }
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
