import SwiftUI

struct PresetListView: View {
    @EnvironmentObject private var model: AppModel
    @State private var editing: ServerPreset?

    var body: some View {
        List {
            ForEach(model.settings.presets) { preset in
                Button {
                    editing = preset
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(preset.name).foregroundStyle(.primary)
                            Text(preset.url)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Spacer()
                        if preset.id == model.activePresetID {
                            Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                        }
                    }
                }
                .swipeActions(edge: .leading) {
                    Button("Use") { model.activePresetID = preset.id }.tint(.accentColor)
                }
            }
            .onDelete(perform: model.deletePresets)
        }
        .overlay {
            if model.settings.presets.isEmpty {
                Text("No servers yet. Tap + to add one.").foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Servers")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    editing = ServerPreset(name: "", url: "")
                } label: {
                    Image(systemName: "plus")
                }
            }
            ToolbarItem(placement: .secondaryAction) { EditButton() }
        }
        .sheet(item: $editing) { preset in
            NavigationStack {
                PresetEditorView(preset: preset) { model.upsert($0) }
            }
        }
    }
}

struct PresetEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @State var preset: ServerPreset
    let onSave: (ServerPreset) -> Void
    @State private var showKey = false

    var body: some View {
        Form {
            Section("Name") {
                TextField("e.g. Home OBS", text: $preset.name)
            }
            Section {
                TextField("srt://… or rtmp://…", text: $preset.url, axis: .vertical)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.body.monospaced())
                if preset.kind != .srt {
                    HStack {
                        Group {
                            if showKey {
                                TextField("Stream key (optional)", text: $preset.streamKey)
                            } else {
                                SecureField("Stream key (optional)", text: $preset.streamKey)
                            }
                        }
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        Button {
                            showKey.toggle()
                        } label: {
                            Image(systemName: showKey ? "eye.slash" : "eye")
                        }
                        .buttonStyle(.borderless)
                    }
                }
            } header: {
                Text("Server URL")
            } footer: {
                if let message = preset.validationMessage {
                    Text(message).foregroundStyle(.orange)
                } else {
                    Text(preset.kind == .srt
                         ? "SRT options go in the URL, e.g. ?streamid=…&passphrase=…&latency=2000"
                         : "Paste the server URL and the stream key separately, or put the key at the end of the URL.")
                }
            }

            Section("Examples") {
                example("OBS (Media Source, SRT listener)", "srt://192.168.1.20:9000?latency=2000")
                example("MediaMTX / SRS", "srt://myserver:8890?streamid=publish:live")
                example("BELABOX Cloud / SRT relay", "srt://host:port?streamid=YOUR_KEY")
                example("Twitch (RTMP)", "rtmp://live.twitch.tv/app")
            }
        }
        .navigationTitle(preset.name.isEmpty ? "New server" : preset.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    if preset.name.trimmingCharacters(in: .whitespaces).isEmpty {
                        preset.name = URL(string: preset.url)?.host ?? "Server"
                    }
                    onSave(preset)
                    dismiss()
                }
                .disabled(preset.validationMessage != nil)
            }
        }
    }

    private func example(_ title: String, _ url: String) -> some View {
        Button {
            preset.url = url
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline).foregroundStyle(.primary)
                Text(url).font(.caption.monospaced()).foregroundStyle(.secondary)
            }
        }
    }
}
