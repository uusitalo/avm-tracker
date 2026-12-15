import Foundation

/// (1.36.3) Turns a sensor's own time stamps into clock time.
///
/// The wrist sensor and the barometer stamp their readings with a clock of their own. Before, the watch worked out
/// the gap between that clock and the real clock once, when the app opened, and trusted it for good. On real watches
/// the gap had gone wrong by the time a game started: wrist shots and motion were written two hours too early, and
/// altitude 26 years off (that sensor counts from another year altogether).
///
/// Now the gap is measured from the readings themselves, all through the game: a reading cannot arrive before it was
/// taken, so the reading that arrived with the least delay shows the gap. If the sensor's clock falls behind (it can
/// stop while the watch sleeps), every reading starts to look late; when that lasts a few seconds the gap is set anew.
/// It does not matter where the sensor's clock counts from.
public struct SensorClock {

    public enum Change: Equatable {
        case none
        case first              // the gap was measured for the first time
        case moved(Double)      // the gap was set anew; by this many seconds (+ the sensor's clock fell behind)
    }

    /// Seconds to add to a sensor stamp to get Unix time. Nil until the first reading.
    public private(set) var offset: Double?
    /// How long every reading must look late before the gap is set anew, and by how much.
    public var window = 3.0
    public var jump = 0.5

    private var windowStart: Double?
    private var windowMin = Double.infinity

    public init() {}

    /// A reading stamped `ts` by the sensor arrived at clock time `now` (Unix seconds).
    @discardableResult
    public mutating func note(ts: Double, now: Double) -> Change {
        let d = now - ts
        guard let o = offset else {
            offset = d
            return .first
        }
        if d < o {
            // arrived with less delay than any before: closer to the truth
            offset = d
            windowStart = nil
            windowMin = .infinity
            return o - d > jump ? .moved(d - o) : .none
        }
        guard let ws = windowStart else {
            windowStart = now
            windowMin = d
            return .none
        }
        windowMin = min(windowMin, d)
        if now - ws >= window {
            let m = windowMin
            windowStart = nil
            windowMin = .infinity
            // even the quickest reading of these seconds was late: the sensor's clock is behind, not the delivery
            if m - o > jump {
                offset = m
                return .moved(m - o)
            }
        }
        return .none
    }

    /// The clock time of a sensor stamp.
    public func unix(_ ts: Double) -> Double { ts + (offset ?? 0) }
}
