import Foundation
import AVFoundation

/// (1.19.0) Listens for shots with the watch's microphone. Nothing is recorded or saved:
/// the samples are only scanned for the sharp start of a loud sound, and its time and
/// loudness are passed on.
///
/// watchOS keeps the microphone running in the background once it was started with the
/// app on screen (the workout keeps the app alive). After an interruption (Siri, a call)
/// it can only start again when the app is on screen – `resumeIfNeeded()` does that.
final class ShotMic {
    /// (time unix s, level dBFS) – on the audio thread
    var onSound: ((Double, Double) -> Void)?
    private(set) var running = false
    private(set) var failed: String?

    private let engine = AVAudioEngine()
    /// (1.20.5) the audio session is switched on and off here, never on the main thread
    /// (setActive can take a moment and froze the screen – Xcode warned about it)
    private let audioQueue = DispatchQueue(label: "avm.shotmic", qos: .userInitiated)
    private let detector = SoundOnsetDetector()
    private var wanted = false
    private var observers: [NSObjectProtocol] = []

    init() {
        detector.onOnset = { [weak self] t, db in self?.onSound?(t, db) }
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
            guard let self, let raw = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            if type == .began { self.running = false } else { self.resumeIfNeeded() }
        })
    }

    deinit { for o in observers { NotificationCenter.default.removeObserver(o) } }

    static var permission: AVAudioApplication.recordPermission { AVAudioApplication.shared.recordPermission }

    static func askPermission(_ done: @escaping (Bool) -> Void) {
        AVAudioApplication.requestRecordPermission { ok in DispatchQueue.main.async { done(ok) } }
    }

    /// Call with the app on screen (when a game starts). Returns at once; the microphone starts a moment later.
    /// `done` (main thread): did it start, and why not.
    func start(done: ((Bool, String?) -> Void)? = nil) {
        wanted = true
        guard !running else { done?(true, nil); return }
        audioQueue.async {
            self.startNow()
            let ok = self.running, why = self.failed
            DispatchQueue.main.async { done?(ok, why) }
        }
    }

    private func startNow() {
        guard wanted, !running else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            // .measurement: no automatic gain, so a shot's loudness means the same every time
            try session.setCategory(.record, mode: .measurement, options: [])
            try session.setActive(true)
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else { failed = "No microphone"; return }
            input.removeTap(onBus: 0)
            let sr = format.sampleRate
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, when in
                guard let self, let ch = buffer.floatChannelData?[0] else { return }
                let n = Int(buffer.frameLength)
                // the buffer's own clock → unix time
                let nowHost = AVAudioTime.seconds(forHostTime: mach_absolute_time())
                let age = when.isHostTimeValid ? nowHost - AVAudioTime.seconds(forHostTime: when.hostTime) : Double(n) / sr
                let t0 = Date().timeIntervalSince1970 - age
                self.detector.process(UnsafeBufferPointer(start: ch, count: n), sampleRate: sr, t0: t0)
            }
            engine.prepare()
            try engine.start()
            running = true
            failed = nil
        } catch {
            failed = error.localizedDescription
            running = false
        }
    }

    /// The app came back on screen: start again if an interruption stopped the microphone.
    func resumeIfNeeded() {
        guard wanted, !running || !engine.isRunning else { return }
        running = false
        start()
    }

    func stop() {
        wanted = false
        audioQueue.async {
            self.engine.inputNode.removeTap(onBus: 0)
            self.engine.stop()
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            self.running = false
        }
    }
}
