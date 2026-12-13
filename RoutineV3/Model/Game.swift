import Foundation

// Game logic ported 1:1 from Routine V2 (see docs/V2-SPEC.md §4). Keep formulas identical
// so scores, streaks and XP match V2 for the same data.

let START_DAY = "2026-11-01"

// MARK: - Day-object helpers

extension Dictionary where Key == String, Value == JSONValue {
    /// Numeric field, 0 when missing (JS `+d[k]||0`).
    func n(_ k: String) -> Double { self[k]?.double ?? 0 }
    /// String field or nil.
    func s(_ k: String) -> String? { self[k]?.string }
    /// JS `d[k]!==undefined && d[k]!==''`.
    func has(_ k: String) -> Bool {
        guard let v = self[k] else { return false }
        if case .null = v { return false }
        if case .string(let s) = v, s.isEmpty { return false }
        return true
    }
    var prio: [(t: String, done: Bool)] {
        let arr = self["prio"]?.array ?? []
        return (0..<3).map { i in
            guard i < arr.count, let o = arr[i].object else { return ("", false) }
            return (o["t"]?.string ?? "", o["done"]?.bool ?? false)
        }
    }
}

// MARK: - Score parts

struct ScorePart: Identifiable {
    let id: String
    let title: String
    let pts: Double
    var pen = false
}

let SCORE_PARTS: [ScorePart] = [
    .init(id: "prio", title: "Top 3 priorities", pts: 25),
    .init(id: "work", title: "Work", pts: 25),
    .init(id: "earn", title: "Value created", pts: 15),
    .init(id: "out", title: "Client outreach", pts: 10),
    .init(id: "brand", title: "Personal brand", pts: 10),
    .init(id: "wo", title: "Workout", pts: 10),
    .init(id: "grow", title: "Learn, build, read", pts: 5),
    .init(id: "scr", title: "Screen time under limit", pts: 5, pen: true),
]

let ATK_NAME: [String: String] = ["prio": "Top 3", "work": "Deep work", "earn": "Value", "brand": "Brand",
                                  "out": "Outreach", "grow": "Learn", "wo": "Workout", "scr": "Shield"]
/// Attack grid order (4×2).
let ATK_ORDER = ["prio", "work", "earn", "out", "brand", "wo", "grow", "scr"]

struct PartResult { let r: Double; let got: Double; let left: Double }

let TIERS: [(min: Int, rank: String, name: String)] = [
    (80, "S", "Hyper productive"), (60, "A", "Productive"), (40, "B", "Average"),
    (20, "C", "Non-productive"), (0, "D", "Wasted"),
]
func tierOf(_ s: Int) -> (min: Int, rank: String, name: String) { TIERS.first { s >= $0.min } ?? TIERS[4] }
func rankOf(_ s: Int) -> String { tierOf(s).rank }
func tierName(_ s: Int) -> String { tierOf(s).name }

let LV_TITLES: [(Int, String)] = [(1, "Rookie"), (3, "Grinder"), (5, "Closer"), (8, "Operator"), (12, "AI Operator"),
                                  (16, "Builder"), (20, "AI Business Builder"), (25, "Empire Mode"), (30, "Legend")]
func lvTitle(_ n: Int) -> String { var t = "Rookie"; for x in LV_TITLES where n >= x.0 { t = x.1 }; return t }
func lvNeed(_ n: Int) -> Int { 150 + 50 * (n - 1) }
let BOSS_XP = 150, SRANK_XP = 25

struct Monster { let name: String; let tag: String; let color: UInt32 }
let MONS: [Monster] = [
    .init(name: "Doomscroll", tag: "Feeds on every scroll. Starve it.", color: 0xE8604C),
    .init(name: "Captain Snooze", tag: "Wins every late start.", color: 0x6F8FB8),
    .init(name: "The Excuse", tag: "Always has a reason. You have a plan.", color: 0x79A55A),
    .init(name: "Distraction", tag: "Ten tabs, zero progress.", color: 0xE8A23B),
    .init(name: "Busy Work", tag: "Looks like work. Is not P1.", color: 0x8F8C7A),
]
let BOSSES: [(String, String)] = [
    ("The Scroll Monster", "Feeds on every hour over your screen limit."),
    ("Captain Snooze", "Wins every morning you start late."),
    ("The Comfort Zone", "Hates outreach and hard first blocks."),
    ("Busy Work", "Looks like progress. Is not P1."),
]

