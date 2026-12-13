import Foundation
import Observation

/// Weekly automatic backup to a folder picked once in Files (iCloud Drive is best: it also shows
/// up on the Mac). A free Apple ID can't use iCloud from the app directly, but a folder picked in
/// Files can be written to later through a saved bookmark. When the app goes to the background
/// and the last weekly copy is 7+ days old, it writes routine-backup-YYYY-MM-DD.json there.
/// Old files are never deleted.
@Observable
final class AutoBackup {
    static let shared = AutoBackup()
    static let interval: TimeInterval = 7 * 86_400

    private(set) var folderName: String?
    private(set) var last: Date?
    private(set) var failed = false

    @ObservationIgnored private let ud = UserDefaults.standard
    private enum K { static let bookmark = "autoBk.folder", last = "autoBk.last", failed = "autoBk.failed" }

    private init() {
        last = ud.object(forKey: K.last) as? Date
        failed = ud.bool(forKey: K.failed)
        folderName = resolve()?.lastPathComponent
    }

    var isOn: Bool { folderName != nil }
    var isDue: Bool { isOn && (last.map { Date().timeIntervalSince($0) >= Self.interval } ?? true) }
    var next: Date? { last.map { $0.addingTimeInterval(Self.interval) } }

    /// Saves the folder picked in Files. False if it can't be remembered.
    func setFolder(_ url: URL) -> Bool {
        let ok = url.startAccessingSecurityScopedResource()
        defer { if ok { url.stopAccessingSecurityScopedResource() } }
        guard let b = try? url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil) else {
            return false
        }
        ud.set(b, forKey: K.bookmark)
        folderName = url.lastPathComponent
        setFailed(false)
        return true
    }

    /// Stops weekly backups. Files already saved stay where they are.
    func turnOff() {
        ud.removeObject(forKey: K.bookmark)
        folderName = nil
        setFailed(false)
    }

    /// Writes a backup into the folder now. Returns true when the file was saved.
    @discardableResult
    func backUp(_ payload: Data) -> Bool {
        guard let dir = resolve() else { setFailed(true); return false }
        let ok = dir.startAccessingSecurityScopedResource()
        defer { if ok { dir.stopAccessingSecurityScopedResource() } }
        let file = dir.appendingPathComponent("routine-backup-\(Dates.todayKey()).json")
        var err: NSError?
        var wrote = false
        NSFileCoordinator().coordinate(writingItemAt: file, options: .forReplacing, error: &err) { url in
            wrote = (try? payload.write(to: url)) != nil
        }
        let saved = wrote && err == nil
        setFailed(!saved)
        if saved {
            last = Date()
            ud.set(last, forKey: K.last)
        }
        return saved
    }

    private func setFailed(_ v: Bool) {
        failed = v
        ud.set(v, forKey: K.failed)
    }

    private func resolve() -> URL? {
        guard let b = ud.data(forKey: K.bookmark) else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: b, options: [], relativeTo: nil, bookmarkDataIsStale: &stale) else {
            return nil
        }
        if stale {
            let ok = url.startAccessingSecurityScopedResource()
            defer { if ok { url.stopAccessingSecurityScopedResource() } }
            if let nb = try? url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil) {
                ud.set(nb, forKey: K.bookmark)
            }
        }
        return url
    }
}

extension Store {
    /// V2's backup file: {app, v, saved, days, set}. V2 only needs `days`; V3 reads `days` and `set`.
    func backupFilePayload() -> Data {
        let base = backupJSON()
        guard var root = try? JSONDecoder().decode(JSONObject.self, from: base) else { return base }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        root["app"] = .string("ajay-routine")
        root["v"] = .number(1)
        root["saved"] = .string(iso.string(from: Date()))
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        return (try? enc.encode(root)) ?? base
    }

    /// Records "last backup: now" (shown in Base › Targets and backup).
    func markBackup() {
        setSetting("lastBk", .number((Date().timeIntervalSince1970 * 1000).rounded()))
    }

    /// Called when the app goes to the background: saves the weekly copy if one is due.
    func weeklyBackupIfDue() {
        guard AutoBackup.shared.isDue else { return }
        if AutoBackup.shared.backUp(backupFilePayload()) {
            markBackup()
            saveNow()
        }
    }
}
