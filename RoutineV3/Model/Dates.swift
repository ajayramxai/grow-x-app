import Foundation

/// Day keys are "YYYY-MM-DD". The app's day runs 4 AM to 4 AM (same as V2), so a late
/// night still counts toward the day you are in.
enum Dates {
    static let dayStartHour = 4
    static var cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = .current; return c }()

    static func key(_ d: Date) -> String {
        let c = cal.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
    static func parse(_ k: String) -> Date {
        let p = k.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return Date() }
        return cal.date(from: DateComponents(year: p[0], month: p[1], day: p[2]))!
    }
    static func todayKey(_ now: Date = Date()) -> String {
        key(now.addingTimeInterval(-Double(dayStartHour) * 3600))
    }
    static func add(_ k: String, _ n: Int) -> String { key(cal.date(byAdding: .day, value: n, to: parse(k))!) }
    static func diff(_ a: String, _ b: String) -> Int {
        cal.dateComponents([.day], from: parse(a), to: parse(b)).day ?? 0
    }

    static let dow = ["SUN", "MON", "TUE", "WED", "THU", "FRI", "SAT"]
    static let mon = ["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"]
    /// "TUE 9 DEC"
    static func nice(_ k: String) -> String {
        let d = parse(k), c = cal.dateComponents([.weekday, .day, .month], from: d)
        return "\(dow[c.weekday! - 1]) \(c.day!) \(mon[c.month! - 1])"
    }
    static func weekday(_ k: String) -> Int { cal.component(.weekday, from: parse(k)) - 1 } // 0 = Sun

    /// "HH:mm" -> minutes after midnight
    static func minutes(_ hhmm: String?) -> Int? {
        guard let s = hhmm else { return nil }
        let p = s.split(separator: ":").compactMap { Int($0) }
        return p.count == 2 ? p[0] * 60 + p[1] : nil
    }
    static func fmt12(_ m: Int) -> String {
        let mm = ((m % 1440) + 1440) % 1440
        var h = mm / 60; let ap = h >= 12 ? "PM" : "AM"; h = h % 12 == 0 ? 12 : h % 12
        return "\(h):" + String(format: "%02d", mm % 60) + " " + ap
    }
}
