import Foundation
import CloudKit

/// (1.27.0) Team games: share a finished game's package with everyone using the same team code,
/// and download your teammates' games – to iCloud Drive › AVM Tracker › Team games (where AVM Swift,
/// Windows and Linux find them as teammates), or anywhere with the share sheet.
///
/// iCloud public database, record type `TeamGame` (team, owner, ownerid, name, start, end, size, file).
/// One record per game; shared games are taken off after 60 days, and you can take yours off any time.
final class TeamGames: ObservableObject {
    static let shared = TeamGames()

    enum Keys {
        static let autoShare = "teamGamesAutoShare"      // share every finished game with the team
        static let shared = "teamGamesShared"            // session id → record name
        static let downloaded = "teamGamesDownloaded"    // record names already downloaded
        static let sharedStart = "teamGamesSharedStart"  // session id → game start (to take it off after 60 days)
    }

    struct Game: Identifiable, Equatable {
        let id: String           // record name
        let owner: String
        let ownerID: String
        let name: String
        let start: Date
        let end: Date?
        let size: Int
        var mine: Bool { ownerID == TeamGames.myID }
    }

    @Published private(set) var games: [Game] = []
    @Published private(set) var status = ""
    @Published private(set) var loading = false
    @Published private(set) var busy: Set<String> = []          // record names (or session ids) being moved

    static let recordType = "TeamGame"
    static let keepDays = 60.0
    private lazy var db = CKContainer.default().publicCloudDatabase

    static var myID: String {
        if let p = UserDefaults.standard.string(forKey: TeamShare.Keys.player) { return p }
        let p = UUID().uuidString.lowercased()
        UserDefaults.standard.set(p, forKey: TeamShare.Keys.player)
        return p
    }
    var code: String { TeamShare.shared.code }
    var hasCode: Bool { !code.isEmpty }
    static var autoShare: Bool { UserDefaults.standard.bool(forKey: Keys.autoShare) }

    func isShared(_ sessionID: String) -> Bool {
        (UserDefaults.standard.dictionary(forKey: Keys.shared) as? [String: String])?[sessionID] != nil
    }
    func isDownloaded(_ g: Game) -> Bool {
        (UserDefaults.standard.stringArray(forKey: Keys.downloaded) ?? []).contains(g.id)
    }

    // MARK: Share

    /// Puts a game package (zip) in iCloud for the team. Calls back on the main queue with an error text or nil.
    func share(zip: URL, session s: Session, done: ((String?) -> Void)? = nil) {
        guard hasCode else { DispatchQueue.main.async { done?("Set a team code first (Settings › Team map).") }; return }
        let sid = s.header.id
        let recName = "\(code)_\(Self.myID)_\(sid)"
        DispatchQueue.main.async { self.busy.insert(sid) }
        // CloudKit wants the file to stay put while it uploads: a copy of its own
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("teamgame-\(UUID().uuidString).zip")
        try? FileManager.default.copyItem(at: zip, to: tmp)
        let r = CKRecord(recordType: Self.recordType, recordID: CKRecord.ID(recordName: recName))
        r["team"] = code as CKRecordValue
        r["owner"] = TeamShare.shared.myName as CKRecordValue
        r["ownerid"] = Self.myID as CKRecordValue
        r["name"] = s.header.name as CKRecordValue
        r["start"] = Date(timeIntervalSince1970: s.header.start) as CKRecordValue
        r["end"] = Date(timeIntervalSince1970: s.endTime) as CKRecordValue
        let size = (try? FileManager.default.attributesOfItem(atPath: tmp.path)[.size] as? Int) ?? 0
        r["size"] = Double(size) as CKRecordValue
        r["file"] = CKAsset(fileURL: tmp)
        let op = CKModifyRecordsOperation(recordsToSave: [r], recordIDsToDelete: nil)
        op.savePolicy = .allKeys
        op.qualityOfService = .utility
        op.modifyRecordsResultBlock = { [weak self] result in
            try? FileManager.default.removeItem(at: tmp)
            DispatchQueue.main.async {
                self?.busy.remove(sid)
                switch result {
                case .success:
                    var m = UserDefaults.standard.dictionary(forKey: Keys.shared) as? [String: String] ?? [:]
                    m[sid] = recName
                    UserDefaults.standard.set(m, forKey: Keys.shared)
                    var st = UserDefaults.standard.dictionary(forKey: Keys.sharedStart) as? [String: Double] ?? [:]
                    st[sid] = s.header.start
                    UserDefaults.standard.set(st, forKey: Keys.sharedStart)
                    done?(nil)
                    self?.refresh()
                case .failure(let e):
                    done?(Self.explain(e))
                }
            }
        }
        db.add(op)
    }

    /// Takes one of your games off the team list.
    func unshare(sessionID: String, done: ((String?) -> Void)? = nil) {
        var m = UserDefaults.standard.dictionary(forKey: Keys.shared) as? [String: String] ?? [:]
        guard let rec = m[sessionID] else { done?(nil); return }
        remove(recordName: rec) { err in
            if err == nil { m[sessionID] = nil; UserDefaults.standard.set(m, forKey: Keys.shared) }
            done?(err)
        }
    }

    func remove(_ g: Game, done: ((String?) -> Void)? = nil) {
        remove(recordName: g.id) { err in
            if err == nil {
                var m = UserDefaults.standard.dictionary(forKey: Keys.shared) as? [String: String] ?? [:]
                for (k, v) in m where v == g.id { m[k] = nil }
                UserDefaults.standard.set(m, forKey: Keys.shared)
            }
            done?(err)
        }
    }

