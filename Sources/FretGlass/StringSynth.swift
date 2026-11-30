import AVFoundation
import Synchronization

enum ContactID: Hashable {
    case touch(NSObject)
    case key(UInt16)
}

final class VoiceControl: Sendable {
    let note = Atomic<Int>(-1)
}

/// The main thread writes only atomics. The audio thread owns the voice and envelope state.
final class StringRenderer: @unchecked Sendable {
    let controls = (0..<32).map { _ in VoiceControl() }
    let pressure = Atomic<Float>(0)

    private static let tableLength = 1024
    private let body: [Float]
    private let pick: [Float]
    private let sampleRate: Float
    private let attackStep: Float
    private let releaseMultiplier: Float
    private let brightnessMultiplier: Float
    private let gainStep: Float
    private var gain: Float = 0
    private var voices = Array(repeating: Voice(), count: 64)
    private var activeSlots = Array(repeating: -1, count: 32)

    private struct Voice {
        var note = -1
        var phase: Float = 0
        var phaseStep: Float = 0
        var envelope: Float = 0
        var brightness: Float = 1
        var leftGain: Float = 0
        var rightGain: Float = 0
        var held = false
    }

    init(sampleRate: Float) {
        self.sampleRate = sampleRate
        attackStep = 1 / (0.018 * sampleRate)
        releaseMultiplier = exp(-1 / (0.065 * sampleRate))
        brightnessMultiplier = exp(-1 / (0.22 * sampleRate))
        gainStep = 1 - exp(-1 / (0.030 * sampleRate))

        // Model a plucked string with a bright initial spectrum and a mellow resonant body.
        // Limit harmonics so that the highest note cannot fold back above Nyquist.
        let highestNote = NoteGrid.frequency(for: NoteGrid.noteCount - 1)
        let harmonics = max(1, min(16, Int(sampleRate * 0.46 / highestNote)))
        let pluckPoint: Float = 0.20
        body = (0...Self.tableLength).map { sample in
            let angle = 2 * Float.pi * Float(sample) / Float(Self.tableLength)
            return 0.62 * sin(angle) + 0.15 * sin(2 * angle) + 0.09 * sin(3 * angle)
        }
        pick = (0...Self.tableLength).map { sample in
            let angle = 2 * Float.pi * Float(sample) / Float(Self.tableLength)
            var value: Float = 0
            for harmonic in 1...harmonics {
                let n = Float(harmonic)
                value += sin(Float.pi * n * pluckPoint) * sin(n * angle) / pow(n, 1.35)
            }
            return value
        }
    }

    func makeSource(format: AVAudioFormat) -> AVAudioSourceNode {
        AVAudioSourceNode(format: format) { @Sendable [self] _, _, frameCount, audioBufferList in
            let buffers = UnsafeMutableAudioBufferListPointer(audioBufferList)
            guard buffers.count == 2,
                  let left = buffers[0].mData?.assumingMemoryBound(to: Float.self),
                  let right = buffers[1].mData?.assumingMemoryBound(to: Float.self) else {
                return kAudio_ParamError
            }

            render(left: left, right: right, frames: Int(frameCount))
            return noErr
        }
    }

    func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frames: Int) {
        for index in 0..<frames {
            left[index] = 0
            right[index] = 0
        }

        var heldCount = 0
        for slot in controls.indices {
            let requested = controls[slot].note.load(ordering: .relaxed)
            let current = activeSlots[slot]
            if requested >= 0 { heldCount += 1 }
            if current >= 0 && voices[current].note == requested { continue }
            if current >= 0 {
                voices[current].held = false
                activeSlots[slot] = -1
            }
            if requested >= 0 {
                activeSlots[slot] = startVoice(note: requested)
            }
        }

        for index in voices.indices where voices[index].note >= 0 {
            var voice = voices[index]
            for frame in 0..<frames {
                let sampleIndex = Int(voice.phase)
                let fraction = voice.phase - Float(sampleIndex)
                let bodySample = body[sampleIndex] + (body[sampleIndex + 1] - body[sampleIndex]) * fraction
                let pickSample = pick[sampleIndex] + (pick[sampleIndex + 1] - pick[sampleIndex]) * fraction
                let sample = (0.36 * bodySample + voice.brightness * pickSample) * voice.envelope
                left[frame] += sample * voice.leftGain
                right[frame] += sample * voice.rightGain

                voice.phase += voice.phaseStep
                if voice.phase >= Float(Self.tableLength) { voice.phase -= Float(Self.tableLength) }
                voice.brightness *= brightnessMultiplier
                voice.envelope = voice.held ? min(1, voice.envelope + attackStep) : voice.envelope * releaseMultiplier
            }
            if !voice.held && voice.envelope < 0.001 {
                voice = Voice()
            }
            voices[index] = voice
        }

        let force = pressure.load(ordering: .relaxed)
        let targetGain = (0.20 + 0.80 * pow(force, 0.70)) * 0.52 / sqrt(Float(max(1, heldCount)))
        for frame in 0..<frames {
            gain += (targetGain - gain) * gainStep
            let l = left[frame] * gain
            let r = right[frame] * gain
            left[frame] = l / (1 + abs(l))
            right[frame] = r / (1 + abs(r))
        }
    }

    private func startVoice(note: Int) -> Int {
        // Each held contact owns its own voice. Spare voices let old notes fade out on slides.
        var slot = 0
        var quietest: Float = .greatestFiniteMagnitude
        for index in voices.indices {
            let voice = voices[index]
            if voice.note < 0 {
                slot = index
                break
            }
            if !voice.held && voice.envelope < quietest {
                quietest = voice.envelope
                slot = index
            }
        }

        let pan = Float(note % NoteGrid.columns - 3) * 0.085
        voices[slot] = Voice(
            note: note,
            phaseStep: NoteGrid.frequency(for: note) * Float(Self.tableLength) / sampleRate,
            leftGain: sqrt(0.5 - pan),
            rightGain: sqrt(0.5 + pan),
            held: true
        )
        return slot
    }
}

@MainActor
final class StringSynth {
    private let engine = AVAudioEngine()
    private let renderer: StringRenderer
    private var slots: [ContactID: Int] = [:]

    init() {
        let deviceRate = engine.outputNode.inputFormat(forBus: 0).sampleRate
        let sampleRate = deviceRate >= 8_000 ? deviceRate : 48_000
        let renderer = StringRenderer(sampleRate: Float(sampleRate))
        self.renderer = renderer

        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)!
        let source = renderer.makeSource(format: format)
        engine.attach(source)
        engine.connect(source, to: engine.mainMixerNode, format: format)
    }

    func start() throws {
        if !engine.isRunning {
            try engine.start()
        }
    }

    func update(notes: [ContactID: Int], pressure: Float) {
        renderer.pressure.store(min(1, max(0, pressure)), ordering: .relaxed)
        var used = Set<Int>()
        for (contact, slot) in slots where notes[contact] != nil {
            used.insert(slot)
        }

        var nextSlots: [ContactID: Int] = [:]
        for (contact, note) in notes {
            guard let slot = slots[contact] ?? renderer.controls.indices.first(where: { !used.contains($0) }) else {
                continue
            }
            nextSlots[contact] = slot
            used.insert(slot)
            renderer.controls[slot].note.store(note, ordering: .relaxed)
        }
        for slot in slots.values where !used.contains(slot) {
            renderer.controls[slot].note.store(-1, ordering: .relaxed)
        }
        slots = nextSlots
    }
}
