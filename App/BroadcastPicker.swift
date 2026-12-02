import ReplayKit
import SwiftUI

/// The Start button. iOS only lets Apple's own RPSystemBroadcastPickerView
/// start a screen broadcast, so we draw our label and lay a (nearly
/// transparent) real picker over it, stretched to the same size. The user's
/// tap lands on Apple's button directly, which is reliable on every iOS
/// version (unlike faking a tap from code).
struct StartBroadcastButton: View {
    var body: some View {
        ZStack {
            Label("Start broadcast", systemImage: "dot.radiowaves.left.and.right")
                .font(.headline)
                .foregroundStyle(Color.accentColor)
                .frame(maxWidth: .infinity, minHeight: 32)
            SystemBroadcastPicker()
                .opacity(0.02) // still tappable; fully transparent views aren't
        }
    }
}

struct SystemBroadcastPicker: UIViewRepresentable {
    static var extensionBundleID: String? {
        Bundle.main.object(forInfoDictionaryKey: "BroadcastExtensionBundleIdentifier") as? String
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> RPSystemBroadcastPickerView {
        let picker = RPSystemBroadcastPickerView(frame: CGRect(x: 0, y: 0, width: 200, height: 44))
        picker.preferredExtension = Self.extensionBundleID
        picker.showsMicrophoneButton = true
        picker.backgroundColor = .clear
        return picker
    }

    func updateUIView(_ picker: RPSystemBroadcastPickerView, context: Context) {
        DispatchQueue.main.async {
            for button in Self.buttons(in: picker) {
                button.frame = picker.bounds
                button.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                if !context.coordinator.hooked.contains(ObjectIdentifier(button)) {
                    context.coordinator.hooked.insert(ObjectIdentifier(button))
                    button.addTarget(context.coordinator, action: #selector(Coordinator.tapped), for: .touchUpInside)
                }
            }
        }
    }

    static func buttons(in view: UIView) -> [UIButton] {
        view.subviews.flatMap { sub -> [UIButton] in
            if let button = sub as? UIButton { return [button] }
            return buttons(in: sub)
        }
    }

    final class Coordinator: NSObject {
        var hooked = Set<ObjectIdentifier>()

        @objc func tapped() {
            SharedLog.write("app", "Start tapped → opening broadcast picker (extension: \(SystemBroadcastPicker.extensionBundleID ?? "nil"))")
        }
    }
}
