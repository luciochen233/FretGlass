import AppKit

@main
struct TrackpadStringsApp {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
private final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var window: NSWindow?
    private var instrument: InstrumentView?

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMenu()

        let instrument = InstrumentView(synth: StringSynth())
        self.instrument = instrument
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1120, height: 740),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Trackpad Strings"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = LucioTheme.background
        window.minSize = NSSize(width: 700, height: 460)
        window.collectionBehavior = [.fullScreenPrimary]
        window.contentView = instrument
        window.delegate = self
        window.center()
        self.window = window

        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(instrument)
        NSApp.activate()
        DispatchQueue.main.async {
            window.toggleFullScreen(nil)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationDidResignActive(_ notification: Notification) { instrument?.releaseInput() }
    func windowDidResignKey(_ notification: Notification) { instrument?.releaseInput() }
    func windowWillClose(_ notification: Notification) { instrument?.releaseInput() }

    func windowDidEnterFullScreen(_ notification: Notification) { instrument?.needsDisplay = true }
    func windowDidExitFullScreen(_ notification: Notification) { instrument?.needsDisplay = true }

    private func installMenu() {
        let menu = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit Trackpad Strings", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        menu.addItem(appItem)

        let viewItem = NSMenuItem()
        let viewMenu = NSMenu(title: "View")
        let fullscreen = viewMenu.addItem(withTitle: "Toggle Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
        fullscreen.keyEquivalentModifierMask = [.control, .command]
        viewItem.submenu = viewMenu
        menu.addItem(viewItem)

        NSApp.mainMenu = menu
    }
}
