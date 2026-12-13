import Foundation
import UIKit
import UserNotifications

// MARK: - App services registry

/// Live objects the notification handlers need, also when iOS wakes the app in the background
/// for a notification button. Set once in `RoutineV3App.init`.
enum AppServices {
    static var store: Store?

    /// Work that needs the app open and unlocked (e.g. "Start focus" from a notification).
    private static var pending: [() -> Void] = []

    static func runWhenReady(_ action: @escaping () -> Void) {
        pending.append(action)
        flushPending()
    }

    /// Runs waiting work once the app is in front and not locked. Called again when the app
    /// becomes active and after unlocking.
    static func flushPending() {
        guard !pending.isEmpty, UIApplication.shared.applicationState == .active, !AppLock.shared.isLocked else { return }
        let run = pending
        pending = []
        // A moment for the root view (and the flows host) to be up after a cold launch.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { run.forEach { $0() } }
    }
}

extension Notification.Name {
    /// Posted when a notification button wants the Today tab in front (the root view listens).
    static let routineShowToday = Notification.Name("routineShowToday")
}

// MARK: - Reminders

/// A local notification as each block starts, and a short check-in as each work block ends.
/// Free Apple IDs can't send push notifications, but local ones planned by the app work.
/// iOS keeps at most 64 pending, so this plans today's remaining blocks and the next days up to
/// `maxPending`, and re-plans whenever the app opens or closes. On a rest day only the fitness
/// and rest blocks ping, and there are no check-ins.
///
/// Buttons (press and hold a notification):
/// - block start: "Start focus" (opens the app's focus setup, only for blocks with a focus
///   category) and "Snooze 10 min" (the same reminder once more, 10 minutes later);
/// - work block end: a text field that adds the typed number to the day (outreach, work,
///   brand, skill or build hours), without opening the app.
enum BlockReminders {
    static let key = "blockReminders"
    static let prefix = "block-"
    /// Snoozed copies. Not cleared by `refresh`, so re-planning never drops a snooze.
    static let snoozePrefix = "snooze-"
    /// Check-ins after work blocks (on by default while reminders are on).
    static let checkInsKey = "blockCheckIns"

    static var isOn: Bool { UserDefaults.standard.bool(forKey: key) }
    static var checkInsOn: Bool { UserDefaults.standard.object(forKey: checkInsKey) as? Bool ?? true }

    /// iOS keeps 64 pending notifications. This leaves room for the focus timer and snoozes.
    static let maxPending = 60

    enum Category {
        static let start = "block.start"            // Start focus + Snooze
        static let startPlain = "block.start.plain" // Snooze (meals, rest, fitness)
        static let snoozed = "block.snoozed"        // Start focus (a snooze happens once)
        static let logCount = "block.log.count"
        static let logHours = "block.log.hours"
    }
    enum Action {
        static let focus = "block.focus"
        static let snooze = "block.snooze"
        static let log = "block.log"
    }

    // MARK: on / off

    /// Turns reminders on (asking for permission the first time) or off. `done` gets the new state.
    static func setOn(_ on: Bool, store: Store, done: @escaping (Bool) -> Void) {
        guard on else {
            UserDefaults.standard.set(false, forKey: key)
            refresh(store)
            done(false)
            return
        }
        AppLock.shared.duringSystemPrompt(true)
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { ok, _ in
            DispatchQueue.main.async {
                AppLock.shared.duringSystemPrompt(false)
                UserDefaults.standard.set(ok, forKey: key)
                refresh(store)
                done(ok)
            }
        }
    }

    static func setCheckIns(_ on: Bool, store: Store) {
        UserDefaults.standard.set(on, forKey: checkInsKey)
        refresh(store)
    }

