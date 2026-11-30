import AppKit
import ScreenCaptureKit
import CoreMedia

/// Listens to what the Mac is playing (system audio via ScreenCaptureKit; needs Screen Recording
/// permission) and reports loudness plus simple bass-beat onsets. Audio is analysed in memory
/// only; nothing is recorded or stored.
final class MusicListener: NSObject, SCStreamOutput, SCStreamDelegate {
    /// Called on the main thread: (beat strength 0…1).
    var onBeat: ((CGFloat) -> Void)?
    /// Called on the main thread ~30×/s with the smoothed loudness (RMS, 0…1).
    var onLevel: ((CGFloat) -> Void)?
    private(set) var running = false
    var debugFormat: String?
    var debugPeak: Float = 0
    var debugBuffers = 0

    private var stream: SCStream?
    private let queue = DispatchQueue(label: "catpet.music")

    // analysis state (audio queue only)
    private var lp: Float = 0, chunkE: Float = 0, chunkSq: Float = 0, chunkN = 0
    private var avgE: Float = 0, prevE: Float = 0, level: Float = 0
    private var clock: Double = 0, lastBeat: Double = -9, lastLevelPost: Double = 0

    func start(_ done: @escaping (Error?) -> Void) {
        guard !running else { done(nil); return }
        SCShareableContent.getExcludingDesktopWindows(false, onScreenWindowsOnly: true) { [weak self] content, error in
            DispatchQueue.main.async {
                guard let self else { return }
                guard let display = content?.displays.first else { done(error ?? NSError(domain: "CatPet", code: 1)); return }
                let filter = SCContentFilter(display: display, excludingApplications: [], exceptingWindows: [])
                let cfg = SCStreamConfiguration()
                cfg.capturesAudio = true
                cfg.excludesCurrentProcessAudio = true      // don't dance to our own purr
                cfg.sampleRate = 48_000
                cfg.channelCount = 1
                cfg.width = 2; cfg.height = 2               // video is required but unused: keep it tiny
                cfg.minimumFrameInterval = CMTime(value: 1, timescale: 1)
                let s = SCStream(filter: filter, configuration: cfg, delegate: self)
                do {
                    try s.addStreamOutput(self, type: .audio, sampleHandlerQueue: self.queue)
                    try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: self.queue)
                } catch { done(error); return }
                s.startCapture { err in
                    DispatchQueue.main.async {
                        if err == nil { self.stream = s; self.running = true }
                        done(err)
                    }
                }
            }
        }
    }

    func stop() {
        stream?.stopCapture { _ in }
        stream = nil
        running = false
        onLevel?(0)
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async { self.running = false; self.stream = nil; self.onLevel?(0) }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sb: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, sb.isValid else { return }
        let rate = Double(sb.formatDescription?.audioStreamBasicDescription?.mSampleRate ?? 48_000)
        if debugFormat == nil, let asbd = sb.formatDescription?.audioStreamBasicDescription {
            debugFormat = "rate=\(asbd.mSampleRate) ch=\(asbd.mChannelsPerFrame) bits=\(asbd.mBitsPerChannel) flags=\(asbd.mFormatFlags) bpf=\(asbd.mBytesPerFrame) frames=\(sb.numSamples)"
        }
        try? sb.withAudioBufferList { abl, _ in
            guard let buf = UnsafeMutableAudioBufferListPointer(abl.unsafeMutablePointer).first,
                  let data = buf.mData else { return }
            let n = Int(buf.mDataByteSize) / MemoryLayout<Float>.size
            let f = data.assumingMemoryBound(to: Float.self)
            var mx: Float = 0; for i in 0..<n { mx = max(mx, abs(f[i])) }
            debugPeak = max(debugPeak, mx); debugBuffers += 1
            process(data.assumingMemoryBound(to: Float.self), n, rate)
        }
    }

    /// Bass-energy onset detector in ~10 ms chunks.
    func process(_ x: UnsafePointer<Float>, _ n: Int, _ rate: Double) {
        let a = Float(1 - exp(-2 * Double.pi * 150 / rate))     // ~150 Hz low-pass for the kick
        let chunk = max(64, Int(rate / 100))
        for i in 0..<n {
            let s = x[i]
            lp += a * (s - lp)
            chunkE += lp * lp
            chunkSq += s * s
            chunkN += 1
            guard chunkN >= chunk else { continue }
            let dt = Double(chunkN) / rate
            clock += dt
            let e = chunkE / Float(chunkN)
            let rms = sqrt(chunkSq / Float(chunkN))
            chunkE = 0; chunkSq = 0; chunkN = 0

            level += (rms - level) * Float(1 - exp(-dt / 0.3))
            if avgE == 0 { avgE = e }
            let isBeat = e > avgE * 1.45 && e > prevE && e > 2e-5 && clock - lastBeat > 0.28
            avgE += (e - avgE) * Float(1 - exp(-dt / 1.0))
            prevE = e
            if isBeat {
                lastBeat = clock
                let strength = CGFloat(min(1, (e / max(avgE, 1e-9) - 1) / 2))
                DispatchQueue.main.async { [weak self] in self?.onBeat?(max(0.3, strength)) }
            }
            if clock - lastLevelPost > 1.0 / 30 {
                lastLevelPost = clock
                let l = CGFloat(level)
                DispatchQueue.main.async { [weak self] in self?.onLevel?(l) }
            }
        }
    }
}
