import AVFoundation
import FXMicCore
import Observation
import Speech
import UIKit

struct GestureEntry: Identifiable {
    let id = UUID()
    let time: Date
    let label: String
    let detail: String
}

struct InputPort: Identifiable, Hashable {
    let id: String      // AVAudioSessionPortDescription.uid
    let name: String
    let type: String
}

/// Owns the audio session, the capture, and the transcriber, and holds everything the screen shows.
/// Foreground only: leaving the app, an interruption, or an unplugged input disarms it.
@MainActor @Observable
final class PhoneController {
    enum Phase: String { case idle = "Not armed", starting = "Starting…", armed = "Armed", listening = "Listening", finishing = "Finishing…" }

    var phase: Phase = .idle
    var message = ""
    // Input
    var inputs: [InputPort] = []
    var selectedInputID: String?
    var routeName = "None"
    var routeType = ""
    var routeIsBuiltIn = false
    var sampleRate: Double = 0
    var channels = 0
    var levelDb: Float = -100
    // Gestures
    var gestures: [GestureEntry] = []
    var counts: [String: Int] = [:]
    // Speech
    var locales: [String] = []
    var localeID = "en-US"
    var speechAvailable = true
    var modelStatus = "Loads when you arm"
    var liveText = ""
    var transcript = ""
    var transcriptNote = ""

    private let session = AVAudioSession.sharedInstance()
    private var capture: PhoneCapture?
    private var replay: ReplaySource?
    private var pipeline: HandlePipeline?
    private var pipelineQueue: DispatchQueue?
    private var transcriber: LiveTranscriber?
    private var transcriberLocale = ""
    private var observers: [NSObjectProtocol] = []
    private var startedAt = Date.distantPast
    private let replayPath = UserDefaults.standard.string(forKey: "FXMicReplay")

