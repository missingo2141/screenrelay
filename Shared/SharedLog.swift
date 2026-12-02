import Foundation

/// A small text log in the App Group container that both the app and the
/// broadcast extension write to. The app shows it under Diagnostics, so
/// problems inside the extension (which has no UI) are visible.
enum SharedLog {
    private static let maxBytes = 200_000
    private static let lock = NSLock()

    private static var fileURL: URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: SharedStore.appGroupID)?
            .appendingPathComponent("screenrelay.log")
    }

    private static let timestamp: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm:ss.SSS"
        return f
    }()

    /// `source` is "app" or "ext".
    static func write(_ source: String, _ message: String) {
        let line = "\(timestamp.string(from: Date())) [\(source)] \(message)\n"
        #if DEBUG
        print(line, terminator: "")
        #endif
        guard let url = fileURL, let data = line.data(using: .utf8) else { return }
        lock.lock(); defer { lock.unlock() }
        if let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
            if let size = try? handle.offset(), size > UInt64(maxBytes) {
                try? handle.close()
                trim(url)
            }
        } else {
            try? data.write(to: url)
        }
    }

    static func read() -> String {
        guard let url = fileURL, let text = try? String(contentsOf: url, encoding: .utf8) else { return "" }
        return text
    }

    static func clear() {
        guard let url = fileURL else { return }
        lock.lock(); defer { lock.unlock() }
        try? FileManager.default.removeItem(at: url)
    }

    /// Keep the newest half when the file grows too big.
    private static func trim(_ url: URL) {
        guard let data = try? Data(contentsOf: url) else { return }
        let keep = data.suffix(maxBytes / 2)
        try? keep.write(to: url)
    }

    /// Hides stream keys/passphrases when logging URLs.
    static func redact(_ url: URL) -> String {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return "(url)" }
        if components.scheme?.hasPrefix("rtmp") == true {
            var parts = components.path.split(separator: "/").map(String.init)
            if parts.count >= 2 { parts[parts.count - 1] = "••••" }
            components.path = "/" + parts.joined(separator: "/")
        }
        components.queryItems = components.queryItems?.map { item in
            let secret = ["passphrase", "streamid", "key", "token"].contains(item.name.lowercased())
            return URLQueryItem(name: item.name, value: secret ? "••••" : item.value)
        }
        if components.fragment != nil { components.fragment = "••••" }
        return components.string ?? "(url)"
    }
}
