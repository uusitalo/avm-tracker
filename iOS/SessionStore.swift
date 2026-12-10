import Foundation
import Combine

struct SessionItem: Identifiable, Equatable {
    let id: String
    let url: URL
    var name: String
    var start: Date
    var summary: SessionSummary?
}

enum ExportKind: String, CaseIterable, Identifiable {
    case package, gpx, health, raw
    var id: String { rawValue }
    var title: String {
        switch self {
        case .package: return "AVM package (.zip)"
        case .gpx: return "GPX with heart rate"
        case .health: return "Apple Health style export.zip"
        case .raw: return "Raw log (.avmlog)"
        }
    }
    var symbol: String {
        switch self {
        case .package: return "shippingbox"
        case .gpx: return "point.topleft.down.to.point.bottomright.curvepath"
        case .health: return "heart.text.square"
        case .raw: return "doc.text"
        }
    }
}

/// Session logs on the iPhone (Documents/Sessions) and exports (Documents/Exports).
/// Both folders show up in the Files app under On My iPhone › AVM Tracker.
final class SessionStore: ObservableObject {
    static let shared = SessionStore()

    @Published private(set) var items: [SessionItem] = []
    @Published private(set) var isLoading = false
    @Published var banner: String?
    /// Set by a widget / link: the session list opens this one.
    @Published var openSessionID: String?
    /// (1.33.0) Set by the Live Activity: the Live view opens.
    @Published var openLive = false

    private let work = DispatchQueue(label: "fi.osku.avmtracker.store", qos: .userInitiated)

    // MARK: Folders

