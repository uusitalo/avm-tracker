import Foundation

/// (1.8.1) Puts each finished game's package zip in a folder you chose once in the Files app – for AVM Swift, a folder
/// in iCloud Drive (e.g. iCloud Drive › AVM Tracker). AVM Swift on the Mac finds the games there by itself.
/// Works with a free Apple developer account: no iCloud capability is needed, only your permission to that folder.
/// A newer export of the same game (renamed from kuulaportti.fi) replaces the old one.
enum CloudDrop {
    private static let bookmarkKey = "cloudDropBookmark"
    private static let namesKey = "cloudDropNames"     // session id → file name in the folder

    /// The chosen folder's name (nil: none chosen yet).
    static var folderName: String? {
        guard let u = resolve() else { return nil }
        return u.lastPathComponent
    }

    static var isAvailable: Bool { resolve() != nil }

    /// Saves the folder picked in the Files app (call with the URL from the folder picker).
    @discardableResult
    static func choose(_ url: URL) -> Bool {
        let ok = url.startAccessingSecurityScopedResource()
        defer { if ok { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) else { return false }
        UserDefaults.standard.set(data, forKey: bookmarkKey)
        return true
    }

    static func forget() { UserDefaults.standard.removeObject(forKey: bookmarkKey) }

    private static func resolve() -> URL? {
        guard let data = UserDefaults.standard.data(forKey: bookmarkKey) else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale) else { return nil }
        if stale, let fresh = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
            UserDefaults.standard.set(fresh, forKey: bookmarkKey)
        }
        return url
    }

    /// Copies a finished package zip into the chosen folder. Call off the main thread.
    @discardableResult
    static func upload(zip: URL, sessionID: String) -> Bool {
        guard let dir = resolve() else { return false }
        let access = dir.startAccessingSecurityScopedResource()
        defer { if access { dir.stopAccessingSecurityScopedResource() } }
        let fm = FileManager.default
        let dest = dir.appendingPathComponent(zip.lastPathComponent)
        var names = UserDefaults.standard.dictionary(forKey: namesKey) as? [String: String] ?? [:]
        if let old = names[sessionID], old != dest.lastPathComponent {
            let oldURL = dir.appendingPathComponent(old)
            NSFileCoordinator().coordinate(writingItemAt: oldURL, options: .forDeleting, error: nil) { u in
                try? fm.removeItem(at: u)
            }
        }
        var ok = false
        NSFileCoordinator().coordinate(writingItemAt: dest, options: .forReplacing, error: nil) { u in
            try? fm.removeItem(at: u)
            ok = (try? fm.copyItem(at: zip, to: u)) != nil
        }
        if ok {
            names[sessionID] = dest.lastPathComponent
            UserDefaults.standard.set(names, forKey: namesKey)
        }
        return ok
    }

    /// (1.27.0) A teammate's game: into "Team games" inside the chosen folder (the editors read it from there
    /// as teammates – never as your own game). Call off the main thread.
    @discardableResult
    static func uploadTeamGame(zip: URL) -> Bool {
        guard let dir = resolve() else { return false }
        let access = dir.startAccessingSecurityScopedResource()
        defer { if access { dir.stopAccessingSecurityScopedResource() } }
        let fm = FileManager.default
        let team = dir.appendingPathComponent("Team games", isDirectory: true)
        var ok = false
        NSFileCoordinator().coordinate(writingItemAt: team, options: [], error: nil) { u in
            try? fm.createDirectory(at: u, withIntermediateDirectories: true)
        }
        let dest = team.appendingPathComponent(zip.lastPathComponent)
        NSFileCoordinator().coordinate(writingItemAt: dest, options: .forReplacing, error: nil) { u in
            try? fm.removeItem(at: u)
            ok = (try? fm.copyItem(at: zip, to: u)) != nil
        }
        return ok
    }
}
