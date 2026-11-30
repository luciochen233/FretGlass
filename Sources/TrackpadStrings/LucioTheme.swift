import AppKit
import CoreText

@MainActor
enum LucioTheme {
    // LucioIP 2.1.0 dark semantic colors.
    static let background = color(0x111114)
    static let surface = color(0x1A1A1F)
    static let border = color(0x26262D)
    static let text = color(0xF3F1EC)
    static let muted = color(0xA6A9B3)
    static let steel = color(0x8A94A6)
    static let accent = color(0xFFF3CF)
    static let danger = color(0xF08A77)

    enum Face: String, CaseIterable {
        case display = "BricolageGrotesque-Bold"
        case body = "IBMPlexSans-Regular"
        case mono = "IBMPlexMono-Medium"
    }

    static let mark = image(named: "lucio-monogram-lit-dark")
    static let shaft = image(named: "lucio-shaft-dark")

    static func font(_ face: Face, size: CGFloat) -> NSFont {
        _ = registerFonts
        if let font = NSFont(name: face.rawValue, size: size) { return font }
        switch face {
        case .display: return .systemFont(ofSize: size, weight: .bold)
        case .body: return .systemFont(ofSize: size)
        case .mono: return .monospacedSystemFont(ofSize: size, weight: .medium)
        }
    }

    private static let resources: Bundle = {
        // Launch Services uses the app's Resources folder. SwiftPM's product also runs directly.
        if let url = Bundle.main.url(forResource: "TrackpadStrings_TrackpadStrings", withExtension: "bundle"),
           let bundle = Bundle(url: url) {
            return bundle
        }
        return .module
    }()

    private static let registerFonts: Void = {
        for face in Face.allCases {
            if let url = resources.url(forResource: face.rawValue, withExtension: "ttf", subdirectory: "Brand") {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
        }
    }()

    private static func image(named name: String) -> NSImage? {
        guard let url = resources.url(forResource: name, withExtension: "png", subdirectory: "Brand") else {
            return nil
        }
        return NSImage(contentsOf: url)
    }

    private static func color(_ hex: UInt32) -> NSColor {
        NSColor(
            srgbRed: CGFloat((hex >> 16) & 0xff) / 255,
            green: CGFloat((hex >> 8) & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255,
            alpha: 1
        )
    }
}
