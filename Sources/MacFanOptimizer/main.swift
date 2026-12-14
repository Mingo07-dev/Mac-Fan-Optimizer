import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    var model: AppModel?
    var openMainWindow: (() -> Void)?

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { openMainWindow?() }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { model?.releaseAll() }
    }
}

struct MacFanOptimizerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        Window("Mac Fan Optimizer", id: "main") {
            MainWindow()
                .environmentObject(model)
                .onAppear { delegate.model = model }
        }
        .defaultSize(width: 900, height: 620)

        MenuBarExtra {
            MenuContent()
                .environmentObject(model)
        } label: {
            MenuBarLabel(delegate: delegate)
                .environmentObject(model)
        }
        .menuBarExtraStyle(.window)
    }
}

/// Status item: fan glyph + hottest chip group average.
struct MenuBarLabel: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openWindow) private var openWindow
    let delegate: AppDelegate

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "fan.fill")
            Text(model.menuBarTemperature).monospacedDigit()
        }
        .onAppear {
            delegate.model = model
            delegate.openMainWindow = { showMainWindow(openWindow) }
        }
    }
}

@MainActor
func showMainWindow(_ openWindow: OpenWindowAction) {
    NSApp.setActivationPolicy(.regular)
    openWindow(id: "main")
    NSApp.activate(ignoringOtherApps: true)
}

MacFanOptimizerApp.main()
