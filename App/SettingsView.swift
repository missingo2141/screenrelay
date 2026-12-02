import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel

    private let bitrates = [1500, 2500, 3500, 4500, 6000, 8000, 10000, 12000, 15000]

    var body: some View {
        Form {
            if model.isBroadcasting {
                Section {
                    Label("Changes apply the next time you start a broadcast.", systemImage: "info.circle")
                        .font(.footnote)
                }
            }

            Section {
                Picker("Resolution", selection: $model.settings.encoder.resolution) {
                    ForEach(OutputResolution.allCases) { Text($0.label).tag($0) }
                }
                Picker("Frame rate", selection: $model.settings.encoder.frameRate) {
                    Text("30 fps").tag(30)
                    Text("60 fps").tag(60)
                }
                Picker("Bitrate", selection: $model.settings.encoder.bitrateKbps) {
                    ForEach(bitrates, id: \.self) { kbps in
                        Text(String(format: "%.1f Mbps", Double(kbps) / 1000)).tag(kbps)
                    }
                }
                Picker("Codec", selection: $model.settings.encoder.codec) {
                    ForEach(VideoCodecChoice.allCases) { Text($0.label).tag($0) }
                }
                Picker("Keyframe every", selection: $model.settings.encoder.keyframeInterval) {
                    Text("1 s").tag(1)
                    Text("2 s").tag(2)
                }
                Toggle("Adaptive bitrate", isOn: $model.settings.encoder.adaptiveBitrate)
            } header: {
                Text("Video")
            } footer: {
                Text("HEVC looks better at the same bitrate and works well over SRT into OBS. Some RTMP services don't accept it, so use H.264 there. Adaptive bitrate drops quality when your connection struggles instead of freezing.")
            }

            Section {
                Toggle("Game audio", isOn: $model.settings.audio.includeAppAudio)
                if model.settings.audio.includeAppAudio {
                    volumeRow("Game volume", value: $model.settings.audio.appVolume)
                }
                Toggle("Microphone", isOn: $model.settings.audio.includeMic)
                if model.settings.audio.includeMic {
                    volumeRow("Mic volume", value: $model.settings.audio.micVolume)
                }
                Picker("Audio bitrate", selection: $model.settings.audio.bitrateKbps) {
                    Text("96 kbps").tag(96)
                    Text("128 kbps").tag(128)
                    Text("160 kbps").tag(160)
                }
            } header: {
                Text("Audio")
            } footer: {
                Text("The mic is only captured if you also turn on Microphone in the Start Broadcast sheet.")
            }

            Section {
                Toggle("Auto-reconnect", isOn: $model.settings.reconnect.enabled)
                if model.settings.reconnect.enabled {
                    Stepper("Max retry delay: \(model.settings.reconnect.maxDelaySeconds) s",
                            value: $model.settings.reconnect.maxDelaySeconds, in: 2...30)
                    Stepper("Stall timeout: \(model.settings.reconnect.stallTimeoutSeconds) s",
                            value: $model.settings.reconnect.stallTimeoutSeconds, in: 3...30)
                }
            } header: {
                Text("Connection")
            } footer: {
                Text("Keeps retrying for as long as the broadcast is running, reconnects straight away when you switch between Wi-Fi and cellular, and restarts the connection if it gets stuck.")
            }

            Section("About") {
                LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–")
                Link("Source code & help", destination: URL(string: "https://github.com/missingo2141/screenrelay")!)
                Text("Free and open source. Streaming powered by HaishinKit (BSD-3-Clause).")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Stream settings")
    }

    private func volumeRow(_ title: String, value: Binding<Double>) -> some View {
        HStack {
            Text(title).font(.subheadline).foregroundStyle(.secondary)
            Slider(value: value, in: 0...1)
            Text("\(Int(value.wrappedValue * 100))%")
                .font(.caption.monospacedDigit())
                .frame(width: 44, alignment: .trailing)
        }
    }
}
