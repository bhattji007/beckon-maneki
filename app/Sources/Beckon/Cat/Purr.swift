import AVFoundation

/// Synthesised purr: low brown noise, amplitude-modulated at ~26 Hz, with slow
/// in/out "breaths". No audio files. Engine only runs while purring.
final class Purr {
    private var engine: AVAudioEngine?
    private var node: AVAudioSourceNode?
    private let state = PurrState()

    final class PurrState: @unchecked Sendable {
        var phase: Double = 0
        var breath: Double = 0
        var brown: Double = 0
        var lp: Double = 0
        var gain: Double = 0
        var targetGain: Double = 0
        var rng: UInt32 = 0x9E3779B9
    }

    init() {
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main) { [weak self] _ in
            self?.engine?.stop(); self?.engine = nil   // rebuilt on next purr with the new device
        }
    }

    func start() {
        state.targetGain = 0.55
        if engine == nil { build() }
        if let e = engine, !e.isRunning { try? e.start() }
    }

    func stop() {
        state.targetGain = 0
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            guard let self, self.state.targetGain == 0 else { return }
            self.engine?.stop()
        }
    }

    private func build() {
        let e = AVAudioEngine()
        let fmt = e.outputNode.outputFormat(forBus: 0)
        let sr = fmt.sampleRate > 0 ? fmt.sampleRate : 44100
        let mono = AVAudioFormat(standardFormatWithSampleRate: sr, channels: 1)!
        let s = state
        let n = AVAudioSourceNode(format: mono) { _, _, frameCount, abl -> OSStatus in
            let buffers = UnsafeMutableAudioBufferListPointer(abl)
            for frame in 0..<Int(frameCount) {
                s.gain += (s.targetGain - s.gain) * 0.0004
                s.phase += 26.0 / sr
                if s.phase > 1 { s.phase -= 1 }
                s.breath += 0.55 / sr          // ~1.8 s per breath cycle
                if s.breath > 1 { s.breath -= 1 }
                s.rng ^= s.rng << 13; s.rng ^= s.rng >> 17; s.rng ^= s.rng << 5
                let white = Double(s.rng) / Double(UInt32.max) * 2 - 1
                s.brown = (s.brown + 0.02 * white) / 1.02
                s.lp += (s.brown - s.lp) * 0.08
                // pulse shape: sharp-ish rattle each cycle
                let pulse = pow(max(0, sin(2 * .pi * s.phase)), 3)
                // inhale is softer and slightly faster than exhale
                let br = s.breath < 0.45 ? 0.55 : 1.0
                let v = s.lp * 9 * pulse * br * s.gain
                for b in buffers {
                    let p = b.mData!.assumingMemoryBound(to: Float.self)
                    p[frame] = Float(max(-1, min(1, v)))
                }
            }
            return noErr
        }
        e.attach(n)
        e.connect(n, to: e.mainMixerNode, format: mono)
        e.mainMixerNode.outputVolume = 0.8
        engine = e
        node = n
    }
}