struct Trophy { let id: String; let t: String; let d: String; let goal: Double; let cur: (GameState) -> Double }
let TROPHIES: [Trophy] = [
    .init(id: "first", t: "First Blood", d: "Score 70+ in a day", goal: 70) { Double($0.bestDay) },
    .init(id: "srank", t: "Hyper Productive", d: "Score 80+ in a day", goal: 80) { Double($0.bestDay) },
    .init(id: "perfect", t: "Perfect 100", d: "A flawless day", goal: 100) { Double($0.bestDay) },
    .init(id: "s3", t: "3-Day Spark", d: "3-day streak", goal: 3) { Double($0.streak.best) },
    .init(id: "s7", t: "Week Warrior", d: "7-day streak", goal: 7) { Double($0.streak.best) },
    .init(id: "s14", t: "Fortnight Force", d: "14-day streak", goal: 14) { Double($0.streak.best) },
    .init(id: "s30", t: "Iron Month", d: "30-day streak", goal: 30) { Double($0.streak.best) },
    .init(id: "p1", t: "P1 Assassin", d: "Finish P1 on 7 days", goal: 7) { Double($0.st.p1) },
    .init(id: "p1b", t: "P1 Machine", d: "Finish P1 on 30 days", goal: 30) { Double($0.st.p1) },
    .init(id: "boss1", t: "Boss Slayer", d: "Defeat a weekly boss", goal: 1) { Double($0.bosses) },
    .init(id: "boss4", t: "Boss Hunter", d: "Defeat 4 weekly bosses", goal: 4) { Double($0.bosses) },
    .init(id: "scr7", t: "Scroll Slayer", d: "7 days under screen limit", goal: 7) { Double($0.st.under) },
    .init(id: "wo10", t: "Iron Habit", d: "10 workouts", goal: 10) { Double($0.st.wo) },
    .init(id: "wo50", t: "Built Different", d: "50 workouts", goal: 50) { Double($0.st.wo) },
    .init(id: "urge25", t: "Urge Slayer", d: "Resist 25 urges to scroll", goal: 25) { $0.st.urges },
    .init(id: "out100", t: "Rainmaker", d: "100 outreach sent", goal: 100) { $0.st.out },
    .init(id: "work100", t: "Deep Work 100", d: "100 work hours", goal: 100) { floor($0.st.work) },
    .init(id: "posts30", t: "Creator Mode", d: "30 posts published", goal: 30) { $0.st.posts },
    .init(id: "read300", t: "Bookworm", d: "300 pages read", goal: 300) { $0.st.read },
    .init(id: "early5", t: "5 AM Club", d: "Up by 6:00 on 5 days", goal: 5) { Double($0.st.early) },
    .init(id: "fuel7", t: "Fueled", d: "7 days hitting calories + protein", goal: 7) { Double($0.st.fuel) },
    .init(id: "pay1", t: "Paid", d: "Log a client payment", goal: 1) { Double($0.st.pays) },
    .init(id: "m5k", t: "$5K Month", d: "Receive $5,000 in a month", goal: 5000) { $0.st.maxMonth },
    .init(id: "lv5", t: "Level 5", d: "Reach level 5", goal: 5) { Double($0.level) },
    .init(id: "lv10", t: "Level 10", d: "Reach level 10", goal: 10) { Double($0.level) },
]

struct TrophyState: Identifiable { let id: String; let t: String; let d: String; let cur: Double; let goal: Double; var on: Bool { cur >= goal } }

struct LifeStats {
    var wo = 0, under = 0, p1 = 0, early = 0, fuel = 0, pays = 0
    var out = 0.0, work = 0.0, read = 0.0, posts = 0.0, urges = 0.0, maxMonth = 0.0
}

struct WeekBoss {
    let name: String, tag: String
    let hp: Int, dmg: Int, heal: Int, net: Int
    let left: Int
    var defeated: Bool { net >= hp }
}

struct GameState {
    var xp = 0, today = 0, mult = 1.0, bosses = 0, bestDay = 0, sDays = 0, perfect = 0
    var level = 1, into = 0, need = 150, total = 0, prevRun = 0
    var st = LifeStats()
    var streak = (cur: 0, best: 0)
    var boss: WeekBoss?
    var trophies: [TrophyState] = []
}

// MARK: - Store game API

extension Store {
    var keep: Double { setting("keep") }

