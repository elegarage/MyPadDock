import SwiftUI

@main
struct MyPadDockApp: App {
    @StateObject private var pad = PadController()

    var body: some Scene {
        MenuBarExtra {
            PanelView(pad: pad)
        } label: {
            Image(systemName: pad.status.symbol)
                .accessibilityLabel("MyPadDock : \(pad.status.label)")
        }
        .menuBarExtraStyle(.window)
    }
}
