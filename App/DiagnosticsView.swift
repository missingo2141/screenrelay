import SwiftUI
import UIKit

struct DiagnosticsView: View {
    @State private var log = ""
    @State private var copied = false
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                Text(log.isEmpty ? "Nothing logged yet. Start a broadcast and come back here." : log)
                    .font(.caption2.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                Color.clear.frame(height: 1).id("bottom")
            }
            .onAppear {
                reload()
                proxy.scrollTo("bottom")
            }
            .onReceive(timer) { _ in
                let latest = SharedLog.read()
                if latest != log {
                    log = latest
                    proxy.scrollTo("bottom")
                }
            }
        }
        .navigationTitle("Diagnostics")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button(copied ? "Copied" : "Copy") {
                    UIPasteboard.general.string = deviceInfo + log
                    copied = true
                }
                Menu {
                    Button("Clear log", role: .destructive) {
                        SharedLog.clear()
                        reload()
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
    }

    private func reload() { log = SharedLog.read() }

    private var deviceInfo: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        return "ScreenRelay \(version), iOS \(UIDevice.current.systemVersion), \(UIDevice.current.model)\n"
    }
}
