import XCTest

// (1.32.0) Tests for the shared logic the watch and the iPhone both rely on: shot (recoil) detection, the log format
// and its parser, the log writer and the GPS smoothing. The Shared folder is compiled straight into this test bundle,
// so no app has to start. Run them in Xcode with ⌘U (scheme AVMTracker) or:
//   xcodebuild test -project AVMTracker.xcodeproj -scheme AVMTracker -destination 'platform=iOS Simulator,name=iPhone 18 Pro'

final class RecoilDetectorTests: XCTestCase {

    /// Feeds `seconds` of 800 Hz samples; `extra(t)` is added to the 1 g of gravity on the z axis.
    private func run(_ seconds: Double, hz: Double = 800, sensitivity: Int = 1,
                     extra: (Double) -> Double) -> [Double] {
        let det = RecoilDetector(config: .forRate(hz, sensitivity: sensitivity))
        var shots: [Double] = []
        det.onRecoil = { t, _ in shots.append(t) }
        let n = Int(seconds * hz)
        for i in 0..<n {
            let t = 1000 + Double(i) / hz
            det.process(t: t, x: 0, y: 0, z: 1 + extra(t))
        }
        return shots
    }

    /// A short, sharp kick (a few samples, ~2 ms) of the given size at time `at`.
    private func kick(_ t: Double, at: Double, g: Double) -> Double {
        let d = t - at
        return d >= 0 && d < 0.002 ? g : 0
    }

    func testStillWristGivesNoShots() {
        XCTAssertEqual(run(3) { _ in 0 }.count, 0)
    }

    func testOneSharpKickIsOneShot() {
        let shots = run(2) { self.kick($0, at: 1001, g: 6) }
        XCTAssertEqual(shots.count, 1)
        XCTAssertEqual(shots.first ?? 0, 1001, accuracy: 0.01)
    }

    func testSmallKickIsIgnored() {
        XCTAssertEqual(run(2) { self.kick($0, at: 1001, g: 1.5) }.count, 0)
    }

    func testRunningArmSwingIsNotAShot() {
        // 2.5 steps a second with a strong 1.2 g swing: slow next to the kick of a gas blowback rifle
        XCTAssertEqual(run(5) { 1.2 * sin(2 * .pi * 2.5 * $0) }.count, 0)
    }

    func testTwoKicksCloserThanTheRefractoryCountOnce() {
        let shots = run(2) { self.kick($0, at: 1001, g: 6) + self.kick($0, at: 1001.02, g: 6) }
        XCTAssertEqual(shots.count, 1)
    }

    func testRapidFireCountsEveryShot() {
        // 10 shots at 15 per second (fast full auto)
        let times = (0..<10).map { 1000.5 + Double($0) / 15 }
        let shots = run(2) { t in times.reduce(0) { $0 + self.kick(t, at: $1, g: 6) } }
        XCTAssertEqual(shots.count, 10)
    }

    func testLowSensitivityNeedsABiggerKick() {
        // 3.5 g passes at normal (threshold 3.0) but not at low (3.0 × 1.35)
        XCTAssertEqual(run(2, sensitivity: 1) { self.kick($0, at: 1001, g: 3.5) }.count, 1)
        XCTAssertEqual(run(2, sensitivity: 0) { self.kick($0, at: 1001, g: 3.5) }.count, 0)
    }
}

final class LogFormatTests: XCTestCase {

    func testNumbersDropTrailingZeros() {
        XCTAssertEqual(JSONLine.number(142.0, 2), "142")
        XCTAssertEqual(JSONLine.number(1.5, 2), "1.5")
        XCTAssertEqual(JSONLine.number(-0.0001, 2), "0")
    }

