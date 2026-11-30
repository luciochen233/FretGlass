import Foundation
import Testing
@testable import TrackpadStrings

private let sampleRate: Float = 48_000

@Test func gridMapsAllCellsAndEdges() {
    for note in 0..<NoteGrid.noteCount {
        #expect(NoteGrid.note(at: NoteGrid.center(of: note)) == note)
    }
    #expect(NoteGrid.note(at: CGPoint(x: 0, y: 0)) == 0)
    #expect(NoteGrid.note(at: CGPoint(x: 1, y: 1)) == 20)
    #expect(NoteGrid.note(at: CGPoint(x: 0, y: 1)) == 14)
    #expect(NoteGrid.label(for: 14) == "C5")
    #expect(NoteGrid.frequency(for: 12) == 440)
}

@Test func simultaneousContactsPlayTheirOwnPitches() {
    let notes = [7, 9, 11] // C4, E4, G4
    let chord = StringRenderer(sampleRate: sampleRate)
    for (slot, note) in notes.enumerated() {
        chord.controls[slot].note.store(note, ordering: .relaxed)
    }
    let sound = render(chord, frames: 12_000)
    for note in notes {
        let amplitude = energy(at: NoteGrid.frequency(for: note), in: sound)
        #expect(amplitude > 0.005)
        #expect(amplitude > 6 * energy(at: NoteGrid.frequency(for: 8), in: sound))
    }
}

@Test func forceRaisesChordVolumeAndVoicesFadeOut() {
    let renderer = StringRenderer(sampleRate: sampleRate)
    renderer.controls[0].note.store(7, ordering: .relaxed)
    renderer.controls[1].note.store(9, ordering: .relaxed)
    let onset = render(renderer, frames: 24_000)
    #expect(onset.first == 0)
    #expect(rms(onset.prefix(200)) < rms(onset[1_000..<1_200]))

    let quiet = render(renderer, frames: 12_000)
    renderer.pressure.store(1, ordering: .relaxed)
    let loud = render(renderer, frames: 12_000)
    #expect(rms(loud.suffix(4_000)) > 3 * rms(quiet.suffix(4_000)))

    renderer.controls[0].note.store(-1, ordering: .relaxed)
    renderer.controls[1].note.store(-1, ordering: .relaxed)
    let release = render(renderer, frames: 24_000)
    #expect(rms(release.prefix(2_400)) > 0.01)
    #expect(rms(release.suffix(2_400)) < 0.0002)
    #expect(render(renderer, frames: 512).allSatisfy { $0 == 0 })
}

private func render(_ renderer: StringRenderer, frames: Int) -> [Float] {
    var left = Array(repeating: Float.zero, count: frames)
    var right = left
    left.withUnsafeMutableBufferPointer { left in
        right.withUnsafeMutableBufferPointer { right in
            for start in stride(from: 0, to: frames, by: 256) {
                renderer.render(left: left.baseAddress! + start, right: right.baseAddress! + start,
                                frames: min(256, frames - start))
            }
        }
    }
    return left
}

private func rms(_ samples: ArraySlice<Float>) -> Float {
    sqrt(samples.reduce(0) { $0 + $1 * $1 } / Float(samples.count))
}

private func energy(at frequency: Float, in samples: [Float]) -> Float {
    var real: Float = 0
    var imaginary: Float = 0
    for index in samples.indices {
        let phase = 2 * Float.pi * frequency * Float(index) / sampleRate
        real += samples[index] * cos(phase)
        imaginary += samples[index] * sin(phase)
    }
    return hypot(real, imaginary) / Float(samples.count)
}
