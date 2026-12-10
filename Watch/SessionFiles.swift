import Foundation

/// Where session logs live on the watch.
enum SessionFiles {
    /// (1.18.5) all file scanning runs here, never on the main thread, so the
    /// watch screens scroll smoothly while old sessions are checked and sent.
    static let io = DispatchQueue(label: "avm.sessionfiles", qos: .utility)

    /// Number of session logs, without sorting or reading any of them.
    static func count() -> Int {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return files.filter { $0.hasSuffix(".\(AVMLogFormat.fileExtension)") }.count
    }

    struct Row: Identifiable, Hashable {
        let url: URL
        let id: String
        let name: String?
        let start: Date?
    }

    /// Everything the Sessions list shows, read once (call it off the main thread).
    static func rows() -> [Row] {
        all().map { u in
            let info = headerInfo(u)
            return Row(url: u, id: id(of: u), name: info?.name, start: info?.start)
        }
    }

    static var directory: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("Sessions", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func url(for id: String) -> URL {
        directory.appendingPathComponent("\(id).\(AVMLogFormat.fileExtension)")
    }

    static func all() -> [URL] {
        let fm = FileManager.default
        let files = (try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return files.filter { $0.pathExtension == AVMLogFormat.fileExtension }
            .sorted { modDate($0) > modDate($1) }
    }

    static func modDate(_ url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
    }

    static func id(of url: URL) -> String { url.deletingPathExtension().lastPathComponent }

    /// Reads the last ~8 kB of a log.
    static func tail(_ url: URL, bytes: Int = 8192) -> String {
        guard let h = try? FileHandle(forReadingFrom: url) else { return "" }
        defer { try? h.close() }
        let size = (try? h.seekToEnd()) ?? 0
        let from = size > UInt64(bytes) ? size - UInt64(bytes) : 0
        try? h.seek(toOffset: from)
        let data = (try? h.readToEnd()) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    static func isFinished(_ url: URL) -> Bool {
        tail(url).contains("\"k\":\"end\"")
    }

    /// A log that never got its end line (watch restarted, app killed and not
    /// recovered). Close it at its last timestamp so it can be sent.
    static func closeOrphan(_ url: URL) {
        let tail = tail(url)
        var lastT: Double?
        for line in tail.split(separator: "\n").reversed() {
            if let r = line.range(of: "\"t\":") {
                let rest = line[r.upperBound...]
                let num = rest.prefix { "0123456789.".contains($0) }
                if let v = Double(num) { lastT = v; break }
            }
        }
        guard let t = lastT, let w = try? LogWriter(url: url) else { return }
        w.write(JSONLine("end", t: t).bool("recovered", true))
        w.close()
    }

    /// (1.32.0) How long a game stays on the watch after the iPhone has it.
    static let keepSentDays = 14.0

    /// (1.32.0) Removes logs the iPhone has confirmed it received and that were last changed more than 14 days ago,
    /// so the watch does not slowly fill up (a game with the fast wrist sensor is many megabytes). Logs the iPhone does
    /// not have, and the one being recorded, are never touched. Returns the ids removed. Call on `io`.
    @discardableResult
    static func removeOldSent(sent: Set<String>, keep: Set<String>, now: Date = Date()) -> [String] {
        let cutoff = now.addingTimeInterval(-keepSentDays * 86400)
        var removed: [String] = []
        for url in all() {
            let id = id(of: url)
            guard sent.contains(id), !keep.contains(id), modDate(url) < cutoff else { continue }
            if (try? FileManager.default.removeItem(at: url)) != nil { removed.append(id) }
        }
        return removed
    }

    /// Short description for the watch's session list.
    static func headerInfo(_ url: URL) -> (name: String, start: Date)? {
        guard let h = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? h.close() }
        let data = (try? h.read(upToCount: 2048)) ?? Data()
        let first = String(decoding: data, as: UTF8.self).split(separator: "\n").first.map(String.init) ?? ""
        guard let s = try? Session.parse(text: first) else { return nil }
        return (s.header.name, Date(timeIntervalSince1970: s.header.start))
    }
}
