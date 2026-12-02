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
    @State private var showSecrets = false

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
                secretField(preset.kind == .srt ? "Stream ID (optional)" : "Stream key (optional)", text: $preset.streamKey)
                if preset.kind == .srt {
                    secretField("Passphrase (optional)", text: $preset.passphrase)
                }
            } header: {
                Text("Address")
            } footer: {
                Text(preset.kind == .srt
                     ? "Paste the full address, or the server address plus the Stream ID separately. Options like ?latency=2000 can go in the address."
                     : "Paste the full address including the key, or the server address with the key in the box below.")
            }

            Section {
                HStack(alignment: .top) {
                    Text(finalAddress)
                        .font(.caption.monospaced())
                        .foregroundStyle(preset.validationMessage == nil ? Color.primary : Color.secondary)
                        .textSelection(.enabled)
                    Spacer()
                    Button {
                        showSecrets.toggle()
                    } label: {
                        Image(systemName: showSecrets ? "eye.slash" : "eye")
                    }
                    .buttonStyle(.borderless)
                }
                if let message = preset.validationMessage {
                    Label(message, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
            } header: {
                Text("Will stream to")
            }

            Section("Examples") {
                example("OBS (Media Source, SRT listener)", "srt://192.168.1.20:9000?latency=2000")
                example("MediaMTX / SRS", "srt://myserver:8890?streamid=publish:live")
                example("BELABOX Cloud / SRT relay", "srt://host:port")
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

    private var finalAddress: String {
        let text = preset.resolvedString
        if text.isEmpty { return "—" }
        if showSecrets { return text }
        guard let url = URL(string: text) else { return text }
        return SharedLog.redact(url)
    }

    private func secretField(_ title: String, text: Binding<String>) -> some View {
        Group {
            if showSecrets {
                TextField(title, text: text)
            } else {
                SecureField(title, text: text)
            }
        }
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .font(.body.monospaced())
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
