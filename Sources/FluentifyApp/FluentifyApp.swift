import SwiftUI
import AppKit
import FluentifyCore
import OllamaClient

@main
struct FluentifyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var viewModel = TranslationViewModel(translator: OllamaClient())

    private var screenScale: CGFloat {
        let width = Double(NSScreen.main?.frame.width ?? 1512)
        return CGFloat(Typography.screenScaleMultiplier(forScreenWidth: width))
    }

    var body: some Scene {
        WindowGroup("Fluentify") {
            TranslationPanelView(viewModel: viewModel)
                .frame(minWidth: 820 * screenScale, minHeight: 480 * screenScale)
                .task {
                    // Silent launch warm-up. Errors land on the banner via
                    // the view model so the user sees actionable text instead
                    // of a silent stall on the first translation.
                    try? await viewModel.warmUp()
                }
        }
        .windowResizability(.contentSize)
    }
}

/// Ensures the window appears in the foreground when launched via `swift run`
/// (without a proper .app bundle, the process otherwise defaults to a quiet
/// background activation policy on some macOS versions).
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var menuBarController: MenuBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)

        if let window = NSApp.windows.first {
            // Retain the window so closing the red button hides it rather than
            // destroying it — the menu-bar icon needs to reopen the same panel.
            window.isReleasedWhenClosed = false
            menuBarController = MenuBarController(targetWindow: window)
        }
    }
}
