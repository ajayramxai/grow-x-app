import Foundation
import Observation

// Stats tab maths (docs/V2-SPEC.md §4.14 and §4.19). The formulas follow V2's renderStats,
// renderReport, renderMom, renderYoy and renderStatBan line by line; the day-level formulas
// (score, kept, sleep, fuel, money, followers) come from Game.swift.

// MARK: - Formats (§0.2)

/// JS `Math.round`: halves round up (towards +∞). Swift's `.rounded()` rounds them away from zero.
func statsRound(_ v: Double) -> Double { (v + 0.5).rounded(.down) }

private let statsUSFormat: NumberFormatter = {
    let f = NumberFormatter()
    f.numberStyle = .decimal
    f.locale = Locale(identifier: "en_US")
    f.maximumFractionDigits = 1
    return f
}()

private let statsINFormat: NumberFormatter = {
    let f = NumberFormatter()
    f.numberStyle = .decimal
    f.locale = Locale(identifier: "en_IN")
    f.maximumFractionDigits = 0
    return f
}()

/// Plain number with up to one decimal and US grouping: "12.5", "1,234".
func statsNum(_ v: Double) -> String { statsUSFormat.string(from: NSNumber(value: v)) ?? String(v) }

/// V2 `usd()`: always dollars, rounded, "$1,250". Income is stored in USD.
func statsUSD(_ v: Double) -> String { "$" + fmtInt(statsRound(v)) }

/// "−$300" / "$1,250"
func statsSignedUSD(_ v: Double) -> String { (v < 0 ? "−" : "") + statsUSD(abs(v)) }

/// V2 `inr()`: rupees with Indian grouping, "₹1,23,456". Expenses are stored in INR.
func statsINR(_ v: Double) -> String { "₹" + (statsINFormat.string(from: NSNumber(value: statsRound(v))) ?? String(Int(v))) }

/// V2 `fmtN()` (followers): "9,876", "12.3k", "1.2M".
func statsFmtN(_ v: Double) -> String {
    if v >= 1e6 { return statsNum(statsRound(v / 1e5) / 10) + "M" }
    if v >= 1e4 { return statsNum(statsRound(v / 100) / 10) + "k" }
    return fmtInt(statsRound(v))
}

/// Hours label: "12.5h"
func statsHours(_ v: Double) -> String { statsNum(r1(v)) + "h" }

// MARK: - Deltas (V2 `dl`)

enum StatsTone { case up, down, plain }

struct StatsDelta {
    var text: String
    var tone: StatsTone = .plain
}

/// Change of `c` vs `p` in %, green when better. `inverse` flips "better" (screen time).
func statsDelta(_ c: Double?, _ p: Double?, inverse: Bool = false) -> StatsDelta {
    guard let c, let p, p != 0 else {
        return StatsDelta(text: p == 0 && (c ?? 0) != 0 ? "new" : "–")
    }
    let ch = statsRound((c - p) / abs(p) * 100)
    if ch == 0 { return StatsDelta(text: "same") }
    let good = inverse ? ch < 0 : ch > 0
    return StatsDelta(text: (ch > 0 ? "▲ " : "▼ ") + "\(Int(abs(ch)))%", tone: good ? .up : .down)
}

// MARK: - Months ("YYYY-MM")

enum StatsYM {
    static func of(_ k: String) -> String { String(k.prefix(7)) }
    static func add(_ ym: String, _ n: Int) -> String {
        let p = ym.split(separator: "-").compactMap { Int($0) }
        let i = p[0] * 12 + (p[1] - 1) + n
        return String(format: "%04d-%02d", i / 12, i % 12 + 1)
    }
    static func start(_ ym: String) -> String { ym + "-01" }
    static func end(_ ym: String) -> String { ym + String(format: "-%02d", daysInMonth(ym)) }
    /// "November 2026"
    static func long(_ ym: String) -> String { Dates.monthLong(ym) }
    /// "Nov '26"
    static func short(_ ym: String) -> String { Dates.monthShort(ym) + " '" + String(ym.prefix(4).suffix(2)) }
    /// "Nov"
    static func bare(_ ym: String) -> String { Dates.monthShort(ym) }
}

// MARK: - Report state (V2 `RP`, `rpAll`, `MOM`)