    static var documents: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0] }

    static var sessionsDir: URL { folder(documents.appendingPathComponent("Sessions", isDirectory: true)) }
    static var exportsDir: URL { folder(documents.appendingPathComponent("Exports", isDirectory: true)) }
    static var cacheDir: URL {
        folder(FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Summaries", isDirectory: true))
    }
    static var tempDir: URL {
        folder(FileManager.default.temporaryDirectory.appendingPathComponent("AVMExport", isDirectory: true))
    }

    private static func folder(_ url: URL) -> URL {
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func logURL(for id: String) -> URL {
        sessionsDir.appendingPathComponent("\(id).\(AVMLogFormat.fileExtension)")
    }

    // MARK: Names

    func customName(_ id: String) -> String? {
        (UserDefaults.standard.dictionary(forKey: PhoneSettings.Keys.names) as? [String: String])?[id]
    }

    func rename(_ item: SessionItem, to name: String) {
        var d = (UserDefaults.standard.dictionary(forKey: PhoneSettings.Keys.names) as? [String: String]) ?? [:]
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        d[item.id] = trimmed.isEmpty ? nil : trimmed
        UserDefaults.standard.set(d, forKey: PhoneSettings.Keys.names)
        if let i = items.firstIndex(where: { $0.id == item.id }) {
            items[i].name = trimmed.isEmpty ? (items[i].summary?.name ?? items[i].name) : trimmed
        }
    }

    // MARK: Loading

    func item(_ id: String) -> SessionItem? { items.first { $0.id == id } }

    func reload() {
        DispatchQueue.main.async { self.isLoading = true }
        work.async {
            let sorted = self.buildItems()
            DispatchQueue.main.async {
                self.items = sorted
                self.isLoading = false
                WidgetBridge.update { snap in
                    snap.last = sorted.first.flatMap { item in item.summary.map { WidgetSnapshot.Game($0, name: item.name) } }
                }
            }
        }
    }

    /// The session list right now (for Shortcuts, which can run with the app closed).
    func itemsNow() -> [SessionItem] {
        work.sync { buildItems() }
    }

    /// Runs on `work`.
    private func buildItems() -> [SessionItem] {
            let fm = FileManager.default
            let files = ((try? fm.contentsOfDirectory(at: Self.sessionsDir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [])
                .filter { $0.pathExtension == AVMLogFormat.fileExtension }
            var result: [SessionItem] = []
            for url in files {
                let id = url.deletingPathExtension().lastPathComponent
                guard let summary = self.cachedSummary(for: url, id: id) else { continue }
                let name = self.customName(id) ?? summary.name
                result.append(SessionItem(id: id, url: url, name: name,
                                          start: Date(timeIntervalSince1970: summary.start), summary: summary))
            }
            result.sort { $0.start > $1.start }
            return result
    }

    /// Summaries are cached by file size + date so the list opens fast.
    private func cachedSummary(for url: URL, id: String) -> SessionSummary? {
        let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
        let stamp = "\(values?.fileSize ?? 0)-\(Int(values?.contentModificationDate?.timeIntervalSince1970 ?? 0))"
        let cacheURL = Self.cacheDir.appendingPathComponent("\(id)-v2-\(stamp).json")
        if let data = try? Data(contentsOf: cacheURL), let s = try? JSONDecoder().decode(SessionSummary.self, from: data) {
            return s
        }
        guard let session = try? Session.load(from: url) else { return nil }
        let s = session.summary()
        // remove old cache entries for this id
        if let old = try? FileManager.default.contentsOfDirectory(at: Self.cacheDir, includingPropertiesForKeys: nil) {
            for f in old where f.lastPathComponent.hasPrefix(id + "-") { try? FileManager.default.removeItem(at: f) }
        }
        if let data = try? JSONEncoder().encode(s) { try? data.write(to: cacheURL) }
        return s
    }

    func loadSession(_ item: SessionItem) throws -> Session {
        var s = try Session.load(from: item.url)
        if let name = customName(item.id) { s.header.name = name }
        if s.header.maxHR == nil { s.header.maxHR = PhoneSettings.maxHR }
        return s
    }

    // MARK: Receiving from the watch

    /// Called on the WatchConnectivity thread. The file must be moved before returning.
    func receive(fileAt tempURL: URL, metadata: [String: Any]?) {
        let id = (metadata?["id"] as? String) ?? UUID().uuidString
        let name = (metadata?["name"] as? String) ?? "Session"
        let dest = Self.logURL(for: id)
        let fm = FileManager.default
        // (1.32.0) on the store's queue, so it never mixes with an iPhone-compass merge into the same file
        let alreadyHad: Bool = work.sync {
            if fm.fileExists(atPath: dest.path) {
                // (1.32.0) a game sent again: keep what only the iPhone's copy has (compass data, kuulaportti name)
                // instead of replacing it with the watch's copy
                guard let incoming = try? Data(contentsOf: tempURL), let existing = try? Data(contentsOf: dest) else { return true }
                guard let merged = LogMerge.resent(incoming: incoming, existing: existing) else { return true }
                try? merged.write(to: dest, options: .atomic)
                return false
            }
            do {
                try fm.moveItem(at: tempURL, to: dest)
            } catch {
                try? fm.copyItem(at: tempURL, to: dest)
            }
            return false
        }
        // (1.32.0) the iPhone already had all of it: no second team share / iCloud copy / kuulaportti lookup
        if alreadyHad {
            DispatchQueue.main.async { self.banner = String(localized: "“\(name)” is already on the iPhone") }
            return
        }
        DispatchQueue.main.async {
            self.banner = (metadata?["phone"] as? Bool) == true ? String(localized: "Saved “\(name)”") : String(localized: "Received “\(name)” from Apple Watch")
            PhoneRecorder.shared.stop(onlyIfLinkedTo: id)     // also merges the phone data
            GameLiveActivity.shared.end(gameID: id)           // (1.33.0) the game is here, so it is over
            self.mergePhoneLogs()
            self.reload()
        }
        Task {
            // let the iPhone-compass merge above go first (same serial queue)
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            if PhoneSettings.kuulaportti {
                let result = await KuulaportiService.shared.nameSession(at: dest)
                self.announce(result)
            }
            if PhoneSettings.autoExport || PhoneSettings.iCloudDrop || TeamGames.autoShare {
                self.work.async {
                    guard var s = try? Session.load(from: dest) else { return }
                    if let custom = self.customName(id) { s.header.name = custom }
                    guard let zip = try? self.makeExport(.package, session: s, rawLog: dest) else { return }
                    // (1.27.0) to the team's list too
                    if TeamGames.autoShare && TeamGames.shared.hasCode {
                        TeamGames.shared.share(zip: zip, session: s) { err in
                            if err == nil { self.banner = String(localized: "Shared with your team: “\(s.header.name)”") }
                        }
                    }
                    // (1.7.0) straight to iCloud Drive, where AVM Swift on the Mac picks it up
                    if PhoneSettings.iCloudDrop {
                        if CloudDrop.upload(zip: zip, sessionID: s.header.id) {
                            DispatchQueue.main.async { self.banner = String(localized: "Sent for AVM Swift: “\(s.header.name)”") }
                        } else if !CloudDrop.isAvailable {
                            DispatchQueue.main.async { self.banner = String(localized: "Choose the iCloud Drive folder in Settings to send games to AVM Swift") }
                        }
                    }
                }
            }
        }
    }

    func announce(_ result: KuulaportiService.Outcome) {
        DispatchQueue.main.async {
            switch result {
            case .game(let name): self.banner = String(localized: "kuulaportti.fi: “\(name)”")
            case .place(let name): self.banner = String(localized: "Named “\(name)”")
            case .offline: self.banner = String(localized: "kuulaportti.fi not reachable – trying again later")
            case .nothing: break
            }
            self.reload()
        }
    }

    /// Adds a log made on the phone (Health import).
    func added(_ url: URL, message: String) {
        DispatchQueue.main.async {
            self.banner = message
            self.reload()
        }
    }

    /// Adds lines to a session log on the store's queue (so it never mixes
    /// with a phone-data merge into the same file).
    func append(_ lines: [String], to url: URL) async {
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            work.async {
                if let h = try? FileHandle(forWritingTo: url) {
                    _ = try? h.seekToEnd()
                    try? h.write(contentsOf: Data(("\n" + lines.joined(separator: "\n") + "\n").utf8))
                    try? h.close()
                }
                cont.resume()
            }
        }
    }

    // MARK: iPhone compass recordings

    /// Adds finished iPhone sensor recordings to the session they belong to
    /// (same id when the watch started it, otherwise the session they overlap
    /// most). Unmatched ones wait until their watch session arrives.
    func mergePhoneLogs() {
        work.async {
            let fm = FileManager.default
            let phoneFiles = ((try? fm.contentsOfDirectory(at: PhoneRecorder.directory, includingPropertiesForKeys: nil)) ?? [])
                .filter { $0.lastPathComponent.hasSuffix(".phone.\(AVMLogFormat.fileExtension)") }
            guard !phoneFiles.isEmpty else { return }
            let sessions = ((try? fm.contentsOfDirectory(at: Self.sessionsDir, includingPropertiesForKeys: nil)) ?? [])
                .filter { $0.pathExtension == AVMLogFormat.fileExtension }
            var spans: [(url: URL, id: String, start: Double, end: Double)] = []
            for url in sessions {
                let id = url.deletingPathExtension().lastPathComponent
                if let sum = self.cachedSummary(for: url, id: id) { spans.append((url, id, sum.start, sum.end)) }
            }
            var changed = false
            for pf in phoneFiles {
                guard let info = PhoneLogInfo.read(pf), info.finished else { continue }
                var target = spans.first { $0.id == info.link }
                if target == nil {
                    var best = 0.0
                    for sp in spans {
                        let overlap = min(sp.end, info.end) - max(sp.start, info.start)
                        if overlap > best && overlap >= 60 { best = overlap; target = sp }
                    }
                }
                guard let target, let data = try? Data(contentsOf: pf),
                      let h = try? FileHandle(forWritingTo: target.url) else { continue }
                do {
                    try h.seekToEnd()
                    try h.write(contentsOf: data)
                    try h.close()
                    try fm.removeItem(at: pf)
                    changed = true
                } catch {
                    try? h.close()
                }
            }
            if changed { DispatchQueue.main.async { self.reload() } }
        }
    }

    func delete(_ item: SessionItem) {
        try? FileManager.default.removeItem(at: item.url)
        items.removeAll { $0.id == item.id }
        // (1.32.0) its cached summary too
        let cache = Self.cacheDir
        work.async {
            let fm = FileManager.default
            for f in (try? fm.contentsOfDirectory(at: cache, includingPropertiesForKeys: nil)) ?? []
            where f.lastPathComponent.hasPrefix(item.id + "-") { try? fm.removeItem(at: f) }
        }
    }

    // MARK: Exports

    /// (1.7.0) Every game (or the given ones) to iCloud Drive › AVM Tracker › Sessions. Returns how many went.
    func uploadToICloud(_ list: [SessionItem]? = nil) async -> Int {
        let targets = list ?? items
        return await withCheckedContinuation { (cont: CheckedContinuation<Int, Never>) in
            work.async {
                var n = 0
                for item in targets {
                    guard let s = try? self.loadSession(item),
                          let zip = try? self.makeExport(.package, session: s, rawLog: item.url) else { continue }
                    if CloudDrop.upload(zip: zip, sessionID: s.header.id) { n += 1 }
                }
                cont.resume(returning: n)
            }
        }
    }

    /// Builds the export and returns a file URL ready for the share sheet.
    func export(_ kind: ExportKind, item: SessionItem) throws -> URL {
        let s = try loadSession(item)
        return try makeExport(kind, session: s, rawLog: item.url)
    }

    @discardableResult
    func makeExport(_ kind: ExportKind, session s: Session, rawLog: URL) throws -> URL {
        let fm = FileManager.default
        let tmp = Self.tempDir.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        let base = Exporter.baseName(s)
        let options = PhoneSettings.exportOptions

        switch kind {
        case .package:
            let dir = try Exporter.writePackage(s, rawLog: rawLog, to: tmp, options: options,
                                                appName: AppInfo.name, appVersion: AppInfo.version)
            let zip = Self.exportsDir.appendingPathComponent("\(base).zip")
            try Zipper.zip(directory: dir, to: zip)
            try? fm.removeItem(at: tmp)
            return zip
        case .gpx:
            let smoothed = Exporter.exportTrack(s, smooth: options.smoothRoute)
            let track = options.gpxPointsPerSecond > 0
                ? RouteSmoother.densify(smoothed, hz: Double(options.gpxPointsPerSecond)) : smoothed
            let url = Self.exportsDir.appendingPathComponent("\(base).gpx")
            try Data(Exporter.gpx(s, track: track, appName: "\(AppInfo.name) \(AppInfo.version)", heading: s.headingReport()).utf8)
                .write(to: url, options: .atomic)
            try? fm.removeItem(at: tmp)
            return url
        case .health:
            let root = try Exporter.writeHealthExport(s, to: tmp, appName: AppInfo.name, appVersion: AppInfo.version)
            let folder = Self.exportsDir.appendingPathComponent(base, isDirectory: true)
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            let zip = folder.appendingPathComponent("export.zip")
            try Zipper.zip(directory: root, to: zip)
            try? fm.removeItem(at: tmp)
            return zip
        case .raw:
            let url = Self.exportsDir.appendingPathComponent("\(base).\(AVMLogFormat.fileExtension)")
            if fm.fileExists(atPath: url.path) { try fm.removeItem(at: url) }
            try fm.copyItem(at: rawLog, to: url)
            try? fm.removeItem(at: tmp)
            return url
        }
    }
}

/// Zips a folder with the system's built-in archiver (no extra libraries).
enum Zipper {
    static func zip(directory: URL, to destination: URL) throws {
        let fm = FileManager.default
        var coordinatorError: NSError?
        var copyError: Error?
        NSFileCoordinator().coordinate(readingItemAt: directory, options: [.forUploading], error: &coordinatorError) { zipURL in
            do {
                if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }
                try fm.copyItem(at: zipURL, to: destination)
            } catch {
                copyError = error
            }
        }
        if let e = coordinatorError { throw e }
        if let e = copyError { throw e }
    }
}

/// First and last time of an iPhone sensor recording, and the watch session it was started for.
struct PhoneLogInfo {
    var link: String?
    var start: Double
    var end: Double
    var finished: Bool

    private struct Line: Decodable { var k: String; var t: Double?; var link: String? }

    static func read(_ url: URL) -> PhoneLogInfo? {
        guard let h = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? h.close() }
        let head = (try? h.read(upToCount: 4096)) ?? Data()
        let size = (try? h.seekToEnd()) ?? 0
        try? h.seek(toOffset: size > 4096 ? size - 4096 : 0)
        let tail = (try? h.readToEnd()) ?? Data()
        let dec = JSONDecoder()
        func lines(_ d: Data) -> [Line] {
            String(decoding: d, as: UTF8.self).split(separator: "\n").compactMap { try? dec.decode(Line.self, from: Data($0.utf8)) }
        }
        let first = lines(head)
        let last = lines(tail)
        guard let header = first.first(where: { $0.k == "phead" }), let start = header.t else { return nil }
        let end = last.compactMap(\.t).max() ?? start
        return PhoneLogInfo(link: header.link, start: start, end: end, finished: last.contains { $0.k == "pend" })
    }
}
