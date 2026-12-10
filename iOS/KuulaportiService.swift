import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Names sessions after the kuulaportti.fi game they were played at.
/// Runs on the iPhone after a session arrives from the watch (and after a
/// Health import). Without network it tries again the next time the app opens.
final class KuulaportiService {
    static let shared = KuulaportiService()

    enum Outcome: Equatable {
        case game(String)      // matched a kuulaportti game
        case place(String)     // no game that day, but a known field
        case nothing
        case offline
    }

    private var memory: (date: Date, events: [KPEvent])?
    private let pendingKey = "kuulaporttiPending"

    private var cacheURL: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("kuulaportti-events.json")
    }

    // MARK: Event list (kept 6 h; ~5 MB)

    func events(maxAge: TimeInterval = 6 * 3600) async throws -> (events: [KPEvent], age: TimeInterval) {
        if let m = memory, Date().timeIntervalSince(m.date) < maxAge { return (m.events, Date().timeIntervalSince(m.date)) }
        if maxAge > 0,
           let mod = (try? cacheURL.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate,
           Date().timeIntervalSince(mod) < maxAge,
           let data = try? Data(contentsOf: cacheURL) {
            let ev = Kuulaportti.parseEvents(data)
            if !ev.isEmpty { memory = (mod, ev); return (ev, Date().timeIntervalSince(mod)) }
        }
        do {
            let request = URLRequest(url: Kuulaportti.eventsURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 45)
            let (data, _) = try await URLSession.shared.data(for: request)
            let ev = Kuulaportti.parseEvents(data)
            guard !ev.isEmpty else { throw URLError(.badServerResponse) }
            try? data.write(to: cacheURL, options: .atomic)
            memory = (Date(), ev)
            return (ev, 0)
        } catch {
            // an old list is better than none
            if let data = try? Data(contentsOf: cacheURL) {
                let ev = Kuulaportti.parseEvents(data)
                if !ev.isEmpty { return (ev, .infinity) }
            }
            throw error
        }
    }

    func participants(_ id: Int) async -> [KPParticipant]? {
        let request = URLRequest(url: Kuulaportti.participantsURL(id), timeoutInterval: 20)
        guard let (data, _) = try? await URLSession.shared.data(for: request) else { return nil }
        return Kuulaportti.parseParticipants(data)
    }

    // MARK: Naming

    /// Finds the game for a session file and writes it into the file.
    /// `force` looks again even if the session already has a game.
    @discardableResult
    func nameSession(at url: URL, force: Bool = false) async -> Outcome {
        guard let s = try? Session.load(from: url) else { return .nothing }
        if !force, s.event != nil || s.namedBy != nil { return .nothing }
        let id = url.deletingPathExtension().lastPathComponent
        do {
            var list = try await events()
            var found = Kuulaportti.candidates(for: s, events: list.events)
            if found.isEmpty && list.age > 1800 {
                // a game added since the list was fetched
                list = try await events(maxAge: 0)
                found = Kuulaportti.candidates(for: s, events: list.events)
            }
            removePending(id)
            let now = Date().timeIntervalSince1970

            if var chosen = found.first {
                // when two games fit, the one you signed up for wins (and gives your side)
                var me: KPParticipant?
                let user = PhoneSettings.kuulaporttiUser
                if !user.isEmpty {
                    for m in found.prefix(3) {
                        guard let people = await participants(m.event.id) else { continue }
                        if let p = people.first(where: { $0.username.caseInsensitiveCompare(user) == .orderedSame }) {
                            chosen = m
                            me = p
                            break
                        }
                    }
                }
                let name = Kuulaportti.sessionName(for: chosen.event)
                await SessionStore.shared.append(Kuulaportti.logLines(event: chosen.event, km: chosen.km, me: me, name: name, now: now), to: url)
                return .game(name)
            }

            if let place = Kuulaportti.nearestPlace(for: s, events: list.events) {
                let df = DateFormatter()
                df.dateFormat = "d.M.yyyy"
                let kind = ActivityKind(rawValue: s.header.activity)?.title ?? "Airsoft"
                let name = "\(place.name) – \(kind) \(df.string(from: Date(timeIntervalSince1970: s.startTime)))"
                await SessionStore.shared.append([JSONLine("name", t: now).str("name", name).str("by", "place").text], to: url)
                return .place(name)
            }
            return .nothing
        } catch {
            addPending(id)
            return .offline
        }
    }

    // MARK: Retry later

    func processPending() {
        let ids = UserDefaults.standard.stringArray(forKey: pendingKey) ?? []
        guard !ids.isEmpty, PhoneSettings.kuulaportti else { return }
        Task {
            var changed = false
            for id in ids {
                let url = SessionStore.logURL(for: id)
                guard FileManager.default.fileExists(atPath: url.path) else { removePending(id); continue }
                let r = await nameSession(at: url)
                if r != .offline { changed = true } else { break }
            }
            if changed { SessionStore.shared.reload() }
        }
    }

    private func addPending(_ id: String) {
        var ids = Set(UserDefaults.standard.stringArray(forKey: pendingKey) ?? [])
        ids.insert(id)
        UserDefaults.standard.set(Array(ids), forKey: pendingKey)
    }

    private func removePending(_ id: String) {
        var ids = Set(UserDefaults.standard.stringArray(forKey: pendingKey) ?? [])
        ids.remove(id)
        UserDefaults.standard.set(Array(ids), forKey: pendingKey)
    }
}
