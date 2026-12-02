import ReplayKit
import SwiftUI

/// iOS only lets the system's RPSystemBroadcastPickerView start a broadcast.
/// We keep one hidden in the view hierarchy and tap its button for the user
/// when they press our own Start button.
final class BroadcastPickerController {
    fileprivate let picker: RPSystemBroadcastPickerView

    init() {
        picker = RPSystemBroadcastPickerView(frame: CGRect(x: 0, y: 0, width: 44, height: 44))
        picker.preferredExtension = Bundle.main.object(forInfoDictionaryKey: "BroadcastExtensionBundleIdentifier") as? String
        picker.showsMicrophoneButton = true
    }

    func present() {
        for case let button as UIButton in picker.subviews {
            button.sendActions(for: .touchUpInside)
            return
        }
        // Newer iOS versions nest the button deeper.
        if let button = findButton(in: picker) {
            button.sendActions(for: .touchUpInside)
        }
    }

    private func findButton(in view: UIView) -> UIButton? {
        for subview in view.subviews {
            if let button = subview as? UIButton { return button }
            if let nested = findButton(in: subview) { return nested }
        }
        return nil
    }
}

/// Invisible host that puts the picker into the window (it must be on screen
/// to present the sheet).
struct BroadcastPickerHost: UIViewRepresentable {
    let controller: BroadcastPickerController

    func makeUIView(context: Context) -> UIView {
        let container = UIView(frame: .zero)
        container.isUserInteractionEnabled = false
        container.alpha = 0.011 // effectively invisible but still "visible" to UIKit
        container.addSubview(controller.picker)
        return container
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}