enum StatsMode: String, CaseIterable, Identifiable {
    case week, month, last, pick, range
    var id: String { rawValue }
    var title: String {
        switch self {
        case .week: "Last 7 days"
        case .month: "This month"
        case .last: "Last month"
        case .pick: "Pick month"
        case .range: "Custom range"
        }
    }
}

/// Kept in memory for the session (like V2), so leaving and re-opening the tab keeps the report.
@Observable
final class StatsState {
    static let shared = StatsState()
    var mode: StatsMode = .month
    /// "YYYY-MM" for Pick month.
    var month: String?
    /// Custom range keys.
    var from: String?
    var to: String?
    /// Report grid expanded to all 19 rows.
    var showAll = false
    /// Month-over-month metric.
    var mom = "recv"

    func select(_ m: StatsMode) {
        let t = Dates.todayKey()
        if m == .pick && month == nil { month = StatsYM.of(t) }
        if m == .range {
            if from == nil { from = Dates.add(t, -14) }
            if to == nil { to = t }
        }
        mode = m
    }
}

/// The selected period: first and last key (clipped to today) and its display name.
struct StatsPeriod: Equatable {
    let a: String
    let b: String
    let name: String
    let keys: [String]
    var ym: String { StatsYM.of(a) }
    /// V2 treats a period that starts on the 1st of a HIST month as that whole historical month.
    var startsHistMonth: Bool { a == StatsYM.start(ym) && isHist(ym) }
}

// MARK: - Aggregate (V2 `agg` / `histAgg`)

struct StatsAgg {
    var hist = false
    var days = 0
    var work = 0.0, prod = 0.0, skill = 0.0, brand = 0.0, build = 0.0, read = 0.0
    var posts = 0.0, out = 0.0, calls = 0.0, wo = 0.0, woDays = 0.0, earn = 0.0, scr = 0.0, kcal = 0.0, pro = 0.0
    var recv = 0.0, exp = 0.0, profit = 0.0, vMe = 0.0, vTeam = 0.0
    var vids: Double { vMe + vTeam }
    /// Average day score of the scored days, rounded. nil = none scored (or before daily tracking).
    var score: Double?
    var logged = 0
    var kept: Double?
    var sleep: Double?
    var fuel: Double?
    var scrAvg: Double?
    var kg: Double?, kgD: Double?
    var fol: Double?, folD: Double?
    var p1: Double?

    /// Field lookup by V2 key (month-over-month and 2025 vs 2026 tables).
    subscript(key: String) -> Double? {
        switch key {
        case "work": work
        case "prod": prod
        case "skill": skill
        case "brand": brand
        case "build": build
        case "read": read
        case "posts": posts
        case "out": out
        case "calls": calls
        case "wo": wo
        case "woDays": woDays
        case "earn": earn
        case "scr": scr
        case "recv": recv
        case "exp": exp
        case "profit": profit
        case "vMe": vMe
        case "vTeam": vTeam
        case "vids": vids
        case "score": score
        case "kept": kept
        case "sleep": sleep
        case "fuel": fuel
        case "scrAvg": scrAvg
        case "p1": p1
        default: nil
        }
    }

    /// V2 `scaleAgg`: the summable fields times `f` (a historical month "at the same pace").
    func scaled(_ f: Double) -> StatsAgg {
        var o = self
        o.hist = false
        o.work *= f; o.prod *= f; o.skill *= f; o.brand *= f; o.build *= f; o.read *= f; o.posts *= f
        o.out *= f; o.calls *= f; o.wo *= f; o.woDays *= f; o.earn *= f; o.scr *= f; o.recv *= f
        o.exp *= f; o.profit *= f; o.vMe *= f; o.vTeam *= f
        return o
    }
}

// MARK: - Calculator

/// Read-only Stats maths over the store. Cheap to create; make one per render.
struct StatsCalc {
    let store: Store
    let today: String

    init(_ store: Store) {
        self.store = store
        today = Dates.todayKey()
    }

    /// V2 `allKeys()`: daily keys up to today, oldest first.
    var dailyKeys: [String] { store.loggedKeys.filter { $0.count == 10 && $0 <= today } }