    func ratio(_ d: JSONObject, _ k: String) -> Double {
        let tg = setting(k)
        return tg != 0 ? min(1, d.n(k) / tg) : (d.n(k) > 0 ? 1 : 0)
    }

    /// 0–100, or nil when no priority has text. Weights P1/P2/P3 = 50/30/20.
    func prioScore(_ d: JSONObject) -> Int? {
        let p = d.prio
        guard p.contains(where: { !$0.t.isEmpty }) else { return nil }
        let w = [50.0, 30, 20]; var s = 0.0, tot = 0.0
        for i in 0..<3 where !p[i].t.isEmpty { tot += w[i]; if p[i].done { s += w[i] } }
        return tot > 0 ? Int(s.rounded()) : nil
    }

    func screenLimit(_ d: JSONObject) -> Double {
        let l = d.n("scrLim"); return l != 0 ? l : setting("scr")
    }

    func partF(_ id: String, _ d: JSONObject) -> Double {
        switch id {
        case "prio": return Double(prioScore(d) ?? 0) / 100
        case "work": return max(ratio(d, "work"), min(1, (d.n("vMe") + d.n("vTeam")) / (setting("vids") == 0 ? 4 : setting("vids"))))
        case "earn", "out", "brand": return ratio(d, id)
        case "wo":
            guard d.n("wo") >= 1 else { return 0 }
            let wm = setting("woMin") == 0 ? 45 : setting("woMin")
            return d.n("woMin") > 0 ? min(1, d.n("woMin") / wm) : 1
        case "grow":
            let tg = setting("skill") == 0 ? 1 : setting("skill")
            return min(1, (d.n("skill") + d.n("build")) / tg) * 0.6 + ratio(d, "read") * 0.4
        case "scr":
            if !d.has("scr") { return 1 }
            return d.n("scr") <= screenLimit(d) ? 1 : 0
        default: return 0
        }
    }

    func part(_ c: ScorePart, _ d: JSONObject) -> PartResult {
        let r = max(0, min(1, partF(c.id, d)))
        if c.pen { return PartResult(r: r, got: r >= 1 ? 0 : -c.pts, left: 0) }
        return PartResult(r: r, got: (c.pts * r * 10).rounded() / 10, left: c.pts * (1 - r))
    }

    func why(_ id: String, _ d: JSONObject) -> String {
        let vids = setting("vids") == 0 ? 4 : setting("vids")
        switch id {
        case "prio":
            let pr = d.prio.filter { !$0.t.isEmpty }
            return pr.isEmpty ? "Not set. Write your Top 3 to unlock 25 points"
                : "\(pr.filter { $0.done }.count) of \(pr.count) done · P1 is worth half"
        case "work":
            return "\(fmtNum(d.n("work"), 2))h of \(fmtNum(setting("work"), 2))h, or \(fmtNum(d.n("vMe") + d.n("vTeam"))) of \(fmtNum(vids)) videos (you + team): whichever is higher"
        case "earn": return "\(money(d.n("earn"))) of \(money(setting("earn")))"
        case "out": return "\(fmtNum(d.n("out"))) of \(fmtNum(setting("out")))"
        case "brand": return "\(fmtNum(d.n("brand"), 2))h of \(fmtNum(setting("brand"), 2))h · posts are tracked in Brand, not scored"
        case "wo":
            let wm = setting("woMin") == 0 ? 45 : setting("woMin")
            if d.n("wo") >= 1 { return d.n("woMin") > 0 ? "\(Int(d.n("woMin"))) min · full points at \(Int(wm)) min" : "Done · add minutes" }
            return "Not done yet"
        case "grow":
            return "\(fmtNum(d.n("skill"), 2))h learning + \(fmtNum(d.n("build"), 2))h building of \(fmtNum(setting("skill"), 2))h · \(fmtNum(d.n("read"))) of \(fmtNum(setting("read"))) pages"
        case "scr":
            if !d.has("scr") { return "No penalty unless you go over your limit" }
            let lim = screenLimit(d), over = d.n("scr") > lim
            return "\(fmtNum(d.n("scr"), 2))h of \(fmtNum(lim, 2))h max" + (over ? " · over the limit, −5" : " · safe")
        default: return ""
        }
    }

    func hasAny(_ d: JSONObject) -> Bool {
        prioScore(d) != nil || ["work", "earn", "brand", "posts", "out", "skill", "build", "read", "wo", "scr"].contains { d.has($0) }
    }