    func testEscapingKeepsTheLineValidJSON() throws {
        let name = "Kuulaportti \"night\" game\nround 2 \\ ok"
        let text = JSONLine("name", t: 1).str("name", name).text
        let obj = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any]
        XCTAssertEqual(obj?["name"] as? String, name)
    }

    func testNonFiniteNumbersAreLeftOut() {
        XCTAssertFalse(JSONLine("x", t: 1).num("v", .nan).text.contains("\"v\""))
        XCTAssertFalse(JSONLine("x", t: .infinity).text.contains("\"t\""))
    }

    func testWrittenSessionParsesBack() throws {
        var h = SessionHeader(id: "TEST", activity: "airsoft", name: "Test game", start: 1000)
        h.maxHR = 190
        let lines = [
            h.line.text,
            JSONLine("hr", t: 1010).num("bpm", 120).text,
            JSONLine("mark", t: 1020).str("type", "kill").str("by", "button").text,
            JSONLine("rec", t: 1030).num("g", 5.2).text,
            "this line is broken",
            JSONLine("end", t: 1100).text,
        ]
        let s = try Session.parse(text: lines.joined(separator: "\n"))
        XCTAssertEqual(s.header.name, "Test game")
        XCTAssertEqual(s.heartRate.map(\.bpm), [120])
        XCTAssertEqual(s.markers.map(\.type), ["kill"])
        XCTAssertEqual(s.recoils.count, 1)
        XCTAssertEqual(s.duration, 100, accuracy: 0.001)
        XCTAssertEqual(s.badLines, 1)
    }

    func testCutShortLogEndsAtItsLastTimestamp() throws {
        let h = SessionHeader(id: "CUT", activity: "airsoft", name: "Cut", start: 1000)
        let text = [h.line.text, JSONLine("hr", t: 1500).num("bpm", 100).text].joined(separator: "\n")
        XCTAssertEqual(try Session.parse(text: text).duration, 500, accuracy: 0.001)
    }
}

final class LogWriterTests: XCTestCase {

    func testWritesEveryLineAndReportsNoFailure() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("avm-\(UUID().uuidString).avmlog")
        defer { try? FileManager.default.removeItem(at: url) }
        let w = try LogWriter(url: url)
        for i in 0..<1000 { w.write(JSONLine("hr", t: Double(i)).num("bpm", 100)) }
        w.flush()
        XCTAssertFalse(w.isFailing)
        w.close()
        let text = try String(contentsOf: url, encoding: .utf8)
        XCTAssertEqual(text.split(separator: "\n").count, 1000)
    }

    func testAppendsToAnExistingLog() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("avm-\(UUID().uuidString).avmlog")
        defer { try? FileManager.default.removeItem(at: url) }
        let a = try LogWriter(url: url); a.write(JSONLine("a")); a.close()
        let b = try LogWriter(url: url); b.write(JSONLine("b")); b.close()
        let text = try String(contentsOf: url, encoding: .utf8)
        XCTAssertEqual(text, "{\"k\":\"a\"}\n{\"k\":\"b\"}\n")
    }
}

final class RouteSmootherTests: XCTestCase {

    func testOutlierIsDroppedAndTimesAreKept() {
        // walking north at 1.5 m/s, one fix a second, with one fix thrown 300 m east
        var pts: [LocSample] = []
        for i in 0..<30 {
            let lat = 60.45 + Double(i) * 1.5 / 111_000
            let lon = i == 15 ? 22.25 + 300 / 55_000 : 22.25
            pts.append(LocSample(t: Double(i), lat: lat, lon: lon, alt: nil, ha: 5, va: nil, spd: nil, sa: nil, crs: nil, ca: nil))
        }
        let out = RouteSmoother.smooth(pts)
        XCTAssertFalse(out.isEmpty)
        // no smoothed point strays far east of the walked line
        XCTAssertLessThan(out.map(\.lon).max() ?? 0, 22.25 + 30 / 55_000)
        // timestamps stay in order
        XCTAssertEqual(out.map(\.t), out.map(\.t).sorted())
    }
}

final class LogMergeTests: XCTestCase {

    private func data(_ lines: [String]) -> Data { Data((lines.joined(separator: "\n") + "\n").utf8) }

    func testSameGameSentAgainKeepsTheIPhonesCopy() {
        let watch = data(["{\"k\":\"head\"}", "{\"k\":\"end\"}"])
        let phone = data(["{\"k\":\"head\"}", "{\"k\":\"end\"}", "{\"k\":\"phdg\",\"t\":1}", "{\"k\":\"name\",\"name\":\"KP\"}"])
        XCTAssertNil(LogMerge.resent(incoming: watch, existing: phone))
        XCTAssertNil(LogMerge.resent(incoming: watch, existing: watch))
    }

