import SwiftUI

@main
struct PadDockApp: App {
    @StateObject private var pad = PadController()

    var body: some Scene {
        MenuBarExtra {
            PanelView(pad: pad)
        } label: {
            Image(systemName: pad.status.symbol)
                .accessibilityLabel("PadDock : \(pad.status.label)")
        }
        .menuBarExtraStyle(.window)
    }
}
