import SwiftUI

@main
struct MyPadDockApp: App {
    @StateObject private var pad = PadController()

    var body: some Scene {
        MenuBarExtra {
            PanelView(pad: pad)
        } label: {
            menuBarIcon.accessibilityLabel("MyPadDock : \(pad.status.label)")
        }
        .menuBarExtraStyle(.window)
    }

    private var menuBarIcon: Image {
        switch pad.status {
        case .unknown, .awake: Image(nsImage: MenuBarIcon.awake)
        case .asleep: Image(nsImage: MenuBarIcon.asleep)
        case .failed: Image(systemName: pad.status.symbol)
        }
    }
}