    /// Day score 0–100, nil = not played.
    func score(_ k: String) -> Int? {
        guard let d = data.days[k], hasAny(d) else { return nil }
        let s = SCORE_PARTS.reduce(0.0) { $0 + part($1, d).got }
        return max(0, min(100, Int(s.rounded())))
    }

    func isRest(_ k: String) -> Bool { data.days[k]?["rest"]?.bool ?? false }
    func kept(_ k: String) -> Bool {
        if isRest(k) { return true }
        guard let s = score(k) else { return false }
        return Double(s) >= keep
    }

    /// Mon–Sun week containing k.
    func weekKeys(_ k: String) -> [String] {
        let off = (Dates.weekday(k) + 6) % 7, st = Dates.add(k, -off)
        return (0..<7).map { Dates.add(st, $0) }
    }
    func restInWeek(_ k: String) -> String? { weekKeys(k).first { $0 != k && isRest($0) } }

    func streaks() -> (cur: Int, best: Int) {
        let t = Dates.todayKey()
        var cur = 0, k = kept(t) ? t : Dates.add(t, -1)
        while kept(k) && cur < 4000 { cur += 1; k = Dates.add(k, -1) }
        var best = 0, run = 0; var prev: String?
        for x in loggedKeys {
            if kept(x) {
                run = (prev != nil && Dates.add(prev!, 1) == x && kept(prev!)) ? run + 1 : 1
                best = max(best, run)
            }
            prev = x
        }
        return (cur, max(best, cur))
    }

    func fuelOk(_ d: JSONObject) -> Bool { d.n("kcal") >= setting("kcal") * 0.95 && d.n("pro") >= setting("pro") }

    func weekStat(_ mon: String, _ t: String) -> WeekBoss {
        let ks = weekKeys(mon), hp = Int((keep == 0 ? 70 : keep) * 6)
        var dmg = 0, heal = 0
        for k in ks where k <= t {
            guard let d = data.days[k] else { continue }
            dmg += score(k) ?? 0
            if d.has("scr") && d.n("scr") > setting("scr") { heal += Int(((d.n("scr") - setting("scr")) * 10).rounded()) }
        }
        let net = max(0, dmg - heal)
        let w = Int((Dates.parse(mon).timeIntervalSince1970 * 1000 / 6048e5).rounded())
        let b = BOSSES[abs(w) % BOSSES.count]
        return WeekBoss(name: b.0, tag: b.1, hp: hp, dmg: dmg, heal: heal, net: net, left: ks.filter { $0 >= t }.count)
    }

    func game() -> GameState {
        let t = Dates.todayKey()
        let keys = loggedKeys.filter { $0 <= t }
        var g = GameState()
        var st = LifeStats()
        var months: [String: Double] = [:]
        var run = 0
        let first = keys.first ?? t
        var k = first, n = 0
        while k <= t && n < 2000 {
            n += 1
            let d = data.days[k]
            let s = d != nil ? (score(k) ?? 0) : 0
            let kp = kept(k)
            let prev = run
            run = kp ? run + 1 : 0
            let mult = kp ? 1 + Double(min(run - 1, 10)) * 0.05 : 1
            let xp = Int((Double(s) * mult).rounded()) + (s >= 80 ? SRANK_XP : 0) + Int(min(10, (d?.n("urges") ?? 0) * 2))
            g.xp += xp
            if k == t { g.today = xp; g.mult = 1 + Double(min(prev, 10)) * 0.05; g.prevRun = prev }
            if s > g.bestDay { g.bestDay = s }
            if s >= 80 { g.sDays += 1 }
            if s >= 100 { g.perfect += 1 }
            if let d {
                st.urges += d.n("urges")
                if d.n("wo") >= 1 { st.wo += 1 }
                st.out += d.n("out"); st.work += d.n("work"); st.read += d.n("read"); st.posts += d.n("posts")
                if d.has("scr") && d.n("scr") <= setting("scr") { st.under += 1 }
                let p = d.prio; if !p[0].t.isEmpty && p[0].done { st.p1 += 1 }
                if let w = d.s("wake"), w >= "03:00", w <= "06:00" { st.early += 1 }
                if fuelOk(d) { st.fuel += 1 }
                for e in d["pay"]?.array ?? [] { st.pays += 1; months[String(k.prefix(7)), default: 0] += e["a"]?.double ?? 0 }
            }
            k = Dates.add(k, 1)
        }
        st.maxMonth = months.values.max() ?? 0
        var mon = weekKeys(first)[0]; let curMon = weekKeys(t)[0]; n = 0
        while mon <= curMon && n < 400 {
            n += 1
            let w = weekStat(mon, t)
            if w.defeated { g.bosses += 1; g.xp += BOSS_XP }
            if mon == curMon { g.boss = w }
            mon = Dates.add(mon, 7)
        }
        g.total = g.xp
        var lv = 1, rem = g.xp
        while rem >= lvNeed(lv) { rem -= lvNeed(lv); lv += 1 }
        g.level = lv; g.into = rem; g.need = lvNeed(lv); g.st = st; g.streak = streaks()
        g.trophies = TROPHIES.map { x in TrophyState(id: x.id, t: x.t, d: x.d, cur: min(x.goal, x.cur(g)), goal: x.goal) }
        return g
    }

