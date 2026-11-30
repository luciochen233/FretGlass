import Foundation

enum NoteGrid {
    static let columns = 7
    static let rows = 3
    static let noteCount = columns * rows
    static let letters = ["C", "D", "E", "F", "G", "A", "B"]
    static let keys = Array("ZXCVBNMASDFGHJQWERTYU")
    private static let semitones = [0, 2, 4, 5, 7, 9, 11]

    static func note(at position: CGPoint) -> Int {
        let column = min(columns - 1, Int(min(1, max(0, position.x)) * CGFloat(columns)))
        let row = min(rows - 1, Int(min(1, max(0, position.y)) * CGFloat(rows)))
        return row * columns + column
    }

    static func center(of note: Int) -> CGPoint {
        CGPoint(
            x: (CGFloat(note % columns) + 0.5) / CGFloat(columns),
            y: (CGFloat(note / columns) + 0.5) / CGFloat(rows)
        )
    }

    static func octave(forRow row: Int) -> Int { 3 + row }

    static func label(for note: Int) -> String {
        "\(letters[note % columns])\(octave(forRow: note / columns))"
    }

    static func frequency(for note: Int) -> Float {
        let midi = 48 + (note / columns) * 12 + semitones[note % columns]
        return 440 * pow(2, Float(midi - 69) / 12)
    }
}
