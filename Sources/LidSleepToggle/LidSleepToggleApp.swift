import AppKit
import SwiftUI

@main
struct LidSleepToggleApp: App {
    @StateObject private var store = LidSleepStore()

    var body: some Scene {
        MenuBarExtra {
            MenuBarPopoverView(store: store)
        } label: {
            Image(systemName: store.menuBarSymbolName)
                .renderingMode(.template)
                .accessibilityLabel(store.menuBarAccessibilityLabel)
        }
        .menuBarExtraStyle(.window)
    }
}