    // MARK: monsters

    func monIdx(_ k: String) -> Int {
        let days = Int((Dates.parse(k).timeIntervalSince1970 / 86400).rounded())
        return ((days % 5) + 5) % 5
    }

    // MARK: money, followers, weight

    func money(_ v: Double) -> String {
        currency + fmtInt(v.rounded())
    }
    func recvOf(_ keys: [String]) -> Double {
        keys.reduce(0) { s, k in s + (data.days[k]?["pay"]?.array ?? []).reduce(0) { $0 + ($1["a"]?.double ?? 0) } }
    }
    func expOf(_ keys: [String], _ cat: String? = nil) -> Double {
        keys.reduce(0) { s, k in
            s + (data.days[k]?["exp"]?.array ?? []).filter { cat == nil || $0["c"]?.string == cat }.reduce(0) { $0 + ($1["a"]?.double ?? 0) }
        }
    }
    func fol(_ p: String, _ k: String) -> Double? {
        for x in loggedKeys.reversed() where x <= k {
            if let o = data.days[x]?["soc"]?[p]?.object, o.has("f") { return o.n("f") }
        }
        return nil
    }
    func folTotal(_ k: String) -> Double? {
        var t = 0.0, any = false
        for p in PLATFORMS { if let v = fol(p.k, k) { t += v; any = true } }
        return any ? t : nil
    }
    func kgSeries() -> [(String, Double)] { loggedKeys.compactMap { k in let v = data.days[k]?.n("kg") ?? 0; return v > 0 ? (k, v) : nil } }
    func kgAt(_ k: String) -> Double? { kgSeries().last { $0.0 <= k }?.1 }

    func sleepHrs(_ d: JSONObject?) -> Double? {
        guard let d, let a = Dates.minutes(d.s("sleep")), let b = Dates.minutes(d.s("wake")) else { return nil }
        var m = b - a; if m <= 0 { m += 1440 }
        return (Double(m) / 6).rounded() / 10
    }

    func rangeKeys(_ a: String, _ b: String) -> [String] {
        var o: [String] = []; var k = a
        while k <= b && o.count < 3700 { o.append(k); k = Dates.add(k, 1) }
        return o
    }
    func monthStart(_ k: String) -> String { String(k.prefix(7)) + "-01" }

    struct Goal6 { let id: String; let title: String; let p: Double; let value: String; let left: String; let color: UInt32 }
    func goals6() -> [Goal6] {
        let t = Dates.todayKey(), recv = recvOf(rangeKeys(monthStart(t), t))
        let fol = folTotal(t) ?? 0, kg = kgAt(t)
        let k0 = setting("kg0") == 0 ? 65 : setting("kg0"), gk = setting("gKg") == 0 ? 70 : setting("gKg")
        let gm = setting("gMoney") == 0 ? 10000 : setting("gMoney"), gf = setting("gFol") == 0 ? 100000 : setting("gFol")
        let mName = Dates.monthShort(t)
        return [
            Goal6(id: "m", title: "$" + kfmt(gm) + "/mo", p: min(1, recv / gm), value: "$" + kfmt(recv),
                  left: mName + (recv >= gm ? " goal hit" : " received"), color: 0x5ED38E),
            Goal6(id: "f", title: kfmt(gf) + " fans", p: min(1, fol / gf), value: kfmt(fol),
                  left: kfmt(max(0, gf - fol)) + " to go", color: 0xFF7A59),
            Goal6(id: "k", title: fmtNum(gk) + " kg", p: kg == nil ? 0 : max(0, min(1, (kg! - k0) / (gk - k0))),
                  value: kg == nil ? "–" : fmtNum(kg!) + " kg",
                  left: kg == nil ? "from \(fmtNum(k0)) kg" : (kg! >= gk ? "goal reached" : fmtNum(gk - kg!) + " kg to go"), color: 0x5ED38E),
        ]
    }

