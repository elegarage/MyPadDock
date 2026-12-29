import SwiftUI

@main
struct MyPadDockApp: App {
    @StateObject private var pad = PadController()

    var body: some Scene {
        MenuBarExtra {
            PanelView(pad: pad)
        } label: {
            MenuBarLabel(pad: pad, updates: pad.updates)
        }
        .menuBarExtraStyle(.window)
    }
}

private struct MenuBarLabel: View {
    @ObservedObject var pad: PadController
    @ObservedObject var updates: DustyPadUpdates

    var body: some View {
        icon.accessibilityLabel("MyPadDock : \(pad.status.label)" + (hasUpdate ? ", mise à jour de dustyPad disponible" : ""))
    }

    private var hasUpdate: Bool { updates.available != nil }

    private var icon: Image {
        switch pad.status {
        case .unknown, .awake: Image(nsImage: hasUpdate ? MenuBarIcon.awakeWithBadge : MenuBarIcon.awake)
        case .asleep: Image(nsImage: hasUpdate ? MenuBarIcon.asleepWithBadge : MenuBarIcon.asleep)
        case .failed: Image(systemName: pad.status.symbol)
        }
    }
}