    init() {
        try? session.setCategory(.record, mode: .measurement)
        refreshRoute()
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
                let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt).flatMap(AVAudioSession.RouteChangeReason.init)
                MainActor.assumeIsolated { self?.routeChanged(reason) }
            },
            center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
                let type = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init)
                guard type == .began else { return }
                MainActor.assumeIsolated { self?.disarm("Stopped: audio interrupted by a call, Siri, or another app") }
            },
            center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.disarm("Stopped: iOS reset its audio services") }
            },
            center.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.capture != nil, Date().timeIntervalSince(self.startedAt) > 1 else { return }
                    self.disarm("Stopped: the audio route changed. Arm again.")
                }
            },
        ]
        Task {
            await loadLocales()
            if replayPath != nil { await arm() }   // test hook: replay starts by itself
        }
    }

    // MARK: speech

    private func loadLocales() async {
        speechAvailable = SpeechTranscriber.isAvailable
        guard speechAvailable else { modelStatus = "On-device transcription is not available on this iPhone"; return }
        let supported = await SpeechTranscriber.supportedLocales.map { $0.identifier(.bcp47) }
        locales = supported.sorted()
        if let current = await SpeechTranscriber.supportedLocale(equivalentTo: Locale.current) {
            localeID = current.identifier(.bcp47)
        } else if !supported.contains(localeID), let first = locales.first {
            localeID = first
        }
    }

    private func prepareTranscriber() async {
        guard speechAvailable else { return }
        if transcriber != nil, transcriberLocale == localeID { return }
        let id = localeID
        modelStatus = "Preparing the \(id) model (downloads once, needs network)…"
        do {
            let t = try await LiveTranscriber(locales: [id]) { @Sendable [weak self] update in
                Task { @MainActor in self?.transcriberUpdate(update) }
            }
            transcriber = t
            transcriberLocale = id
            modelStatus = "Ready: \(id), on-device"
            pipelineQueue?.async { [pipeline] in pipeline?.transcriber = t }
        } catch {
            modelStatus = "Speech model failed: \(error)"
        }
    }

    private func transcriberUpdate(_ update: TranscriptUpdate) {
        if update.text.hasPrefix("[") {
            if update.text.contains("installing") { modelStatus = "Downloading the \(update.locale) model…" }
            return
        }
        if phase == .listening { liveText = update.text }
    }

    // MARK: arm / disarm

    func toggle() {
        if phase == .idle { Task { await arm() } } else { disarm("Disarmed") }
    }

    func arm() async {
        guard phase == .idle else { return }
        phase = .starting
        message = ""
        // Load the speech model first, so the first squeeze is never transcribed by a missing model. A model that
        // fails still arms: marker detection is worth testing on its own.
        await prepareTranscriber()
        guard phase == .starting else { return }   // left the foreground while the model loaded
        if let replayPath {
            startReplay(URL(fileURLWithPath: replayPath))
            return
        }
        guard await AVAudioApplication.requestRecordPermission() else {
            phase = .idle
            message = "Microphone access is off. Turn it on in Settings > Privacy & Security > Microphone > FXMic."
            return
        }
        do {
            try session.setCategory(.record, mode: .measurement)
            try? session.setPreferredSampleRate(48000)
            try session.setActive(true)
            applyPreferredInput()
            refreshRoute()
            let cap = PhoneCapture()
            startedAt = Date()
            try cap.start()
            capture = cap
            pipelineQueue = cap.queue
            sampleRate = cap.sampleRate
            let p = makePipeline(sampleRate: cap.sampleRate, hop: cap.hop)
            cap.queue.async { cap.onHop = p.process }
        } catch {
            capture?.stop()
            capture = nil
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            phase = .idle
            message = "Could not start the input: \(error)"
            return
        }
        UIApplication.shared.isIdleTimerDisabled = true
        phase = .armed
    }

    func disarm(_ reason: String) {
        guard phase != .idle else { return }
        if let pipeline, let queue = pipelineQueue { queue.sync { pipeline.abort() } }
        capture?.stop()
        capture = nil
        replay?.stop()
        replay = nil
        pipeline = nil
        pipelineQueue = nil
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
        UIApplication.shared.isIdleTimerDisabled = false
        if phase == .listening { liveText = "" }
        phase = .idle
        levelDb = -100
        message = reason
        refreshRoute()
    }

    private func makePipeline(sampleRate: Double, hop: Int) -> HandlePipeline {
        let p = HandlePipeline(sampleRate: sampleRate, hopSeconds: Double(hop) / sampleRate) { @Sendable [weak self] event in
            Task { @MainActor in self?.handle(event) }
        }
        p.transcriber = transcriber
        pipeline = p
        return p
    }

    private func startReplay(_ url: URL) {
        do {
            let source = try ReplaySource(url: url)
            replay = source
            pipelineQueue = source.queue
            routeName = "Replay: \(url.lastPathComponent)"
            routeType = "file"
            routeIsBuiltIn = false
            sampleRate = source.sampleRate
            channels = 1
            let p = makePipeline(sampleRate: source.sampleRate, hop: source.hop)
            phase = .armed
            source.start(onHop: p.process,
                         onEnd: { Task { @MainActor [weak self] in self?.message = "Replay finished" } })
        } catch {
            phase = .idle
            message = "Replay failed: \(error)"
        }
    }

    // MARK: pipeline events (main)

    private func handle(_ event: PipelineEvent) {
        switch event {
        case .level(let db):
            levelDb = db
        case .marker(let name, let level, let snr):
            let label = ["press": "Squeeze", "release": "Release", "cancel": "Shake", "tap": "Play button"][name] ?? name
            counts[name, default: 0] += 1
            gestures.insert(GestureEntry(time: Date(), label: label, detail: String(format: "%.0f dBFS, SNR %.0f dB", level, snr)), at: 0)
            if gestures.count > 30 { gestures.removeLast() }
        case .started:
            guard phase == .armed else { return }
            phase = .listening
            liveText = ""
            if transcriber == nil { transcriptNote = "The speech model is not ready yet; this message will be empty." }
        case .canceled:
            guard phase == .listening else { return }
            phase = .armed
            liveText = ""
            transcriptNote = "Canceled by a shake. Nothing kept."
        case .finished(let result, let speechSeconds):
            if phase == .listening { phase = capture != nil || replay != nil ? .armed : .idle }
            liveText = ""
            let text = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty {
                transcriptNote = String(format: "Nothing transcribed (%.1f s of speech heard).", speechSeconds)
            } else {
                transcript = text
                transcriptNote = String(format: "%.1f s of speech, confidence %.2f", speechSeconds, result.confidence)
            }
        }
    }

    // MARK: input route

    func selectInput(_ id: String?) {
        selectedInputID = id
        if phase != .idle {
            disarm("Switching input…")
            Task { await arm() }
        } else {
            applyPreferredInput()
            refreshRoute()
        }
    }

    /// The chosen input, or else the first external one. Never silently prefers the iPhone's own mic.
    private func applyPreferredInput() {
        let available = session.availableInputs ?? []
        let chosen = available.first { $0.uid == selectedInputID }
            ?? available.first { $0.portType != .builtInMic }
        if let chosen { try? session.setPreferredInput(chosen) }
    }

    private func routeChanged(_ reason: AVAudioSession.RouteChangeReason?) {
        if reason == .oldDeviceUnavailable, phase != .idle, replay == nil {
            disarm("Stopped: the input was unplugged")
            return
        }
        refreshRoute()
    }

    func refreshRoute() {
        guard replay == nil else { return }
        inputs = (session.availableInputs ?? []).map { InputPort(id: $0.uid, name: $0.portName, type: Self.describe($0.portType)) }
        if let input = session.currentRoute.inputs.first {
            routeName = input.portName
            routeType = Self.describe(input.portType)
            routeIsBuiltIn = input.portType == .builtInMic
            channels = input.channels?.count ?? 0
        } else {
            routeName = "None"
            routeType = ""
            routeIsBuiltIn = false
            channels = 0
        }
        if capture == nil { sampleRate = session.sampleRate }
    }

    private static func describe(_ type: AVAudioSession.Port) -> String {
        switch type {
        case .builtInMic: return "iPhone microphone"
        case .usbAudio: return "USB audio"
        case .headsetMic: return "Headset mic"
        case .lineIn: return "Line in"
        case .bluetoothHFP: return "Bluetooth"
        default: return type.rawValue
        }
    }

    func clearGestures() {
        gestures = []
        counts = [:]
    }
}