    /// The buttons on block notifications. Registered once at launch (NotificationPresenter).
    static func registerCategories() {
        let focus = UNNotificationAction(identifier: Action.focus, title: "Start focus", options: [.foreground],
                                         icon: UNNotificationActionIcon(systemImageName: "play.fill"))
        let snooze = UNNotificationAction(identifier: Action.snooze, title: "Snooze 10 min", options: [],
                                          icon: UNNotificationActionIcon(systemImageName: "clock.arrow.circlepath"))
        func log(_ placeholder: String) -> UNTextInputNotificationAction {
            UNTextInputNotificationAction(identifier: Action.log, title: "Log it", options: [.authenticationRequired],
                                          icon: UNNotificationActionIcon(systemImageName: "plus.circle"),
                                          textInputButtonTitle: "Add", textInputPlaceholder: placeholder)
        }
        UNUserNotificationCenter.current().setNotificationCategories([
            UNNotificationCategory(identifier: Category.start, actions: [focus, snooze], intentIdentifiers: []),
            UNNotificationCategory(identifier: Category.startPlain, actions: [snooze], intentIdentifiers: []),
            UNNotificationCategory(identifier: Category.snoozed, actions: [focus], intentIdentifiers: []),
            UNNotificationCategory(identifier: Category.logCount, actions: [log("Number, e.g. 30")], intentIdentifiers: []),
            UNNotificationCategory(identifier: Category.logHours, actions: [log("Hours, e.g. 1.5 or 90 min")], intentIdentifiers: []),
        ])
    }

    // MARK: planning

    /// Clears the planned block reminders and plans them again from the current data.
    static func refresh(_ store: Store, completion: (() -> Void)? = nil) {
        let reqs = isOn ? plan(store).map(\.request) : []
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { pending in
            let old = pending.map(\.identifier).filter { $0.hasPrefix(prefix) }
            let room = max(0, maxPending - (pending.count - old.count))
            center.removePendingNotificationRequests(withIdentifiers: old)
            // Nearest first: when 4 days don't fit, the far end is dropped (re-planned on the next open).
            for r in reqs.prefix(room) { center.add(r) }
            if let completion { DispatchQueue.main.async(execute: completion) }
        }
    }

    /// The next block reminder, for the card's status line.
    static func next(_ store: Store) -> (title: String, at: Date)? {
        plan(store, days: 2).first { !$0.isCheckIn }.map { ($0.block.t, $0.at) }
    }

    /// What a work block's end-of-block check-in asks and which day field it adds to.
    struct CheckIn {
        let field: String
        let question: String
        let hours: Bool
    }

    /// Outreach → people reached; client work → work hours; brand blocks → brand hours;
    /// learn → skill hours; creative hour → build hours. Other blocks have no check-in.
    static func checkIn(for b: RoutineBlock) -> CheckIn? {
        switch (b.k, b.id) {
        case ("outreach", _): return CheckIn(field: "out", question: "How many people did you reach?", hours: false)
        case ("client", let id) where id.hasPrefix("client"):
            return CheckIn(field: "work", question: "Hours of client work?", hours: true)
        case ("brand", _): return CheckIn(field: "brand", question: "Brand hours?", hours: true)
        case ("learn", "learn"): return CheckIn(field: "skill", question: "Skill hours?", hours: true)
        case ("learn", "create"): return CheckIn(field: "build", question: "Build hours?", hours: true)
        default: return nil
        }
    }
    /// Fields a check-in may add to (guards the handler against anything else).
    private static let loggable: Set<String> = ["out", "work", "brand", "skill", "build"]

    private struct Planned {
        let block: RoutineBlock
        let at: Date
        let isCheckIn: Bool
        let request: UNNotificationRequest
    }