    func testIPhoneOnlyLinesSurviveANewerWatchCopy() throws {
        // the watch's copy gained a line (e.g. its orphan log was closed), the phone's has merged compass data
        let watch = data(["{\"k\":\"head\"}", "{\"k\":\"hr\",\"t\":5}", "{\"k\":\"end\",\"recovered\":true}"])
        let phone = data(["{\"k\":\"head\"}", "{\"k\":\"hr\",\"t\":5}", "{\"k\":\"phdg\",\"t\":1}"])
        let merged = try XCTUnwrap(LogMerge.resent(incoming: watch, existing: phone))
        let lines = String(decoding: merged, as: UTF8.self).split(separator: "\n").map(String.init)
        XCTAssertEqual(lines, ["{\"k\":\"head\"}", "{\"k\":\"hr\",\"t\":5}", "{\"k\":\"end\",\"recovered\":true}",
                               "{\"k\":\"phdg\",\"t\":1}"])
    }

    func testMissingFinalNewlineIsHandled() throws {
        let watch = Data("{\"k\":\"head\"}\n{\"k\":\"end\"}".utf8)
        let phone = data(["{\"k\":\"head\"}", "{\"k\":\"x\"}"])
        let merged = try XCTUnwrap(LogMerge.resent(incoming: watch, existing: phone))
        XCTAssertEqual(String(decoding: merged, as: UTF8.self), "{\"k\":\"head\"}\n{\"k\":\"end\"}\n{\"k\":\"x\"}\n")
    }
}

// (1.36.3) The clock that turns the sensors' own time stamps into clock time.
final class SensorClockTests: XCTestCase {

    func testSteadyReadingsLandWithinTenMilliseconds() {
        var c = SensorClock()
        let off = 1_797_170_000.0
        var worst = 0.0
        for i in 0..<6000 {
            let ts = 240_000 + Double(i) * 0.01
            c.note(ts: ts, now: ts + off + 0.005 + Double((i * 7919) % 36) / 1000)
            if i > 100 { worst = max(worst, abs(c.unix(ts) - (ts + off))) }
        }
        XCTAssertLessThan(worst, 0.01)
    }

    func testASensorCountingFromAnotherYearIsHandled() {
        var c = SensorClock()
        let off = 978_307_200.0
        var ts = 818_860_000.0
        for i in 0..<120 { ts += 1; c.note(ts: ts, now: ts + off + 0.05 + Double((i * 37) % 350) / 1000) }
        XCTAssertEqual(c.unix(ts), ts + off, accuracy: 0.1)
    }

    func testAClockThatStoppedForAnHourIsSetAnew() {
        var c = SensorClock()
        var off = 1_000_000.0, ts = 5000.0, moved = 0.0
        for i in 0..<3000 {
            if i == 1000 { off += 3600 }
            ts += 0.01
            if case .moved(let by) = c.note(ts: ts, now: ts + off + 0.01) { moved = by }
        }
        XCTAssertEqual(moved, 3600, accuracy: 0.1)
        XCTAssertEqual(c.unix(ts), ts + off, accuracy: 0.05)
    }

    func testALateBurstDoesNotMoveTheClock() {
        var c = SensorClock()
        let off = 1_000_000.0
        var ts = 5000.0, changes = 0
        for _ in 0..<1000 { ts += 0.01; c.note(ts: ts, now: ts + off + 0.01) }
        let burst = ts + 30 + off
        for _ in 0..<3000 { ts += 0.01; if c.note(ts: ts, now: burst) != .none { changes += 1 } }
        for _ in 0..<1000 { ts += 0.01; if c.note(ts: ts, now: ts + off + 0.01) != .none { changes += 1 } }
        XCTAssertEqual(changes, 0)
        XCTAssertEqual(c.unix(ts), ts + off, accuracy: 0.02)
    }
}
