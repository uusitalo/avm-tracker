import Foundation

/// (1.32.0) When the watch sends a game the iPhone already has (sent again from the watch's Sessions list, or sent
/// twice by the system), the iPhone's copy may hold more than the watch's: the iPhone compass data merged into it, the
/// kuulaportti.fi name and event. Before 1.32.0 the copy from the watch simply replaced it, and that was lost for good.
public enum LogMerge {
    /// The log to keep. nil: the copy already there has everything the watch sent – keep it as it is.
    /// Otherwise: the watch's lines first, then every line only the existing copy has.
    public static func resent(incoming: Data, existing: Data) -> Data? {
        if existing.starts(with: incoming) { return nil }
        let newLines = Set(String(decoding: incoming, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: true))
        let extra = String(decoding: existing, as: UTF8.self)
            .split(separator: "\n", omittingEmptySubsequences: true)
            .filter { !newLines.contains($0) }
        var out = incoming
        if let last = out.last, last != UInt8(ascii: "\n") { out.append(UInt8(ascii: "\n")) }
        if !extra.isEmpty { out.append(Data((extra.joined(separator: "\n") + "\n").utf8)) }
        return out
    }
}