    private static func plan(_ store: Store, days: Int = 4) -> [Planned] {
        let now = Date(), today = Dates.todayKey()
        var out: [Planned] = []
        for off in 0..<days {
            let k = Dates.add(today, off)
            let d = store.day(k)
            let sh = Int(d.n("shift")), rest = store.isRest(k)
            let midnight = Dates.parse(k)
            func date(_ m: Int) -> Date { midnight.addingTimeInterval(Double((m + sh) * 60)) }
            let blocks = dayBlocks(k)

            // Block starts
            for b in blocks {
                if rest && b.k != "fitness" && b.k != "rest" { continue }
                let at = date(b.s)
                guard at > now.addingTimeInterval(5) else { continue }
                let c = UNMutableNotificationContent()
                c.title = b.pingTitle
                let focus = d["focus"]?[b.id]?.string
                c.body = "\(Dates.fmt12(b.s + sh)) – \(Dates.fmt12(b.e + sh)) · " + (focus ?? b.d)
                c.sound = .default
                c.threadIdentifier = "blocks"
                var info: [String: Any] = ["day": k, "block": b.id]
                if let cat = focusCategory(for: b) {
                    info["cat"] = cat
                    c.categoryIdentifier = Category.start
                } else {
                    c.categoryIdentifier = Category.startPlain
                }
                c.userInfo = info
                out.append(Planned(block: b, at: at, isCheckIn: false,
                                   request: request("\(prefix)\(k)-\(b.id)", c, at)))
            }

            // Work block check-ins: back-to-back blocks that log the same field share one (Record + Edit).
            guard !rest, checkInsOn else { continue }
            var runs: [(first: RoutineBlock, last: RoutineBlock, ci: CheckIn)] = []
            for b in blocks {
                guard let ci = checkIn(for: b) else { continue }
                if let r = runs.last, r.ci.field == ci.field, r.last.e == b.s {
                    runs[runs.count - 1].last = b
                } else {
                    runs.append((b, b, ci))
                }
            }
            for r in runs {
                let at = date(r.last.e)
                guard at > now.addingTimeInterval(5) else { continue }
                let name = r.first.id == r.last.id ? r.first.t : "\(r.first.t) + \(r.last.t)"
                let c = UNMutableNotificationContent()
                c.title = r.ci.question
                c.body = "\(name) · \(Dates.fmt12(r.first.s + sh)) – \(Dates.fmt12(r.last.e + sh)). Press and hold to log it."
                c.sound = .default
                c.threadIdentifier = "checkins"
                c.categoryIdentifier = r.ci.hours ? Category.logHours : Category.logCount
                c.userInfo = ["day": k, "block": r.last.id, "field": r.ci.field, "hours": r.ci.hours]
                out.append(Planned(block: r.last, at: at, isCheckIn: true,
                                   request: request("\(prefix)\(k)-\(r.last.id)-log", c, at)))
            }
        }
        return out.sorted { $0.at < $1.at }
    }

