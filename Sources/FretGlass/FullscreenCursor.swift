import AppKit
import CoreGraphics

@MainActor
final class FullscreenCursor {
    private struct Capture {
        let display: CGDirectDisplayID
        let previousPosition: CGPoint
    }

    private var capture: Capture?

    func acquire(on screen: NSScreen) {
        guard capture == nil,
              let screenNumber = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let previousPosition = CGEvent(source: nil)?.location else { return }

        let display = screenNumber.uint32Value
        let bounds = CGDisplayBounds(display)
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        guard CGDisplayHideCursor(display) == .success else { return }
        guard CGAssociateMouseAndMouseCursorPosition(0) == .success else {
            CGDisplayShowCursor(display)
            return
        }

        // AppKit routes touch and pressure events to the view under the cursor.
        guard CGWarpMouseCursorPosition(center) == .success else {
            CGAssociateMouseAndMouseCursorPosition(1)
            CGDisplayShowCursor(display)
            return
        }

        capture = Capture(display: display, previousPosition: previousPosition)
    }

    func release() {
        guard let capture else { return }
        self.capture = nil

        CGAssociateMouseAndMouseCursorPosition(1)
        CGWarpMouseCursorPosition(capture.previousPosition)
        CGDisplayShowCursor(capture.display)
    }
}