    // MARK: hero stats (Base)

    struct HeroStat: Identifiable { let id: String; let name: String; let desc: String; let lv: Int; let p: Double; let sub: String; let color: UInt32 }
    func statLv(_ v: Double, _ u: Double) -> (lv: Int, p: Double) {
        var n = 0.0
        while u * (n + 1) * (n + 2) / 2 <= v && n < 99 { n += 1 }
        let lo = u * n * (n + 1) / 2
        return (Int(n) + 1, min(1, (v - lo) / (u * (n + 1))))
    }
    func heroStats() -> [HeroStat] {
        var work = 0.0, earn = 0.0, brand = 0.0, posts = 0.0, wo = 0.0, fuel = 0.0, skill = 0.0, build = 0.0, read = 0.0, disc = 0.0
        for (_, d) in data.days {
            work += d.n("work"); earn += d.n("earn"); brand += d.n("brand"); posts += d.n("posts")
            if d.n("wo") >= 1 { wo += 1 }
            if fuelOk(d) { fuel += 1 }
            skill += d.n("skill"); build += d.n("build"); read += d.n("read")
            if d.has("scr") && d.n("scr") <= setting("scr") { disc += 1 }
        }
        let recv = recvOf(loggedKeys)
        func mk(_ id: String, _ name: String, _ desc: String, _ v: Double, _ u: Double, _ sub: String, _ c: UInt32) -> HeroStat {
            let s = statLv(v, u); return HeroStat(id: id, name: name, desc: desc, lv: s.lv, p: s.p, sub: sub, color: c)
        }
        return [
            mk("focus", "Focus", "Work hours", work, 10, fmtNum(work) + "h", 0xFFD21F),
            mk("wealth", "Wealth", "Value created + received", earn + recv, 250, money(earn + recv), 0x5ED38E),
            mk("influence", "Influence", "Brand hours ×2 + posts", 2 * brand + posts, 4, "\(fmtNum(brand))h · \(Int(posts)) posts", 0xFF7A59),
            mk("strength", "Strength", "Workouts + fuel days", wo + 0.5 * fuel, 3, "\(Int(wo)) workouts", 0x5ED38E),
            mk("wisdom", "Wisdom", "Learning + building + pages", skill + build + read / 20, 4, "\(fmtNum(skill + build))h · \(Int(read)) pages", 0x7CC4FF),
        ]
    }
}

struct Platform { let k: String; let t: String; let c: UInt32 }
let PLATFORMS: [Platform] = [
    .init(k: "ig", t: "Instagram", c: 0xFF7A59), .init(k: "yt", t: "YouTube", c: 0xEF5350),
    .init(k: "li", t: "LinkedIn", c: 0x4FA3F7), .init(k: "fb", t: "Facebook", c: 0x7B9CF0),
    .init(k: "x", t: "X", c: 0xCFCFC4),
]

func fmtInt(_ v: Double) -> String {
    let f = NumberFormatter(); f.numberStyle = .decimal; f.locale = Locale(identifier: "en_US"); f.maximumFractionDigits = 0
    return f.string(from: NSNumber(value: v)) ?? String(Int(v))
}
func r1(_ v: Double) -> Double { (v * 10).rounded() / 10 }
/// Goal format: 1.2K, 100K, 1.5M
func kfmt(_ v: Double) -> String {
    if v >= 1e6 { return fmtNum(r1(v / 1e6)) + "M" }
    if v >= 1e3 { return (v >= 1e5 ? String(Int((v / 1e3).rounded())) : fmtNum(r1(v / 1e3))) + "K" }
    return String(Int(v.rounded()))
}
func gpct(_ p: Double) -> String { p > 0 && p < 0.01 ? String(format: "%.1f%%", p * 100) : "\(Int((p * 100).rounded()))%" }

extension Dates {
    static let monthNames = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
    /// "Dec"
    static func monthShort(_ k: String) -> String {
        let m = Int(k.split(separator: "-")[1]) ?? 1
        return String(monthNames[m - 1].prefix(3))
    }
    /// "December 2026"
    static func monthLong(_ ym: String) -> String {
        let p = ym.split(separator: "-").compactMap { Int($0) }
        return "\(monthNames[p[1] - 1]) \(p[0])"
    }
}
