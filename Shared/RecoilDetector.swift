import Foundation

/// Finds short, sharp acceleration spikes at the wrist — the kick of a gas
/// blowback rifle firing. Running, crawling and arm swings are slow by
/// comparison and are filtered out by the high-pass step.
///
/// Feed raw accelerometer samples (in g, gravity included) in time order.
/// Works at 800 Hz (Apple Watch Series 8 / Ultra and newer) and at 100 Hz
/// (older watches, less reliable).
public final class RecoilDetector {

    public struct Config {
        public var threshold: Double       // g above the slow motion level
        public var release: Double         // spike ends below threshold * release
        public var refractory: Double      // s, minimum time between two shots
        public var tau: Double             // s, high-pass time constant
        public var windowLength: Double    // s, motion-intensity window

        public init(threshold: Double, release: Double = 0.5, refractory: Double = 0.035,
                    tau: Double, windowLength: Double = 0.1) {
            self.threshold = threshold
            self.release = release
            self.refractory = refractory
            self.tau = tau
            self.windowLength = windowLength
        }

        /// sensitivity: 0 = low, 1 = normal, 2 = high
        public static func forRate(_ hz: Double, sensitivity: Int = 1) -> Config {
            let scale: Double = sensitivity == 0 ? 1.35 : (sensitivity == 2 ? 0.75 : 1.0)
            if hz >= 400 {
                return Config(threshold: 3.0 * scale, tau: 0.012)
            } else {
                return Config(threshold: 1.8 * scale, refractory: 0.05, tau: 0.03)
            }
        }
    }

    public var config: Config
    /// (time, peak g)
    public var onRecoil: ((Double, Double) -> Void)?
    /// (window start time, RMS of high-passed magnitude in g, RMS of body movement in g)
    public var onWindow: ((Double, Double, Double) -> Void)?
    /// (1.14.0) (window start time, RMS of body movement, the mean movement along the watch's x, y, z) – for the
    /// fishing detector. Along the axes, because turning a reel in a level circle does not change the total at all.
    public var onBody: ((Double, Double, Double, Double, Double) -> Void)?

    private var slow: Double?
    private var lastT: Double?
    private var inSpike = false
    private var peakG = 0.0
    private var peakT = 0.0
    private var lastShotT = -Double.infinity
    private var winStart: Double?
    private var winSumSq = 0.0
    private var winCount = 0
    private var body: Double?          // slow level (gravity + posture), for body movement
    private var winActSq = 0.0
    private var axisSlow: (Double, Double, Double)?
    private var winAxis = (0.0, 0.0, 0.0)
    private var winVecSq = 0.0

    public private(set) var shots = 0

    public init(config: Config) {
        self.config = config
    }

    public func process(t: Double, x: Double, y: Double, z: Double) {
        let m = (x * x + y * y + z * z).squareRoot()
        guard let s = slow, let lt = lastT else {
            slow = m
            body = m
            lastT = t
            winStart = t
            return
        }
        let dt = t - lt
        lastT = t
        if dt <= 0 { return }
        let a = dt / (config.tau + dt)
        let newSlow = s + a * (m - s)
        slow = newSlow
        let hp = abs(m - newSlow)
        // body movement: steps, running, diving down – the change from a 0.6 s average
        let b0 = body ?? m
        let newBody = b0 + dt / (0.6 + dt) * (m - b0)
        body = newBody
        let act = m - newBody

        // spike detection
        if hp >= config.threshold {
            if !inSpike {
                inSpike = true
                peakG = hp
                peakT = t
            } else if hp > peakG {
                peakG = hp
                peakT = t
            }
        } else if inSpike && hp < config.threshold * config.release {
            inSpike = false
            if peakT - lastShotT >= config.refractory {
                lastShotT = peakT
                shots += 1
                onRecoil?(peakT, peakG)
            }
        }

        // motion intensity windows
        if let ws = winStart {
            if t - ws >= config.windowLength {
                let rms = winCount > 0 ? (winSumSq / Double(winCount)).squareRoot() : 0
                let actRms = winCount > 0 ? (winActSq / Double(winCount)).squareRoot() : 0
                onWindow?(ws, rms, actRms)
                let k = winCount > 0 ? 1 / Double(winCount) : 0
                // (1.15.1) the movement in every direction (a swing that only turns the wrist changes the total very little)
                onBody?(ws, (winVecSq * k).squareRoot(), winAxis.0 * k, winAxis.1 * k, winAxis.2 * k)
                winAxis = (0, 0, 0)
                winVecSq = 0
                // keep windows on a fixed grid even after gaps
                let steps = ((t - ws) / config.windowLength).rounded(.down)
                winStart = ws + steps * config.windowLength
                winSumSq = 0
                winActSq = 0
                winCount = 0
            }
        }
        winSumSq += hp * hp
        winActSq += act * act
        // each axis without its slow part (gravity, posture)
        let a0 = axisSlow ?? (x, y, z)
        let ka = dt / (0.6 + dt)
        let a1 = (a0.0 + ka * (x - a0.0), a0.1 + ka * (y - a0.1), a0.2 + ka * (z - a0.2))
        axisSlow = a1
        let dx = x - a1.0, dy = y - a1.1, dz = z - a1.2
        winAxis.0 += dx; winAxis.1 += dy; winAxis.2 += dz
        winVecSq += dx * dx + dy * dy + dz * dz
        winCount += 1
    }
}
