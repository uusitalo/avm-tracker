import Foundation
import Combine
import WatchKit

/// (1.21.0) Teammates' positions, sent by the iPhone (Team map) every few
/// seconds while a game is recording. Positions are already relative to you:
/// metres east and north of your iPhone.
final class TeamRadar: ObservableObject {
    static let shared = TeamRadar()

    struct Mate: Identifiable {
        var id: String { name + side }
        let name: String
        let side: String
        let east: Double
        let north: Double
        let age: Double            // s since that teammate's last position, when it arrived
        let heading: Double?
        let lat: Double?           // (1.21.1) for the Map page
        let lon: Double?
        var distance: Double { (east * east + north * north).squareRoot() }
        /// Compass bearing from you, degrees
        var bearing: Double {
            let b = atan2(east, north) * 180 / .pi
            return b < 0 ? b + 360 : b
        }
    }

    @Published private(set) var mates: [Mate] = []
    @Published private(set) var heading: Double?          // which way you face (iPhone compass), degrees
    @Published private(set) var received: Date?
    @Published private(set) var code: String?
    @Published private(set) var off = false

    /// (1.33.0) A teammate's call, placed like the teammates (metres east/north of you).
    struct Ping: Identifiable {
        let id: String
        let name: String
        let side: String
        let kind: String           // contact, help, regroup; (1.34.0) enemy, move
        let east: Double
        let north: Double
        let age: Double
        var lat: Double? = nil     // (1.34.0) for the Map page
        var lon: Double? = nil
        var distance: Double { (east * east + north * north).squareRoot() }
        var bearing: Double {
            let b = atan2(east, north) * 180 / .pi
            return b < 0 ? b + 360 : b
        }
    }
    @Published private(set) var pings: [Ping] = []
    /// The newest ping not shown yet: the recording pages show it big for a few seconds.
    @Published var alert: Ping?
    private var seenPings: Set<String> = []

    #if DEBUG
    /// Demo teammates for the simulator: defaults write … demoRadar -int 1
    func demo() {
        mates = [Mate(name: "Aki", side: "blue", east: 40, north: 70, age: 2, heading: nil, lat: nil, lon: nil),
                 Mate(name: "Mira", side: "blue", east: -120, north: 30, age: 4, heading: nil, lat: nil, lon: nil),
                 Mate(name: "Tom", side: "blue", east: 60, north: -310, age: 3, heading: nil, lat: nil, lon: nil)]
        heading = 20
        received = Date()
        off = false
    }
    #endif

    func receive(_ m: [String: Any]) {
        let rows = (m["mates"] as? [[Any]]) ?? []
        let list: [Mate] = rows.compactMap { r in
            guard r.count >= 6, let n = r[0] as? String, let s = r[1] as? String,
                  let e = (r[2] as? NSNumber)?.doubleValue, let no = (r[3] as? NSNumber)?.doubleValue,
                  let a = (r[4] as? NSNumber)?.doubleValue else { return nil }
            let h = (r[5] as? NSNumber)?.doubleValue ?? -1
            let lat = r.count >= 8 ? (r[6] as? NSNumber)?.doubleValue : nil
            let lon = r.count >= 8 ? (r[7] as? NSNumber)?.doubleValue : nil
            return Mate(name: n, side: s, east: e, north: no, age: a, heading: h >= 0 ? h : nil, lat: lat, lon: lon)
        }
        let h = (m["hdg"] as? NSNumber)?.doubleValue
        let c = m["code"] as? String
        let isOff = (m["teamOff"] as? Bool) == true
        let pingRows = (m["pings"] as? [[Any]]) ?? []
        let newPings: [Ping] = pingRows.compactMap { r in
            guard r.count >= 7, let n = r[0] as? String, let s = r[1] as? String, let k = r[2] as? String,
                  let e = (r[3] as? NSNumber)?.doubleValue, let no = (r[4] as? NSNumber)?.doubleValue,
                  let a = (r[5] as? NSNumber)?.doubleValue, let id = r[6] as? String else { return nil }
            let lat = r.count >= 9 ? (r[7] as? NSNumber)?.doubleValue : nil
            let lon = r.count >= 9 ? (r[8] as? NSNumber)?.doubleValue : nil
            return Ping(id: id, name: n, side: s, kind: k, east: e, north: no, age: a, lat: lat, lon: lon)
        }
        DispatchQueue.main.async {
            self.pings = newPings
            // (1.33.0) buzz once for each new ping
            if let fresh = newPings.filter({ !self.seenPings.contains($0.id) }).min(by: { $0.age < $1.age }) {
                self.alert = fresh
                WKInterfaceDevice.current().play(fresh.kind == "help" ? .failure : .notification)
            }
            self.seenPings.formUnion(newPings.map(\.id))
            self.mates = list.sorted { $0.distance < $1.distance }
            self.heading = h
            self.code = c
            self.off = isOff
            self.received = Date()
        }
    }
}
