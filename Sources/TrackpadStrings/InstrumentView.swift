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
            if !event.isARepeat { window?.toggleFullScreen(nil) }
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
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let activeNotes = Set(contacts.values.map(\.note))
            for note in noteLevels.indices {
                noteLevels[note] = activeNotes.contains(note) ? 1 : 0
            }
            displayedForce = force
            stopAnimation()
        } else if animationTimer == nil {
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
        var changing = false
        for note in noteLevels.indices {
            let target: CGFloat = activeNotes.contains(note) ? 1 : 0
            let speed: Double = target > 0 ? 38 : 19
            noteLevels[note] += (target - noteLevels[note]) * (1 - exp(-elapsed * speed))
            if abs(target - noteLevels[note]) < 0.003 {
                noteLevels[note] = target
            } else {
                changing = true
            }
        }
        displayedForce += (force - displayedForce) * (1 - exp(-elapsed * 24))
        if abs(force - displayedForce) < 0.003 {
            displayedForce = force
        } else {
            changing = true
        }
        needsDisplay = true
        if !changing { stopAnimation() }
    }

    private func stopAnimation() {
        animationTimer?.invalidate()
        animationTimer = nil
    }

    override func draw(_ dirtyRect: NSRect) {
        let compact = bounds.height < 640 || bounds.width < 920
        let margin: CGFloat = compact ? 32 : bounds.width >= 1800 ? 96 : 64
        let headerRuleY = bounds.maxY - (compact ? 112 : 152)
        let railWidth: CGFloat = compact ? 60 : 96
        let gridBottom: CGFloat = compact ? 68 : 88
        let gridTop = headerRuleY - (compact ? 32 : 48)
        let grid = CGRect(x: margin + railWidth, y: gridBottom,
                          width: bounds.width - 2 * margin - railWidth,
                          height: gridTop - gridBottom)
        drawBackground()
        drawHeader(left: margin, right: grid.maxX, ruleY: headerRuleY, compact: compact)
        drawGrid(grid, railX: margin, compact: compact)
        drawMarkers(grid)
        drawFooter(left: margin, right: grid.maxX, gridBottom: grid.minY, compact: compact)
    }

    private func drawBackground() {
        LucioTheme.background.setFill()
        bounds.fill()
        if let shaft = LucioTheme.shaft {
            let height = bounds.width * shaft.size.height / shaft.size.width
            shaft.draw(in: CGRect(x: 0, y: bounds.maxY - height, width: bounds.width, height: height),
                       from: .zero, operation: .sourceOver, fraction: 0.64,
                       respectFlipped: true, hints: nil)
        }
    }

    private func drawHeader(left: CGFloat, right: CGFloat, ruleY: CGFloat, compact: Bool) {
        let markSize: CGFloat = compact ? 36 : 48
        let titleY = ruleY + (compact ? 44 : 64)
        let titleX = left + markSize + (compact ? 12 : 16)
        let markRect = CGRect(x: left, y: titleY - markSize / 2, width: markSize, height: markSize)
        LucioTheme.mark?.draw(in: markRect)
        label("Trackpad Strings", x: titleX, y: titleY, size: compact ? 34 : 48, face: .display,
              color: LucioTheme.text, tracking: compact ? -0.5 : -0.96)
        label("Touch to pluck. Press for volume.", x: titleX, y: ruleY + (compact ? 17 : 26),
              size: compact ? 14 : 17, face: .body, color: LucioTheme.muted)

        let meterWidth: CGFloat = compact ? 152 : 248
        let meterLeft = right - meterWidth
        let meterY = ruleY + (compact ? 25 : 38)
        label("FORCE", x: meterLeft, y: meterY + 23, size: 12, face: .mono,
              color: LucioTheme.muted, tracking: 0.96)
        label("\(Int((displayedForce * 100).rounded()))%", x: right, y: meterY + 23, size: 16, face: .mono,
              color: LucioTheme.text, rightAligned: true)
        let track = CGRect(x: meterLeft, y: meterY, width: meterWidth, height: 4)
        rounded(track, radius: 2, fill: LucioTheme.steel.withAlphaComponent(0.37))
        if displayedForce > 0 {
            rounded(CGRect(x: track.minX, y: track.minY, width: meterWidth * displayedForce, height: 4),
                    radius: 2, fill: LucioTheme.accent)
        }
        horizontalRule(y: ruleY, left: left, right: right)
    }

    private func drawGrid(_ grid: CGRect, railX: CGFloat, compact: Bool) {
        let cellWidth = grid.width / CGFloat(NoteGrid.columns)
        let cellHeight = grid.height / CGFloat(NoteGrid.rows)
        let padding: CGFloat = compact ? 12 : 24
        let noteSize = min(compact ? 36 : 64, cellHeight * 0.45, cellWidth * 0.54)
        let board = NSBezierPath(roundedRect: grid, xRadius: 8, yRadius: 8)

        label("OCTAVE", x: railX, y: grid.maxY + (compact ? 14 : 20), size: 12, face: .mono,
              color: LucioTheme.muted, tracking: 0.96)
        for row in 0..<NoteGrid.rows {
            let y = grid.minY + CGFloat(row) * cellHeight
            let octaveY = y + cellHeight - (compact ? 23 : 40)
            label(String(NoteGrid.octave(forRow: row)), x: railX, y: octaveY,
                  size: compact ? 24 : 36, face: .display, color: LucioTheme.text)
            if row > 0 {
                horizontalRule(y: y, left: railX, right: grid.minX - (compact ? 16 : 24))
            }
        }

        NSGraphicsContext.saveGraphicsState()
        board.addClip()
        LucioTheme.surface.setFill()
        grid.fill()
        for row in 0..<NoteGrid.rows {
            for column in 0..<NoteGrid.columns {
                let note = row * NoteGrid.columns + column
                let cell = CGRect(x: grid.minX + CGFloat(column) * cellWidth,
                                  y: grid.minY + CGFloat(row) * cellHeight,
                                  width: cellWidth, height: cellHeight)
                drawCell(cell, note: note, level: noteLevels[note], noteSize: noteSize,
                         padding: padding, compact: compact)
            }
        }

        for row in 1..<NoteGrid.rows {
            horizontalRule(y: grid.minY + CGFloat(row) * cellHeight, left: grid.minX, right: grid.maxX)
        }
        for column in 1..<NoteGrid.columns {
            let x = grid.minX + CGFloat(column) * cellWidth
            LucioTheme.border.setFill()
            CGRect(x: x - 0.5, y: grid.minY, width: 1, height: grid.height).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        LucioTheme.border.setStroke()
        board.lineWidth = 1
        board.stroke()
    }

    private func drawCell(_ cell: CGRect, note: Int, level: CGFloat, noteSize: CGFloat, padding: CGFloat, compact: Bool) {
        if level > 0 {
            LucioTheme.accent.withAlphaComponent(level * 0.11).setFill()
            cell.fill()
            LucioTheme.accent.withAlphaComponent(level * 0.91).setFill()
            CGRect(x: cell.minX + 1, y: cell.minY + 1, width: 3, height: cell.height - 2).fill()
        }

        let x = cell.minX + padding
        let titleY = cell.maxY - min(compact ? 28 : 54, cell.height * 0.36)
        let text = LucioTheme.text.blended(withFraction: level, of: LucioTheme.accent) ?? LucioTheme.text
        label(NoteGrid.letters[note % NoteGrid.columns], x: x, y: titleY, size: noteSize, face: .display,
              color: text, tracking: -noteSize * 0.02)

        let key = CGRect(x: x, y: cell.minY + (compact ? 8 : 20), width: 24, height: 20)
        rounded(key, radius: 4, fill: LucioTheme.background,
                stroke: LucioTheme.steel.withAlphaComponent(0.38 + 0.30 * level))
        label(String(NoteGrid.keys[note]), x: key.minX + 8, y: key.midY, size: 12, face: .mono,
              color: level > 0.5 ? LucioTheme.text : LucioTheme.muted)
    }

    private func drawMarkers(_ grid: CGRect) {
        for contact in contacts.values {
            let x = grid.minX + grid.width * contact.position.x
            let y = grid.minY + grid.height * contact.position.y
            let ring = NSBezierPath(ovalIn: CGRect(x: x - 9, y: y - 9, width: 18, height: 18))
            LucioTheme.background.setFill()
            ring.fill()
            LucioTheme.accent.setStroke()
            ring.lineWidth = 1.5
            ring.stroke()
            LucioTheme.accent.setFill()
            NSBezierPath(ovalIn: CGRect(x: x - 2.5, y: y - 2.5, width: 5, height: 5)).fill()
        }
    }

    private func drawFooter(left: CGFloat, right: CGFloat, gridBottom: CGFloat, compact: Bool) {
        let ruleY = gridBottom - (compact ? 16 : 24)
        horizontalRule(y: ruleY, left: left, right: right)
        let y = ruleY - (compact ? 24 : 28)

        let fullscreen = window?.styleMask.contains(.fullScreen) == true
        let shortcut = fullscreen ? "Esc  Leave full screen" : "⌃⌘F  Full screen"
        let shortcutText = styled(shortcut, size: 12, face: .mono, color: LucioTheme.muted)
        let statusRight = right - shortcutText.size().width - (compact ? 24 : 48)
        let count = contacts.keys.filter(isTrackpadContact).count
        let status = audioError ?? "\(count) \(count == 1 ? "touch" : "touches")"
        let statusText = styled(status, size: 12, face: .mono,
                                color: audioError == nil ? LucioTheme.muted : LucioTheme.danger)
        draw(shortcutText, x: right, y: y, rightAligned: true)
        draw(statusText, x: statusRight, y: y, rightAligned: true)

        let noteX = left + 56
        label("NOTES", x: left, y: y, size: 12, face: .mono, color: LucioTheme.steel, tracking: 0.96)
        let notes = Set(contacts.values.map(\.note)).sorted().map(NoteGrid.label(for:))
        if notes.isEmpty {
            label("No notes playing", x: noteX, y: y, size: 14, face: .body, color: LucioTheme.muted)
            return
        }
        let available = statusRight - statusText.size().width - noteX - 16
        for visible in stride(from: notes.count, through: 0, by: -1) {
            let suffix = visible < notes.count ? " +\(notes.count - visible)" : ""
            let summary = styled(notes.prefix(visible).joined(separator: " · ") + suffix, size: 14,
                                 face: .mono, color: LucioTheme.text)
            if summary.size().width <= available {
                draw(summary, x: noteX, y: y)
                break
            }
        }
    }

    private func rounded(_ rect: CGRect, radius: CGFloat, fill: NSColor, stroke: NSColor? = nil) {
        let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
        fill.setFill()
        path.fill()
        if let stroke {
            stroke.setStroke()
            path.lineWidth = 1
            path.stroke()
        }
    }

    private func horizontalRule(y: CGFloat, left: CGFloat, right: CGFloat) {
        LucioTheme.border.setFill()
        CGRect(x: left, y: y - 0.5, width: right - left, height: 1).fill()
    }

    private func label(_ string: String, x: CGFloat, y: CGFloat, size: CGFloat, face: LucioTheme.Face,
                       color: NSColor, tracking: CGFloat = 0, rightAligned: Bool = false) {
        let text = styled(string, size: size, face: face, color: color, tracking: tracking)
        draw(text, x: x, y: y, rightAligned: rightAligned)
    }

    private func styled(_ string: String, size: CGFloat, face: LucioTheme.Face, color: NSColor,
                        tracking: CGFloat = 0) -> NSAttributedString {
        NSAttributedString(string: string, attributes: [
            .font: LucioTheme.font(face, size: size), .foregroundColor: color, .kern: tracking
        ])
    }

    private func draw(_ text: NSAttributedString, x: CGFloat, y: CGFloat, rightAligned: Bool = false) {
        let size = text.size()
        text.draw(at: CGPoint(x: rightAligned ? x - size.width : x, y: y - size.height / 2))
    }
}
