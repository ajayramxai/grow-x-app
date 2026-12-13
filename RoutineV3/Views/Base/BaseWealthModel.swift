import SwiftUI

// Wealth data (V2 §4.18): MONEY history (Jan 2021 – Oct 2026), then months closed in the app
// ("Close the month", stored in settings `mclose`), with earnings and business costs from the logs.

/// One month of money. `usd`/`inr` always exist; other columns may be untracked (nil).
struct BaseMoneyMonth: Identifiable {
    let ym: String
    /// true = closed in the app (from `mclose`), false = Notion history (MONEY).
    let fromLogs: Bool
    let usd: Double
    let inr: Double
    /// sma, big, self, my, fam, travel, charity, final, inv, nw. Absent = not tracked.
    let cols: [String: Double]
    var id: String { ym }
    subscript(_ k: String) -> Double? { cols[k] }
}

/// MONEY column order (V2 `MF`).
let BASE_MF = ["usd", "inr", "sma", "big", "self", "my", "fam", "travel", "charity", "final", "inv", "nw"]

/// Life spending categories (V2 `LIFE`), bottom to top in the stacked chart.
struct BaseLifeCat { let key: String; let name: String; let color: Color }
let BASE_LIFE: [BaseLifeCat] = [
    .init(key: "my", name: "Me", color: T.accent),
    .init(key: "fam", name: "Family", color: T.brand),
    .init(key: "self", name: "Self improvement", color: T.grow),
    .init(key: "travel", name: "Travel", color: T.good),
    .init(key: "charity", name: "Charity", color: T.pages),
]

/// The 8 "Close the month" fields (V2 `WF`), all ₹.
let BASE_CLOSE_FIELDS: [(key: String, label: String)] = [
    ("my", "My expenses"), ("fam", "Family"), ("self", "Self improvement"), ("travel", "Travel & tour"),
    ("charity", "Charity"), ("big", "Big one-off (not in Kept)"), ("inv", "Investments value"), ("nw", "Net worth"),
]

/// First month that can be closed in the app (daily tracking starts Nov 2026).
let BASE_FIRST_CLOSE_YM = "2026-11"

/// Totals for one calendar year (Year by year table, Earned per year chart).
struct BaseYearTotal: Identifiable {
    let y: String
    let n: Int
    let usd: Double
    let inr: Double
    let big: Double
    let spent: Double?
    let final: Double?
    let nw: Double?
    let lastYm: String
    var id: String { y }
    var partial: Bool { n < 12 }
}

extension Store {
    /// Saved "Close the month" entries, keyed "YYYY-MM".
    var baseMonthCloses: JSONObject { data.set["mclose"]?.object ?? [:] }

    /// Day keys of a month up to today.
    func baseMonthKeys(_ ym: String) -> [String] {
        let t = Dates.todayKey(), e = baseMonthEnd(ym)
        return rangeKeys(ym + "-01", e > t ? t : e)
    }

    var baseFx: Double { setting("fx") == 0 ? 88 : setting("fx") }

    /// V2 `moneyOf`.
    func baseMoneyOf(_ ym: String) -> BaseMoneyMonth? {
        if let row = MONEY[ym] {
            var cols: [String: Double] = [:]
            for (i, f) in BASE_MF.enumerated() where i >= 2 && i < row.count { if let v = row[i] { cols[f] = v } }
            return BaseMoneyMonth(ym: ym, fromLogs: false, usd: row[0] ?? 0, inr: row.count > 1 ? (row[1] ?? 0) : 0, cols: cols)
        }
        guard let c = baseMonthCloses[ym]?.object else { return nil }
        let ks = baseMonthKeys(ym), fx = baseFx, recv = recvOf(ks), exp = expOf(ks)
        let inr = recv * fx - exp
        var cols: [String: Double] = ["sma": exp]
        for k in ["big", "self", "my", "fam", "travel", "charity"] { cols[k] = c[k]?.double ?? 0 }
        for k in ["inv", "nw"] { if let v = c[k]?.double { cols[k] = v } }   // "" / null / missing = not tracked
        cols["final"] = inr - ["my", "fam", "self", "travel", "charity"].reduce(0) { $0 + (cols[$1] ?? 0) }
        return BaseMoneyMonth(ym: ym, fromLogs: true, usd: recv - exp / fx, inr: inr, cols: cols)
    }

    /// V2 `moneyMonths`: every month from Jan 2021 to now that has money data.
    func baseMoneyMonths() -> [BaseMoneyMonth] {
        let cur = String(Dates.todayKey().prefix(7))
        var out: [BaseMoneyMonth] = []
        var ym = "2021-01"
        while ym <= cur && out.count < 1200 {
            if let o = baseMoneyOf(ym) { out.append(o) }
            ym = baseYmAdd(ym, 1)
        }
        return out
    }
}

/// V2 `yTot` for every year present, oldest first.
func baseYearTotals(_ all: [BaseMoneyMonth]) -> [BaseYearTotal] {
    var years: [String] = []
    for o in all { let y = String(o.ym.prefix(4)); if years.last != y { years.append(y) } }
    return years.map { y in
        let l = all.filter { $0.ym.hasPrefix(y) }
        func sm(_ f: String) -> Double { l.reduce(0) { $0 + ($1[f] ?? 0) } }
        let life = l.contains { $0["my"] != nil }
        return BaseYearTotal(
            y: y, n: l.count,
            usd: l.reduce(0) { $0 + $1.usd }, inr: l.reduce(0) { $0 + $1.inr }, big: sm("big"),
            spent: life ? BASE_LIFE.reduce(0) { $0 + sm($1.key) } : nil,
            final: life ? sm("final") : nil,
            nw: l.last { $0["nw"] != nil }?["nw"],
            lastYm: l.last?.ym ?? y + "-12")
    }
}
