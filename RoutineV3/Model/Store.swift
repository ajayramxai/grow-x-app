import Foundation
import Observation

/// Settings defaults, same as V2's DEF.
let DEFAULT_SETTINGS: JSONObject = [
    "fx": .number(88), "build": .number(1), "read": .number(10), "kcal": .number(2500), "pro": .number(100),
    "wk": .number(4), "kg0": .number(65), "kg1": .number(72), "kg2": .number(75), "work": .number(6),
    "skill": .number(1), "brand": .number(1), "vids": .number(4), "posts": .number(1), "out": .number(10),
    "wo": .number(1), "scr": .number(1.5), "rate": .number(20), "earn": .number(170), "month": .number(5000),
    "cur": .string("$"), "keep": .number(60), "woMin": .number(45), "gMoney": .number(10000),
    "gFol": .number(100000), "gKg": .number(75), "gStart": .string("2026-11-01"), "gEnd": .string("2027-04-30"),
]

/// Everything the app saves: one JSON object per day (keyed "YYYY-MM-DD") plus settings.
/// Same shape as a V2 backup ({days, set}), so V2 backups can be imported as they are.
struct AppData: Codable {
    var days: [String: JSONObject] = [:]
    var set: JSONObject = [:]
}

@Observable
final class Store {
    private(set) var data = AppData()
    /// Bumped on every change so views that read through helpers refresh.
    private(set) var rev = 0
    private var saveWork: DispatchWorkItem?

    static let fileURL: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("routine-v3.json")
    }()

    init() { load() }

    // MARK: load / save

    private func load() {
        if let d = try? Data(contentsOf: Self.fileURL), let a = try? JSONDecoder().decode(AppData.self, from: d) {
            data = a
        } else if let url = Bundle.main.url(forResource: "seed-v2", withExtension: "json"),
                  let d = try? Data(contentsOf: url), let a = try? JSONDecoder().decode(AppData.self, from: d) {
            data = a          // first launch: start from the V2 data exported on 9 Dec 2026
            saveNow()
        }
        var s = DEFAULT_SETTINGS
        for (k, v) in data.set { s[k] = v }
        data.set = s
    }

    func saveSoon() {
        saveWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.saveNow() }
        saveWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: w)
    }

    func saveNow() {
        guard let d = try? JSONEncoder().encode(data) else { return }
        try? d.write(to: Self.fileURL, options: .atomic)
    }

    // MARK: days

    func day(_ key: String) -> JSONObject { data.days[key] ?? [:] }

    func value(_ key: String, _ field: String) -> JSONValue? { data.days[key]?[field] }
    func num(_ key: String, _ field: String) -> Double? { value(key, field)?.double }
    func str(_ key: String, _ field: String) -> String? { value(key, field)?.string }
    func flag(_ key: String, _ field: String) -> Bool { value(key, field)?.bool ?? false }

    func setValue(_ key: String, _ field: String, _ v: JSONValue?) {
        var d = data.days[key] ?? ["blocks": .object([:]), "focus": .object([:])]
        d[field] = v
        d["updated"] = .number(Date().timeIntervalSince1970 * 1000)
        data.days[key] = d
        rev += 1
        saveSoon()
    }
    func setNum(_ key: String, _ field: String, _ v: Double?) { setValue(key, field, v.map { .number($0) }) }
    func setStr(_ key: String, _ field: String, _ v: String?) { setValue(key, field, (v?.isEmpty ?? true) ? nil : .string(v!)) }
    func setFlag(_ key: String, _ field: String, _ v: Bool) { setValue(key, field, v ? .bool(true) : nil) }

    /// Keys of days that have any saved data, oldest first.
    var loggedKeys: [String] { data.days.keys.sorted() }

    // MARK: settings

    func setting(_ k: String) -> Double { data.set[k]?.double ?? DEFAULT_SETTINGS[k]?.double ?? 0 }
    func settingStr(_ k: String) -> String { data.set[k]?.string ?? DEFAULT_SETTINGS[k]?.string ?? "" }
    func setSetting(_ k: String, _ v: JSONValue) {
        data.set[k] = v
        data.set["updated"] = .number(Date().timeIntervalSince1970 * 1000)
        rev += 1
        saveSoon()
    }
    var currency: String { settingStr("cur").isEmpty ? "$" : settingStr("cur") }

    // MARK: backup

    func backupJSON() -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        return (try? enc.encode(data)) ?? Data()
    }

    /// Merges a V2 or V3 backup ({days, set}). A day is replaced when the backup's copy is
    /// at least as new (same rule as V2's cloud sync).
    @discardableResult
    func importBackup(_ raw: Data) throws -> Int {
        let a = try JSONDecoder().decode(AppData.self, from: raw)
        var n = 0
        for (k, v) in a.days {
            let mine = data.days[k]?["updated"]?.double ?? 0
            let theirs = v["updated"]?.double ?? 0
            if data.days[k] == nil || theirs >= mine { data.days[k] = v; n += 1 }
        }
        for (k, v) in a.set { data.set[k] = v }
        rev += 1
        saveNow()
        return n
    }
}
