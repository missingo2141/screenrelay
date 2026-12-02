import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var model: AppModel
    @State private var showingNewPreset = false

    var body: some View {
        NavigationStack {
            List {
                if !model.appGroupAvailable {
                    Section {
                        Label("App Group not set up. Your settings won't reach the broadcast extension. See README → Setup.", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                            .font(.footnote)
                    }
                }

                if model.otherCaptureActive {
                    Section {
                        Label("iOS says the screen is already being recorded or broadcast by something else (another app, or a stuck session). Stop it from Control Center (long-press Screen Recording → Stop), or restart the iPhone if it won't clear.", systemImage: "record.circle")
                            .foregroundStyle(.orange)
                            .font(.footnote)
                    }
                }

                Section {
                    StatusCard(status: model.displayStatus, hasValidServer: model.settings.activePreset?.resolvedURL != nil)
                }

                Section("Destination") {
                    if model.settings.presets.isEmpty {
                        Button {
                            showingNewPreset = true
                        } label: {
                            Label("Add your first server", systemImage: "plus.circle.fill")
                        }
                    } else {
                        Picker("Server", selection: Binding(
                            get: { model.activePresetID },
                            set: { model.activePresetID = $0 }
                        )) {
                            ForEach(model.settings.presets) { preset in
                                Text("\(preset.name)  ·  \(preset.kind.rawValue)").tag(Optional(preset.id))
                            }
                        }
                        .disabled(model.isBroadcasting)
                    }
                    NavigationLink("Manage servers") {
                        PresetListView()
                    }
                }

                Section {
                    startStopButton
                } footer: {
                    Text(model.isBroadcasting
                         ? "You can also stop from the red status pill or Control Center."
                         : "Tap Start, then Start Broadcast. Turn on Microphone in that sheet if you want your voice. Then switch to your game.")
                }

                Section {
                    NavigationLink {
                        SettingsView()
                    } label: {
                        Label("Stream settings", systemImage: "slider.horizontal.3")
                    }
                } footer: {
                    Text(summary)
                }

                Section {
                    NavigationLink {
                        DiagnosticsView()
                    } label: {
                        Label("Diagnostics log", systemImage: "doc.text.magnifyingglass")
                    }
                }
            }
            .navigationTitle("ScreenRelay")
            .sheet(isPresented: $showingNewPreset) {
                NavigationStack {
                    PresetEditorView(preset: ServerPreset(name: "", url: "")) { model.upsert($0) }
                }
            }
        }
    }

    @ViewBuilder
    private var startStopButton: some View {
        if model.isBroadcasting {
            Button(role: .destructive) {
                model.stopBroadcast()
            } label: {
                Label("Stop broadcast", systemImage: "stop.circle.fill")
                    .frame(maxWidth: .infinity)
                    .font(.headline)
            }
        } else {
            let ready = model.settings.activePreset?.resolvedURL != nil
            StartBroadcastButton()
                .allowsHitTesting(ready)
                .opacity(ready ? 1 : 0.4)
        }
    }

    private var summary: String {
        let e = model.settings.encoder
        let a = model.settings.audio
        var audio: [String] = []
        if a.includeAppAudio { audio.append("game") }
        if a.includeMic { audio.append("mic") }
        return "\(e.resolution.label) · \(e.frameRate) fps · \(e.bitrateKbps / 1000).\((e.bitrateKbps % 1000) / 100) Mbps · \(e.codec.label) · audio: \(audio.isEmpty ? "off" : audio.joined(separator: " + "))"
    }
}

struct StatusCard: View {
    let status: BroadcastStatus
    let hasValidServer: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Circle()
                    .fill(color)
                    .frame(width: 12, height: 12)
                Text(title)
                    .font(.title3.weight(.semibold))
                Spacer()
                if status.state == .live, let started = status.startedAt {
                    Text(started, style: .timer)
                        .font(.body.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            if !status.message.isEmpty, status.state != .live || status.message != "Live" {
                Text(status.message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if status.isActive {
                HStack(spacing: 16) {
                    Label(status.destination, systemImage: "server.rack")
                    if status.state == .live {
                        Label("\(status.currentKbps) kbps", systemImage: "arrow.up")
                    }
                    if status.reconnectCount > 0 {
                        Label("\(status.reconnectCount)", systemImage: "arrow.triangle.2.circlepath")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
        }
        .padding(.vertical, 4)
    }

    private var title: String {
        switch status.state {
        case .idle: return hasValidServer ? "Ready" : "Add a server to get started"
        case .starting: return "Starting"
        case .connecting: return "Connecting"
        case .live: return "Live"
        case .reconnecting: return "Reconnecting"
        case .waitingForNetwork: return "Waiting for network"
        case .stopped: return "Stopped"
        case .failed: return "Failed"
        }
    }

    private var color: Color {
        switch status.state {
        case .live: return .red
        case .connecting, .starting, .reconnecting: return .orange
        case .waitingForNetwork: return .yellow
        case .failed: return .pink
        case .idle: return hasValidServer ? .green : .gray
        case .stopped: return .gray
        }
    }
}