    private static func request(_ id: String, _ c: UNNotificationContent, _ at: Date) -> UNNotificationRequest {
        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: at)
        return UNNotificationRequest(identifier: id, content: c,
                                     trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false))
    }

    // MARK: notification buttons

    /// Handles a tapped notification button. `done` runs when the work (and saving) is finished.
    static func handle(_ response: UNNotificationResponse, done: @escaping () -> Void) {
        let req = response.notification.request
        guard req.identifier.hasPrefix(prefix) || req.identifier.hasPrefix(snoozePrefix) else { done(); return }
        let info = req.content.userInfo
        let day = info["day"] as? String ?? Dates.todayKey()

        switch response.actionIdentifier {
        case Action.focus:
            let cat = info["cat"] as? String
            AppServices.runWhenReady {
                NotificationCenter.default.post(name: .routineShowToday, object: nil)
                Flows.shared.openFocus(dayKey: day, category: cat)
            }
            done()

        case Action.snooze:
            snooze(req) {
                if let store = AppServices.store { refresh(store, completion: done) } else { done() }
            }

        case Action.log:
            guard let text = (response as? UNTextInputNotificationResponse)?.userText,
                  let field = info["field"] as? String, loggable.contains(field),
                  let store = AppServices.store,
                  let n = parse(text, hours: info["hours"] as? Bool ?? true) else { done(); return }
            let cur = store.num(day, field) ?? 0
            let new = field == "out" ? cur + n : ((cur + n) * 100).rounded() / 100
            store.setNum(day, field, new)
            store.saveNow()               // the app may go straight back to sleep
            WidgetSync.update(store)
            refresh(store, completion: done)

        default:
            done()
        }
    }

    /// The same reminder once more in 10 minutes (the copy has no Snooze button).
    private static func snooze(_ req: UNNotificationRequest, then: @escaping () -> Void) {
        guard let c = req.content.mutableCopy() as? UNMutableNotificationContent else { then(); return }
        c.categoryIdentifier = c.userInfo["cat"] != nil ? Category.snoozed : ""
        let base = req.identifier.hasPrefix(snoozePrefix) ? String(req.identifier.dropFirst(snoozePrefix.count)) : req.identifier
        let r = UNNotificationRequest(identifier: snoozePrefix + base, content: c,
                                      trigger: UNTimeIntervalNotificationTrigger(timeInterval: 600, repeats: false))
        UNUserNotificationCenter.current().add(r) { _ in DispatchQueue.main.async(execute: then) }
    }

    /// Reads a typed answer. Counts: the first whole number ("30", "30 people").
    /// Hours: "1.5", "1,5", "2h", "90 min", "1:30", "1h 30"; a bare number over 16 is minutes ("45").
    /// Nil (ignored) when unreadable,
    /// zero, negative or out of range; never subtracts.
    static func parse(_ raw: String, hours: Bool) -> Double? {
        let s = raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        guard !s.isEmpty else { return nil }

        func number(_ t: Substring) -> (Double, Substring)? {
            var digits = "", i = t.startIndex, dot = false
            while i < t.endIndex, t[i].isASCII, t[i].isNumber || (t[i] == "." && !dot) {
                if t[i] == "." { dot = true }
                digits.append(t[i]); i = t.index(after: i)
            }
            guard let v = Double(digits) else { return nil }
            return (v, t[i...].drop { $0 == " " })
        }

        if !hours {
            guard let start = s.firstIndex(where: { $0.isASCII && $0.isNumber }),
                  !s[..<start].contains("-"),
                  let v = number(s[start...])?.0 else { return nil }
            let n = v.rounded()
            return n >= 1 && n <= 1000 ? n : nil
        }

        var h: Double?
        let t = Substring(s.hasPrefix("+") ? String(s.dropFirst()) : s)
        if let colon = t.firstIndex(of: ":") {                         // 1:30
            if let hh = Double(t[..<colon]), let mm = Double(t[t.index(after: colon)...]), mm < 60 { h = hh + mm / 60 }
        } else if let first = number(t) {
            let v = first.0, rest = first.1
            if rest.isEmpty {
                h = v > 16 && v <= 600 ? v / 60 : v                    // "45": nobody works 45 h, so minutes
            } else if rest.hasPrefix("m") {                            // 90 min
                h = v / 60
            } else if rest.hasPrefix("h") {                            // 2h, 2 hours, 1h 30, 1h30m
                let after = rest.drop { $0.isLetter }.drop { $0 == " " }
                if after.isEmpty { h = v }
                else if let mins = number(after), mins.1.isEmpty || mins.1.hasPrefix("m") { h = v + mins.0 / 60 }
            }
        }
        guard let h, h > 0, h <= 16 else { return nil }
        return (h * 100).rounded() / 100
    }
}

// MARK: - Presenter

/// Shows block reminders as banners even while the app is open, and handles their buttons.
/// Other notifications (the focus timer) keep their old behaviour: no banner while the app is in front.
final class NotificationPresenter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationPresenter()

    override init() {
        super.init()
        BlockReminders.registerCategories()
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        let id = notification.request.identifier
        done(id.hasPrefix(BlockReminders.prefix) || id.hasPrefix(BlockReminders.snoozePrefix) ? [.banner, .list, .sound] : [])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler done: @escaping () -> Void) {
        DispatchQueue.main.async { BlockReminders.handle(response, done: done) }
    }
}