    /// The earlier of the first daily key's month and the first HIST month (Jan 2025).
    var firstMonth: String { min(StatsYM.of(dailyKeys.first ?? today), HIST.keys.min() ?? "2025-01") }

    /// Pick-month options, newest first (max 60).
    var monthOptions: [String] {
        var o: [String] = []
        var ym = StatsYM.of(today)
        let first = firstMonth
        while ym >= first && o.count < 60 { o.append(ym); ym = StatsYM.add(ym, -1) }
        return o
    }

    /// Months on the month-over-month chart, oldest first (max 48).
    var momMonths: [String] {
        var o: [String] = []
        var ym = firstMonth
        let cur = StatsYM.of(today)
        while ym <= cur && o.count < 48 { o.append(ym); ym = StatsYM.add(ym, 1) }
        return o
    }

    // MARK: period (§4.14.1)

    func period(_ st: StatsState) -> StatsPeriod {
        let t = today, cur = StatsYM.of(t)
        func make(_ a: String, _ b: String, _ name: String) -> StatsPeriod {
            StatsPeriod(a: a, b: b, name: name, keys: store.rangeKeys(a, b))
        }
        switch st.mode {
        case .week:
            return make(Dates.add(t, -6), t, "Last 7 days")
        case .last:
            let ym = StatsYM.add(cur, -1)
            return make(StatsYM.start(ym), StatsYM.end(ym), StatsYM.long(ym))
        case .pick:
            let ym = st.month ?? cur
            return make(StatsYM.start(ym), min(StatsYM.end(ym), t), StatsYM.long(ym))
        case .range:
            let f = st.from ?? Dates.add(t, -14), to = st.to ?? t
            let lo = min(f, to), hi = max(f, to)
            return make(lo, min(hi, t), Dates.nice(lo) + " – " + Dates.nice(hi))
        case .month:
            return make(StatsYM.start(cur), t, StatsYM.long(cur))
        }
    }

    /// Charts' day window: the period trimmed to its last 62 days, or the 7 days ending at the
    /// period end when the period is shorter than a week.
    func chartKeys(_ p: StatsPeriod) -> [String] {
        var ks = p.keys
        if ks.count > 62 { ks = Array(ks.suffix(62)) }
        if ks.count < 7 { ks = store.rangeKeys(Dates.add(p.b, -6), p.b) }
        return ks
    }

    // MARK: aggregation (§4.14.2)

    func agg(_ keys: [String]) -> StatsAgg {
        var o = StatsAgg()
        o.days = keys.count
        let ds = keys.map { store.data.days[$0] ?? [:] }
        func sum(_ f: String) -> Double { ds.reduce(0) { $0 + $1.n(f) } }
        o.work = sum("work"); o.skill = sum("skill"); o.brand = sum("brand"); o.build = sum("build")
        o.read = sum("read"); o.posts = sum("posts"); o.out = sum("out"); o.wo = sum("wo")
        o.earn = sum("earn"); o.scr = sum("scr"); o.kcal = sum("kcal"); o.pro = sum("pro")
        o.woDays = Double(ds.filter { $0.n("wo") >= 1 }.count)
        o.recv = store.recvOf(keys)
        o.exp = store.expOf(keys)
        let fx = store.setting("fx")
        o.profit = o.recv - o.exp / (fx == 0 ? 88 : fx)
        o.vMe = sum("vMe"); o.vTeam = sum("vTeam")

        let sc = keys.compactMap { store.score($0) }
        o.score = sc.isEmpty ? nil : statsRound(Double(sc.reduce(0, +)) / Double(sc.count))
        o.logged = sc.count
        o.kept = Double(keys.filter { store.kept($0) }.count)

        let sl = keys.compactMap { store.sleepHrs(store.data.days[$0]) }
        o.sleep = sl.isEmpty ? nil : statsRound(sl.reduce(0, +) / Double(sl.count) * 10) / 10
        o.fuel = Double(ds.filter { store.fuelOk($0) }.count)
        let scrDays = ds.filter { $0.has("scr") }.count
        o.scrAvg = scrDays > 0 ? o.scr / Double(scrDays) : nil

        let kg = ds.map { $0.n("kg") }.filter { $0 > 0 }
        o.kg = kg.last
        if kg.count > 1, let a = kg.first, let b = kg.last { o.kgD = statsRound((b - a) * 10) / 10 }

        if let first = keys.first, let last = keys.last {
            let f0 = store.folTotal(Dates.add(first, -1)), f1 = store.folTotal(last)
            o.fol = f1
            if let f0, let f1 { o.folD = f1 - f0 }
        }

        let pr = ds.map(\.prio).filter { !$0[0].t.isEmpty }
        o.p1 = pr.isEmpty ? nil : statsRound(Double(pr.filter { $0[0].done }.count) / Double(pr.count) * 100)
        return o
    }

