import Foundation

// One insight line from your own history, shown under today's score. Plain rules, no AI: each rule
// splits your past played days into two groups (e.g. workout days vs the rest) and compares the
// average score. Only real differences count: at least 4 days in each group and 5+ points apart.
// The strongest few take turns, one per day.

extension Store {
    func insight(today: String = Dates.todayKey()) -> String? {
        let days: [(JSONObject, Int)] = loggedKeys.compactMap { k in
            guard k < today, !isRest(k), let s = score(k), let d = data.days[k] else { return nil }
            return (d, s)
        }
        guard days.count >= 10 else { return nil }

        typealias Rule = (test: (JSONObject) -> Bool?, line: (Int) -> String)
        let rules: [Rule] = [
            ({ d in d.s("wake").map { $0 <= "07:00" } },
             { "Days you're up by 7 AM score \($0) points higher." }),
            ({ d in d.n("wo") >= 1 },
             { "Workout days score \($0) points higher." }),
            ({ d in self.sleepHrs(d).map { $0 >= 7 } },
             { "After 7+ hours of sleep you score \($0) points higher." }),
            ({ d in d.has("scr") ? d.n("scr") <= self.screenLimit(d) : nil },
             { "Days under your screen limit score \($0) points higher." }),
            ({ d in d.prio[0].t.isEmpty ? nil : d.prio[0].done },
             { "When you finish P1, the day scores \($0) points higher." }),
            ({ d in d.n("work") >= 4 },
             { "4+ hours of deep work adds \($0) points to your day." }),
        ]

        var found: [(gap: Int, text: String)] = []
        for r in rules {
            var yes: [Int] = [], no: [Int] = []
            for (d, s) in days {
                guard let t = r.test(d) else { continue }
                if t { yes.append(s) } else { no.append(s) }
            }
            guard yes.count >= 4, no.count >= 4 else { continue }
            let gap = Int((Double(yes.reduce(0, +)) / Double(yes.count) - Double(no.reduce(0, +)) / Double(no.count)).rounded())
            if gap >= 5 { found.append((gap, r.line(gap))) }
        }
        guard !found.isEmpty else { return nil }
        let top = found.sorted { $0.gap > $1.gap }.prefix(3)
        let dayIndex = Int(Dates.parse(today).timeIntervalSince1970 / 86400)
        return top[top.index(top.startIndex, offsetBy: dayIndex % top.count)].text
    }
}