    private func remove(recordName: String, done: @escaping (String?) -> Void) {
        db.delete(withRecordID: CKRecord.ID(recordName: recordName)) { [weak self] _, error in
            DispatchQueue.main.async {
                if let e = error as? CKError, e.code != .unknownItem { done(Self.explain(e)); return }
                self?.games.removeAll { $0.id == recordName }
                done(nil)
            }
        }
    }

    // MARK: List

    func refresh() {
        guard hasCode, !loading else {
            if !hasCode { games = []; status = "Set a team code in Settings › Team map." }
            return
        }
        loading = true
        status = "Loading…"
        let since = Date().addingTimeInterval(-Self.keepDays * 86400) as NSDate
        let q = CKQuery(recordType: Self.recordType,
                        predicate: NSPredicate(format: "team == %@ AND start > %@", code, since))
        q.sortDescriptors = [NSSortDescriptor(key: "start", ascending: false)]
        let asked = code
        // only the small fields: the files come one by one when downloaded
        db.fetch(withQuery: q, inZoneWith: nil,
                 desiredKeys: ["owner", "ownerid", "name", "start", "end", "size"], resultsLimit: 200) { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                self.loading = false
                guard asked == self.code else { return }
                switch result {
                case .success(let page):
                    self.games = page.matchResults.compactMap { id, r in
                        guard let rec = try? r.get(), let start = rec["start"] as? Date else { return nil }
                        return Game(id: id.recordName, owner: (rec["owner"] as? String) ?? "?",
                                    ownerID: (rec["ownerid"] as? String) ?? "", name: (rec["name"] as? String) ?? "Game",
                                    start: start, end: rec["end"] as? Date,
                                    size: Int((rec["size"] as? NSNumber)?.doubleValue ?? 0))
                    }
                    self.status = self.games.isEmpty ? "No shared games for “\(asked)” yet." : ""
                    self.cleanOld()
                case .failure(let e):
                    self.status = Self.explain(e)
                }
            }
        }
    }

    /// Your own games older than 60 days come off iCloud (the others' phones do the same for theirs).
    private func cleanOld() {
        let m = UserDefaults.standard.dictionary(forKey: Keys.shared) as? [String: String] ?? [:]
        let starts = UserDefaults.standard.dictionary(forKey: Keys.sharedStart) as? [String: Double] ?? [:]
        let cut = Date().addingTimeInterval(-Self.keepDays * 86400).timeIntervalSince1970
        let old = m.filter { sid, _ in (starts[sid] ?? .infinity) < cut }
        guard !old.isEmpty else { return }
        let op = CKModifyRecordsOperation(recordsToSave: nil, recordIDsToDelete: old.values.map { CKRecord.ID(recordName: $0) })
        op.modifyRecordsResultBlock = { _ in
            DispatchQueue.main.async {
                var mm = UserDefaults.standard.dictionary(forKey: Keys.shared) as? [String: String] ?? [:]
                for k in old.keys { mm[k] = nil }
                UserDefaults.standard.set(mm, forKey: Keys.shared)
            }
        }
        db.add(op)
    }

    // MARK: Download

    /// Downloads a teammate's package. Saves it in iCloud Drive › (your AVM folder) › Team games when that folder is set,
    /// and always in Files › On My iPhone › AVM Tracker › Team games. Calls back with the local file (for sharing) or an error.
    func download(_ g: Game, done: @escaping (URL?, String?) -> Void) {
        busy.insert(g.id)
        let op = CKFetchRecordsOperation(recordIDs: [CKRecord.ID(recordName: g.id)])
        op.desiredKeys = ["file", "owner", "name"]
        op.qualityOfService = .userInitiated
        var got: CKRecord?
        op.perRecordResultBlock = { _, r in got = try? r.get() }
        op.fetchRecordsResultBlock = { [weak self] result in
            var out: URL?
            var err: String?
            if case .failure(let e) = result { err = Self.explain(e) }
            if let rec = got, let asset = rec["file"] as? CKAsset, let src = asset.fileURL {
                let fm = FileManager.default
                let dir = Self.localDir
                try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
                let file = dir.appendingPathComponent(Self.fileName(g))
                try? fm.removeItem(at: file)
                do {
                    try fm.copyItem(at: src, to: file)
                    out = file
                    _ = CloudDrop.uploadTeamGame(zip: file)
                } catch { err = error.localizedDescription }
            } else if err == nil {
                err = "That game is no longer shared."
            }
            DispatchQueue.main.async {
                self?.busy.remove(g.id)
                if out != nil {
                    var d = UserDefaults.standard.stringArray(forKey: Keys.downloaded) ?? []
                    if !d.contains(g.id) { d.append(g.id); UserDefaults.standard.set(d, forKey: Keys.downloaded) }
                }
                done(out, err)
            }
        }
        db.add(op)
    }

    static var localDir: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Team games", isDirectory: true)
    }

    /// "TEAM_<owner>_<game>.zip" – the editors read the owner from the name.
    static func fileName(_ g: Game) -> String {
        let owner = Exporter.safeFileName(g.owner).replacingOccurrences(of: "_", with: "-")   // no "_" inside: it ends the name
        let name = Exporter.safeFileName(g.name)
        return "TEAM_\(owner)_\(name).zip"
    }

    static func explain(_ e: Error) -> String {
        guard let ck = e as? CKError else { return e.localizedDescription }
        switch ck.code {
        case .notAuthenticated: return "Sign in to iCloud on this iPhone (Settings › your name)."
        case .networkUnavailable, .networkFailure: return "No internet connection."
        case .quotaExceeded: return "iCloud is full for now – try again later."
        case .unknownItem: return "Team games are not set up in iCloud yet – update AVM Tracker."
        default: return ck.localizedDescription
        }
    }
}
