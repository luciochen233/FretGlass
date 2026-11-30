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
    private let cursor = FullscreenCursor()
    private var fullscreenReady = false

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

    func applicationDidBecomeActive(_ notification: Notification) { captureCursorIfReady() }
    func applicationWillResignActive(_ notification: Notification) { cursor.release() }
    func applicationDidResignActive(_ notification: Notification) { instrument?.releaseInput() }
    func applicationWillTerminate(_ notification: Notification) { cursor.release() }

    func windowDidBecomeKey(_ notification: Notification) { captureCursorIfReady() }

    func windowDidResignKey(_ notification: Notification) {
        cursor.release()
        instrument?.releaseInput()
    }

    func windowDidChangeScreen(_ notification: Notification) {
        cursor.release()
        captureCursorIfReady()
    }

    func windowWillClose(_ notification: Notification) {
        fullscreenReady = false
        cursor.release()
        instrument?.releaseInput()
    }

    func windowDidEnterFullScreen(_ notification: Notification) {
        fullscreenReady = true
        captureCursorIfReady()
        instrument?.needsDisplay = true
    }

    func windowWillExitFullScreen(_ notification: Notification) {
        fullscreenReady = false
        cursor.release()
    }

    func windowDidExitFullScreen(_ notification: Notification) { instrument?.needsDisplay = true }

    func windowDidFailToExitFullScreen(_ window: NSWindow) {
        fullscreenReady = window.styleMask.contains(.fullScreen)
        captureCursorIfReady()
    }

    private func captureCursorIfReady() {
        guard fullscreenReady, NSApp.isActive, let window, window.isKeyWindow, let screen = window.screen else { return }
        cursor.acquire(on: screen)
    }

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
