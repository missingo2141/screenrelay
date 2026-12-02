import Foundation
import HaishinKit

/// Wraps HaishinKit's adaptive-bitrate strategy so we also see the
/// once-per-second network reports. The controller uses them for the
/// live bitrate readout and for detecting a stalled connection.
actor TrafficMonitor: StreamBitRateStrategy {
    nonisolated let mamimumVideoBitRate: Int
    nonisolated let mamimumAudioBitRate: Int = 0

    private let adaptive: StreamVideoAdaptiveBitRateStrategy?
    private let onReport: @Sendable (NetworkMonitorReport) async -> Void

    init(maximumVideoBitRate: Int, adaptive: Bool, onReport: @escaping @Sendable (NetworkMonitorReport) async -> Void) {
        self.mamimumVideoBitRate = maximumVideoBitRate
        self.adaptive = adaptive ? StreamVideoAdaptiveBitRateStrategy(mamimumVideoBitrate: maximumVideoBitRate) : nil
        self.onReport = onReport
    }

    func adjustBitrate(_ event: NetworkMonitorEvent, stream: some StreamConvertible) async {
        if let adaptive {
            await adaptive.adjustBitrate(event, stream: stream)
        }
        switch event {
        case .status(let report), .publishInsufficientBWOccured(let report):
            await onReport(report)
        case .reset:
            break
        }
    }
}
