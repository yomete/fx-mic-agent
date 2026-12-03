import AVFoundation
import FXMicCore

/// The marker pack's tones (packs/marker-pack), the same defaults as the Mac app's Settings.
let markerTargets = [
    ToneTarget(name: "press", freqs: [17000, 18500]),
    ToneTarget(name: "release", freqs: [14000, 15000]),
    ToneTarget(name: "cancel", freqs: [12000, 13000]),
    ToneTarget(name: "tap", freqs: [15500, 16500]),
]

enum PipelineEvent {
    case marker(name: String, levelDb: Float, snrDb: Float)
    case level(Float)
    case started
    case canceled
    case finished(UtteranceResult, speechSeconds: Double)
}

/// Turns 10 ms hops into handle gestures and utterances. Used only on the capture queue.
/// Press opens a message, release finishes it, a shake (the cancel marker) discards it. The handle alone decides
/// where a message starts and ends, as on the Mac.
final class HandlePipeline {
    var transcriber: LiveTranscriber?
    private let sampleRate: Double
    private let hopSeconds: Double
    private let chirps: ChirpDetector
    private let emit: (PipelineEvent) -> Void
    private var preroll: [[Float]] = []
    private var open = false
    private var speechFrames = 0
    private var lastLevelAt = Date.distantPast

    init(sampleRate: Double, hopSeconds: Double, emit: @escaping (PipelineEvent) -> Void) {
        self.sampleRate = sampleRate
        self.hopSeconds = hopSeconds
        self.emit = emit
        chirps = ChirpDetector(targets: markerTargets, sampleRate: sampleRate, hopSeconds: hopSeconds)
    }

    func process(_ frame: [Float]) {
        preroll.append(frame)
        if preroll.count > 20 { preroll.removeFirst() }
        let rms = Levels.rmsDb(frame)

        for event in chirps.process(frame) {
            guard case .onset(let name, let level, let snr) = event else { continue }
            emit(.marker(name: name, levelDb: level, snrDb: snr))
            if name == "press", !open {
                open = true
                speechFrames = 0
                transcriber?.startUtterance()
                for f in preroll.dropLast() { transcriber?.feed(f, sampleRate: sampleRate) }
                emit(.started)
            } else if name == "cancel", open {
                open = false
                transcriber?.dropLanes()
                emit(.canceled)
            } else if name == "release", open {
                open = false
                finish()
            }
        }

        if open {
            transcriber?.feed(frame, sampleRate: sampleRate)
            if !chirps.toneActive, rms > -50 { speechFrames += 1 }
        }
        if Date().timeIntervalSince(lastLevelAt) > 0.05 {
            lastLevelAt = Date()
            emit(.level(rms))
        }
    }

    /// The audio stopped under an open message (unplug, interruption, background): discard it.
    func abort() {
        guard open else { return }
        open = false
        transcriber?.dropLanes()
    }

    private func finish() {
        let seconds = Double(speechFrames) * hopSeconds
        guard let t = transcriber else {
            emit(.finished(UtteranceResult(text: "", locale: "", confidence: 0, alternatives: []), speechSeconds: seconds))
            return
        }
        let emit = self.emit
        Task.detached {
            let result = await t.finishUtterance()
            emit(.finished(result, speechSeconds: seconds))
        }
    }
}

/// Delivers mono 10 ms hops from the active iOS input on a serial queue.
final class PhoneCapture {
    private let engine = AVAudioEngine()
    let queue = DispatchQueue(label: "fxmic.phone.capture")
    private(set) var sampleRate: Double = 0
    private(set) var hop = 480
    private var pending: [Float] = []
    /// Receives each hop on `queue`. Set it on `queue`.
    var onHop: (([Float]) -> Void)?

    /// Starts after the audio session is active. Returns the hardware sample rate.
    func start() throws {
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw PhoneAudioError.noInput }
        sampleRate = format.sampleRate
        hop = max(1, Int((format.sampleRate * 0.010).rounded()))
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in self?.ingest(buffer) }
        engine.prepare()
        try engine.start()
    }

    func stop() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
    }

    private func ingest(_ buffer: AVAudioPCMBuffer) {
        let frames = Int(buffer.frameLength)
        guard frames > 0, let data = buffer.floatChannelData else { return }
        let channels = Int(buffer.format.channelCount)
        var mono = [Float](repeating: 0, count: frames)
        let scale = 1 / Float(channels)
        for c in 0..<channels {
            let src = data[c]
            for i in 0..<frames { mono[i] += src[i] * scale }
        }
        queue.async { [self] in
            pending.append(contentsOf: mono)
            while pending.count >= hop {
                let chunk = Array(pending[0..<hop])
                pending.removeFirst(hop)
                onHop?(chunk)
            }
        }
    }
}

/// Plays a WAV file through the pipeline in real time instead of the input, for tests without the mic.
/// Enabled with the launch argument `-FXMicReplay <path>`.
final class ReplaySource {
    let queue = DispatchQueue(label: "fxmic.phone.replay")
    let sampleRate: Double
    let hop: Int
    private let samples: [Float]
    private var timer: DispatchSourceTimer?

    init(url: URL) throws {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(file.length)) else {
            throw PhoneAudioError.noInput
        }
        try file.read(into: buffer)
        samples = Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
        sampleRate = format.sampleRate
        hop = Int((sampleRate * 0.010).rounded())
    }

    func start(onHop: @escaping ([Float]) -> Void, onEnd: @escaping () -> Void) {
        var position = 0
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now(), repeating: .milliseconds(10))
        t.setEventHandler { [weak self] in
            guard let self else { return }
            guard position + self.hop <= self.samples.count else { self.stop(); onEnd(); return }
            onHop(Array(self.samples[position..<position + self.hop]))
            position += self.hop
        }
        timer = t
        t.resume()
    }

    func stop() {
        timer?.cancel()
        timer = nil
    }
}

enum PhoneAudioError: Error, CustomStringConvertible {
    case noInput
    var description: String { "No audio input is available" }
}