    /// A HIST month as an aggregate. Day score, kept days, fuel, P1, weight and followers were
    /// not tracked before November 2026, so they stay nil.
    func hist(_ ym: String) -> StatsAgg? {
        guard let h = histAgg(ym) else { return nil }
        var o = StatsAgg()
        o.hist = true
        o.days = h.days
        o.work = h.work; o.prod = h.prod; o.vMe = h.vMe; o.vTeam = h.vTeam; o.earn = h.earn
        o.recv = h.recv; o.exp = h.exp; o.profit = h.profit(fx: store.setting("fx"), ym: ym)
        o.brand = h.brand; o.posts = h.posts; o.out = h.out; o.calls = h.calls
        o.skill = h.skill; o.build = h.build; o.read = h.read
        o.woDays = h.woDays; o.wo = h.woDays
        o.scr = h.scr; o.scrAvg = h.scrAvg; o.sleep = h.sleepAvg
        o.kept = nil; o.fuel = nil
        return o
    }

    /// V2 `monthAgg`: HIST before Nov 2026, else the month's days up to today; nil for future months.
    func monthAgg(_ ym: String) -> StatsAgg? {
        if isHist(ym) { return hist(ym) }
        let s = StatsYM.start(ym)
        guard s <= today else { return nil }
        return agg(store.rangeKeys(s, min(StatsYM.end(ym), today)))
    }
}

// MARK: - Shared lists

struct StatsMetric: Identifiable {
    let key: String
    let label: String
    var id: String { key }
}

/// Month-over-month metrics (V2 `MOMS`).
let STATS_MOMS: [StatsMetric] = [
    .init(key: "recv", label: "Received"), .init(key: "profit", label: "Net profit"), .init(key: "vids", label: "Videos"),
    .init(key: "earn", label: "Value created"), .init(key: "work", label: "Work hours"), .init(key: "woDays", label: "Workouts"),
    .init(key: "posts", label: "Posts"), .init(key: "scr", label: "Social / TV"), .init(key: "score", label: "Day score"),
    .init(key: "brand", label: "Brand hours"), .init(key: "skill", label: "Learning"), .init(key: "build", label: "Building"),
    .init(key: "read", label: "Pages read"),
]

/// 2025 vs 2026 rows (V2 `YOY`): unit "$", "h", "avg" (hours per night) or "" (count).
struct StatsYoYRow: Identifiable {
    let key: String
    let label: String
    let unit: String
    var inverse = false
    var id: String { key }
}

let STATS_YOY: [StatsYoYRow] = [
    .init(key: "recv", label: "Received", unit: "$"), .init(key: "earn", label: "Value created", unit: "$"),
    .init(key: "profit", label: "Net profit", unit: "$"), .init(key: "vids", label: "Videos edited", unit: ""),
    .init(key: "work", label: "Work hours", unit: "h"), .init(key: "brand", label: "Brand hours", unit: "h"),
    .init(key: "posts", label: "Posts", unit: ""), .init(key: "out", label: "Outreach", unit: ""),
    .init(key: "skill", label: "Learning", unit: "h"), .init(key: "build", label: "Research & building", unit: "h"),
    .init(key: "read", label: "Pages read", unit: ""), .init(key: "woDays", label: "Workout days", unit: ""),
    .init(key: "scr", label: "Social / TV", unit: "h", inverse: true), .init(key: "sleep", label: "Sleep per night", unit: "avg"),
]

/// Rows shown in the report grid before "Show all" (V2 `RP_KEY`).
let STATS_KEY_ROWS: Set<String> = ["Received", "Net profit", "Value created", "Work", "Outreach", "Posts", "Workouts", "Social / TV"]
