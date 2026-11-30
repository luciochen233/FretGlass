import AppKit
import AVFoundation
import QuartzCore

@MainActor
final class InstrumentView: NSView {
    private struct Contact {
        let position: CGPoint
        let note: Int
    }

    private let synth: StringSynth
    private var contacts: [ContactID: Contact] = [:]
    private var force: CGFloat = 0
    private var displayedForce: CGFloat = 0
    private var noteLevels = Array(repeating: CGFloat.zero, count: NoteGrid.noteCount)
    private var animationTimer: Timer?
    private var lastTick = CACurrentMediaTime()
    private var audioError: String?
    private var configurationObserver: (any NSObjectProtocol)?

    private let white = NSColor(srgbRed: 0.92, green: 0.95, blue: 1, alpha: 1)
    private let secondary = NSColor(srgbRed: 0.60, green: 0.66, blue: 0.75, alpha: 1)
    private let rowColors = [
        NSColor(srgbRed: 1, green: 0.66, blue: 0.47, alpha: 1),
        NSColor(srgbRed: 0.48, green: 0.92, blue: 0.77, alpha: 1),
        NSColor(srgbRed: 0.68, green: 0.71, blue: 1, alpha: 1)
    ]

    init(synth: StringSynth) {
        self.synth = synth
        super.init(frame: .zero)
        allowedTouchTypes = [.indirect]
        wantsRestingTouches = true
        pressureConfiguration = NSPressureConfiguration(pressureBehavior: .primaryGeneric)
        setAccessibilityLabel("Trackpad Strings instrument")
        setAccessibilityHelp("Touch the trackpad or use the letter keys shown on the notes. Press the trackpad to raise the volume.")
        configurationObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.startAudio() }
        }
        startAudio()
    }

    required init?(coder: NSCoder) { nil }

    override var acceptsFirstResponder: Bool { true }
    override var isOpaque: Bool { true }

    override func touchesBegan(with event: NSEvent) { updateTouches(event) }
    override func touchesMoved(with event: NSEvent) { updateTouches(event) }
    override func touchesEnded(with event: NSEvent) { updateTouches(event) }
    override func touchesCancelled(with event: NSEvent) {
        clearTrackpad()
        publishInput()
    }

    override func pressureChange(with event: NSEvent) {
        guard contacts.keys.contains(where: isTrackpadContact) else { return }
        let newForce = event.stage == 0 ? 0 : CGFloat(event.pressure)
        force = min(1, max(0, newForce))
        publishInput()
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53, window?.styleMask.contains(.fullScreen) == true {
            window?.toggleFullScreen(nil)
            return
        }
        guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
              let key = event.charactersIgnoringModifiers?.uppercased().first,
              let note = NoteGrid.keys.firstIndex(of: key) else {
            super.keyDown(with: event)
            return
        }
        guard !event.isARepeat else { return }
        contacts[.key(event.keyCode)] = Contact(position: NoteGrid.center(of: note), note: note)
        publishInput()
    }

    override func keyUp(with event: NSEvent) {
        if contacts.removeValue(forKey: .key(event.keyCode)) != nil {
            publishInput()
        } else {
            super.keyUp(with: event)
        }
    }

    func releaseInput() {
        contacts.removeAll()
        force = 0
        publishInput()
    }

    private func updateTouches(_ event: NSEvent) {
        for touch in event.touches(matching: .any, in: self) where touch.type == .indirect {
            guard let identity = touch.identity as? NSObject else { continue }
            let id = ContactID.touch(identity)
            if touch.phase.intersection(.touching).isEmpty {
                contacts.removeValue(forKey: id)
            } else {
                let point = touch.normalizedPosition
                contacts[id] = Contact(position: point, note: NoteGrid.note(at: point))
            }
        }
        if !contacts.keys.contains(where: isTrackpadContact) { force = 0 }
        publishInput()
    }

    private func isTrackpadContact(_ id: ContactID) -> Bool {
        if case .touch = id { return true }
        return false
    }

    private func clearTrackpad() {
        contacts = contacts.filter { !isTrackpadContact($0.key) }
        force = 0
    }

    private func startAudio() {
        do {
            try synth.start()
            audioError = nil
        } catch {
            audioError = "Audio output unavailable"
            NSLog("Could not start audio: %@", error.localizedDescription)
        }
        needsDisplay = true
    }

    private func publishInput() {
        synth.update(notes: contacts.mapValues(\.note), pressure: Float(force))
        needsDisplay = true
        if animationTimer == nil {
            lastTick = CACurrentMediaTime()
            let timer = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] timer in
                guard let self else {
                    timer.invalidate()
                    return
                }
                MainActor.assumeIsolated { self.advanceAnimation() }
            }
            animationTimer = timer
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    private func advanceAnimation() {
        let now = CACurrentMediaTime()
        let elapsed = min(0.1, now - lastTick)
        lastTick = now
        let activeNotes = Set(contacts.values.map(\.note))
        for note in noteLevels.indices {
            let target: CGFloat = activeNotes.contains(note) ? 1 : 0
            let speed: Double = target > 0 ? 28 : 9
            noteLevels[note] += (target - noteLevels[note]) * (1 - exp(-elapsed * speed))
        }
        displayedForce += (force - displayedForce) * (1 - exp(-elapsed * 20))
        needsDisplay = true
        if contacts.isEmpty && displayedForce < 0.002 && noteLevels.allSatisfy({ $0 < 0.002 }) {
            displayedForce = 0
            noteLevels = Array(repeating: 0, count: NoteGrid.noteCount)
            animationTimer?.invalidate()
            animationTimer = nil
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let margin = min(92, max(28, bounds.width * 0.050))
        let compact = bounds.height < 650
        let headerHeight: CGFloat = compact ? 91 : 125
        let footerHeight: CGFloat = compact ? 68 : 88
        let octaveWidth: CGFloat = compact ? 67 : 85
        let grid = CGRect(
            x: margin + octaveWidth,
            y: footerHeight,
            width: max(1, bounds.width - 2 * margin - octaveWidth),
            height: max(1, bounds.height - headerHeight - footerHeight)
        )
        drawBackground(context)
        drawHeader(margin: margin, grid: grid, compact: compact)
        drawGrid(grid, octaveX: margin, compact: compact)
        drawMarkers(grid)
        drawFooter(margin: margin, grid: grid, compact: compact)
    }

    private func drawBackground(_ context: CGContext) {
        let colors = [
            NSColor(srgbRed: 0.062, green: 0.078, blue: 0.130, alpha: 1).cgColor,
            NSColor(srgbRed: 0.028, green: 0.036, blue: 0.064, alpha: 1).cgColor
        ]
        if let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                                     colors: colors as CFArray, locations: nil) {
            context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: bounds.maxY),
                                       end: CGPoint(x: bounds.maxX * 0.75, y: 0), options: [.drawsAfterEndLocation])
        }
    }

    private func drawHeader(margin: CGFloat, grid: CGRect, compact: Bool) {
        let top = bounds.maxY - (compact ? 24 : 37)
        let mark = CGRect(x: margin, y: top - 39, width: 42, height: 39)
        rounded(mark, radius: 11, fill: rowColors[1].withAlphaComponent(0.11),
                stroke: rowColors[1].withAlphaComponent(0.44))
        for (i, height) in [10.0, 18.0, 24.0, 14.0].enumerated() {
            let x = mark.minX + 12 + CGFloat(i) * 6
            line(from: CGPoint(x: x, y: mark.midY - height / 2),
                 to: CGPoint(x: x, y: mark.midY + height / 2),
                 color: rowColors[1], width: 2)
        }
        label("Trackpad Strings", at: CGPoint(x: mark.maxX + 14, y: top - 23),
              size: compact ? 27 : 35, weight: .semibold, color: white)
        label("Touch to pluck. Press for volume.", at: CGPoint(x: mark.maxX + 15, y: top - 47),
              size: compact ? 12 : 14, weight: .medium, color: secondary)

        let meterWidth: CGFloat = compact ? 155 : 212
        let meterX = grid.maxX - meterWidth
        let meterY = top - 42
        label("FORCE", at: CGPoint(x: meterX, y: meterY + 25), size: 11,
              weight: .semibold, color: secondary, mono: true, tracking: 1.4)
        label("\(Int((displayedForce * 100).rounded()))%", at: CGPoint(x: grid.maxX, y: meterY + 25),
              size: 15, weight: .semibold, color: white, mono: true, alignment: .right)
        let segments = 28
        let gap: CGFloat = 2
        let width = (meterWidth - CGFloat(segments - 1) * gap) / CGFloat(segments)
        for index in 0..<segments {
            let segment = CGRect(x: meterX + CGFloat(index) * (width + gap), y: meterY,
                                 width: width, height: 7)
            rounded(segment, radius: 2, fill: white.withAlphaComponent(0.11))
            let amount = min(1, max(0, displayedForce * CGFloat(segments) - CGFloat(index)))
            if amount > 0 {
                rounded(CGRect(x: segment.minX, y: segment.minY, width: width * amount, height: segment.height),
                        radius: 2, fill: rowColors[1])
            }
        }
    }

    private func drawGrid(_ grid: CGRect, octaveX: CGFloat, compact: Bool) {
        let cellWidth = grid.width / CGFloat(NoteGrid.columns)
        let cellHeight = grid.height / CGFloat(NoteGrid.rows)
        let gap: CGFloat = compact ? 7 : 11
        let noteSize = min(62, max(28, min(cellWidth * 0.43, cellHeight * 0.38)))
        for row in 0..<NoteGrid.rows {
            let color = rowColors[row]
            let y = grid.minY + CGFloat(row) * cellHeight
            let rowMiddle = y + cellHeight / 2
            label("OCTAVE", at: CGPoint(x: octaveX, y: rowMiddle + 10), size: 10, weight: .semibold,
                  color: secondary, mono: true, tracking: 1.4)
            label(String(NoteGrid.octave(forRow: row)), at: CGPoint(x: octaveX, y: rowMiddle - 13),
                  size: compact ? 24 : 31, weight: .medium, color: color, mono: true)
            for column in 0..<NoteGrid.columns {
                let note = row * NoteGrid.columns + column
                let level = noteLevels[note]
                let cell = CGRect(x: grid.minX + CGFloat(column) * cellWidth, y: y,
                                  width: cellWidth, height: cellHeight)
                let tile = cell.insetBy(dx: gap / 2, dy: gap / 2)
                let radius: CGFloat = compact ? 11 : 15
                rounded(tile, radius: radius, fill: color.withAlphaComponent(0.045 + level * 0.17),
                        stroke: color.withAlphaComponent(0.19 + level * 0.68),
                        width: 1 + level * 0.55)

                let keyCenter = CGPoint(x: tile.midX, y: tile.minY + tile.height * 0.24)
                let key = CGRect(x: keyCenter.x - 12, y: keyCenter.y - 9, width: 24, height: 18)
                rounded(key, radius: 5, fill: color.withAlphaComponent(0.055 + level * 0.12),
                        stroke: color.withAlphaComponent(0.18 + level * 0.36))
                label(String(NoteGrid.keys[note]), at: keyCenter, size: 10, weight: .semibold,
                      color: secondary.blended(withFraction: level, of: color) ?? color, mono: true, alignment: .center)
                label(NoteGrid.letters[column], at: CGPoint(x: tile.midX, y: tile.minY + tile.height * 0.57),
                      size: noteSize, weight: .medium, color: white.blended(withFraction: level * 0.86, of: color) ?? white,
                      mono: true, alignment: .center)
                drawStrings(in: tile, color: color, level: level, note: note)
            }
        }
    }

    private func drawStrings(in tile: CGRect, color: NSColor, level: CGFloat, note: Int) {
        let halfWidth = min(38, tile.width * 0.28)
        let centerY = tile.minY + tile.height * 0.11
        let time = lastTick * 10 + Double(note) * 0.8
        for index in -1...1 {
            let y = centerY + CGFloat(index) * 3.5
            let vibration = sin(time + Double(index)) * level * (2 + 2 * displayedForce)
            let path = NSBezierPath()
            path.move(to: CGPoint(x: tile.midX - halfWidth, y: y))
            path.curve(to: CGPoint(x: tile.midX + halfWidth, y: y),
                       controlPoint1: CGPoint(x: tile.midX - halfWidth * 0.3, y: y + vibration),
                       controlPoint2: CGPoint(x: tile.midX + halfWidth * 0.3, y: y - vibration))
            color.withAlphaComponent(0.14 + level * 0.49).setStroke()
            path.lineWidth = 1
            path.stroke()
        }
    }

    private func drawMarkers(_ grid: CGRect) {
        for contact in contacts.values {
            let color = rowColors[contact.note / NoteGrid.columns]
            let p = CGPoint(x: grid.minX + grid.width * contact.position.x,
                            y: grid.minY + grid.height * contact.position.y)
            for radius in [CGFloat(20), 16] {
                let rect = CGRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2)
                color.withAlphaComponent(radius == 20 ? 0.10 : 0.22).setFill()
                NSBezierPath(ovalIn: rect).fill()
            }
            let ring = NSBezierPath(ovalIn: CGRect(x: p.x - 11, y: p.y - 11, width: 22, height: 22))
            NSColor(srgbRed: 0.025, green: 0.033, blue: 0.058, alpha: 0.85).setFill()
            ring.fill()
            color.setStroke()
            ring.lineWidth = 1.5
            ring.stroke()
            color.setFill()
            NSBezierPath(ovalIn: CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6)).fill()
        }
    }

    private func drawFooter(margin: CGFloat, grid: CGRect, compact: Bool) {
        let ruleY = grid.minY - (compact ? 11 : 16)
        line(from: CGPoint(x: margin, y: ruleY), to: CGPoint(x: grid.maxX, y: ruleY),
             color: white.withAlphaComponent(0.12), width: 1)
        let y = ruleY - (compact ? 21 : 25)
        let count = contacts.keys.filter(isTrackpadContact).count
        let notes = Set(contacts.values.map(\.note)).sorted()
        let separator = "  ·  "
        let noteNames = notes.map(NoteGrid.label(for:))
        let visibleNotes = Array(noteNames.prefix(compact ? 6 : 10))
        let remaining = noteNames.count - visibleNotes.count
        let playing = visibleNotes.joined(separator: separator) + (remaining > 0 ? "  +\(remaining)" : "")

        label(audioError ?? "\(count) \(count == 1 ? "touch" : "touches")", at: CGPoint(x: margin, y: y),
              size: 13, weight: .medium, color: audioError == nil ? secondary : rowColors[0], mono: true)
        label(notes.isEmpty ? "No notes playing" : playing, at: CGPoint(x: bounds.midX, y: y),
              size: 13, weight: .medium, color: notes.isEmpty ? secondary : white,
              mono: true, alignment: .center)
        let fullscreen = window?.styleMask.contains(.fullScreen) == true
        label(fullscreen ? "Esc  Leave full screen" : "⌃⌘F  Full screen",
              at: CGPoint(x: grid.maxX, y: y),
              size: 12, weight: .medium, color: secondary, mono: true, alignment: .right)
    }

    private func rounded(_ rect: CGRect, radius: CGFloat, fill: NSColor,
                         stroke: NSColor? = nil, width: CGFloat = 1) {
        let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
        fill.setFill()
        path.fill()
        if let stroke {
            stroke.setStroke()
            path.lineWidth = width
            path.stroke()
        }
    }

    private func line(from: CGPoint, to: CGPoint, color: NSColor, width: CGFloat) {
        let path = NSBezierPath()
        path.move(to: from)
        path.line(to: to)
        path.lineWidth = width
        path.lineCapStyle = .round
        color.setStroke()
        path.stroke()
    }

    private enum HorizontalAlignment { case left, center, right }

    private func label(_ string: String, at anchor: CGPoint, size: CGFloat, weight: NSFont.Weight,
                       color: NSColor, mono: Bool = false, tracking: CGFloat = 0,
                       alignment: HorizontalAlignment = .left) {
        let font = mono ? NSFont.monospacedSystemFont(ofSize: size, weight: weight)
                        : NSFont.systemFont(ofSize: size, weight: weight)
        let text = NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: color, .kern: tracking])
        let dimensions = text.size()
        let x: CGFloat
        switch alignment {
        case .left: x = anchor.x
        case .center: x = anchor.x - dimensions.width / 2
        case .right: x = anchor.x - dimensions.width
        }
        text.draw(at: CGPoint(x: x, y: anchor.y - dimensions.height / 2))
    }
}
