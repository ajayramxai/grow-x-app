import Foundation
import HealthKit
import Observation

/// What the last Health fill did, for the settings row ("Last filled: sleep, workout · 9:12 AM").
@Observable
final class HealthSyncStatus {
    static let shared = HealthSyncStatus()
    private(set) var running = false
    private(set) var lastFilled: String?
    private(set) var lastFilledAt: Date?
    private(set) var lastCheckedAt: Date?

    private static let filledKey = "healthLastFilled", filledAtKey = "healthLastFilledAt", checkedKey = "healthLastChecked"

    private init() {
        let d = UserDefaults.standard
        lastFilled = d.string(forKey: Self.filledKey)
        lastFilledAt = d.object(forKey: Self.filledAtKey) as? Date
        lastCheckedAt = d.object(forKey: Self.checkedKey) as? Date
    }

    fileprivate func begin() { running = true }
    fileprivate func end(filled: [String]) {
        running = false
        let now = Date(), d = UserDefaults.standard
        lastCheckedAt = now
        d.set(now, forKey: Self.checkedKey)
        guard !filled.isEmpty else { return }
        lastFilled = filled.joined(separator: ", ")
        lastFilledAt = now
        d.set(lastFilled, forKey: Self.filledKey)
        d.set(now, forKey: Self.filledAtKey)
    }
}

/// Fills empty day fields from Apple Health, for today's and yesterday's plan days (4 AM days):
/// - `sleep` / `wake` ("HH:mm"): the main sleep of the night that ends on that day's morning
///   (bedtime the night before, wake-up that morning — same as the check-in's
///   "Slept at (last night)" / "Woke up");
/// - `wo` + `woMin` (+ `wtype` "Cardio" when every workout was cardio): workouts that started
///   between 4 AM and 4 AM, walks not counted;
/// - `kg`: the first weight of the day (1 decimal).
/// A field is only filled when it is empty, and only once per day, so a value you typed or
/// cleared is never changed. Reads only; nothing is written to Health.
enum HealthSync {
    static let key = "healthFill"
    static var isOn: Bool { UserDefaults.standard.bool(forKey: key) }
    static var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }
    static let status = HealthSyncStatus.shared

    private static let hk = HKHealthStore()
    private static var readTypes: Set<HKObjectType> {
        [HKCategoryType(.sleepAnalysis), HKObjectType.workoutType(), HKQuantityType(.bodyMass)]
    }

    /// Fields filled once per day (UserDefaults, not the data file), so a cleared value stays cleared.
    private static let onceKey = "healthFilledOnce"

    // MARK: entry points

    /// Called when the app becomes active.
    static func fillIfEnabled(_ store: Store) {
        guard isOn, isAvailable else { return }
        fill(store)
    }

    /// Turns the fill on (asking Health for read access) or off. `done` gets the new state.
    static func setOn(_ on: Bool, store: Store, done: @escaping (Bool) -> Void) {
        guard on else { UserDefaults.standard.set(false, forKey: key); done(false); return }
        guard isAvailable else { done(false); return }
        Task { @MainActor in
            AppLock.shared.duringSystemPrompt(true)
            defer { AppLock.shared.duringSystemPrompt(false) }
            do {
                try await hk.requestAuthorization(toShare: [], read: readTypes)
                UserDefaults.standard.set(true, forKey: key)
                done(true)
                fill(store)
            } catch {
                UserDefaults.standard.set(false, forKey: key)
                done(false)
            }
        }
    }

    /// Fills now. `done` gets the names of what was filled (empty = nothing new).
    static func fill(_ store: Store, done: (([String]) -> Void)? = nil) {
        guard isAvailable, !status.running else { done?([]); return }
        status.begin()
        Task { @MainActor in
            let today = Dates.todayKey()
            var filled: [String] = []
            for k in [today, Dates.add(today, -1)] {
                for f in await fillDay(k, store) where !filled.contains(f) { filled.append(f) }
            }
            if !filled.isEmpty { store.saveNow() }
            status.end(filled: filled)
            done?(filled)
        }
    }

    // MARK: one day

    /// Plan day `k` runs 4 AM to 4 AM.
    private static func dayRange(_ k: String) -> (Date, Date) {
        let start = Dates.cal.date(byAdding: .hour, value: Dates.dayStartHour, to: Dates.parse(k))!
        return (start, Dates.cal.date(byAdding: .day, value: 1, to: start)!)
    }

    @MainActor
    private static func fillDay(_ k: String, _ store: Store) async -> [String] {
        var once = filledOnce(k)
        var filled: [String] = []
        func mark(_ field: String) { once.insert(field) }
        let d = store.day(k)

        // Sleep and wake
        let needSleep = !d.has("sleep") && !once.contains("sleep")
        let needWake = !d.has("wake") && !once.contains("wake")
        if needSleep || needWake, let night = await mainSleep(k) {
            if needSleep { store.setStr(k, "sleep", hhmm(night.start)); mark("sleep") }
            if needWake { store.setStr(k, "wake", hhmm(night.end)); mark("wake") }
            filled.append("sleep")
        }

        // Workout: skipped when it was switched off by hand (wo = 0 saved).
        let woOff = d.has("wo") && d.n("wo") < 1
        let needWo = !woOff && d.n("wo") < 1 && !once.contains("wo")
        let needMin = !woOff && !d.has("woMin") && !once.contains("woMin")
        let needType = !woOff && !d.has("wtype") && !once.contains("wtype")
        if needWo || needMin || needType, let w = await workouts(k) {
            var did = false
            if needMin, w.minutes > 0 {
                store.playSetWorkoutMinutes(k, w.minutes)          // sets woMin, wo = 1, train block done
                mark("woMin"); mark("wo"); did = true
            } else if needWo {
                store.playToggleWorkout(k)                         // wo was empty: switches it on
                mark("wo"); did = true
            }
            if needType, w.cardio, store.day(k).n("wo") >= 1 {
                store.setStr(k, "wtype", "Cardio"); mark("wtype"); did = true
            }
            if did { filled.append("workout") }
        }

        // Morning weight
        if !((store.num(k, "kg") ?? 0) > 0), !once.contains("kg"), let kg = await morningWeight(k) {
            store.setNum(k, "kg", r1(kg))
            mark("kg")
            filled.append("weight")
        }

        saveFilledOnce(k, once)
        return filled
    }

    // MARK: Health queries

    /// The longest sleep (≥ 3 h) that ends between 2 AM and 3 PM on day `k`'s calendar date and
    /// starts after 3 PM the day before. Asleep stages when there are any, else time in bed.
    private static func mainSleep(_ k: String) async -> (start: Date, end: Date)? {
        let midnight = Dates.parse(k)
        let from = midnight.addingTimeInterval(-9 * 3600), to = midnight.addingTimeInterval(15 * 3600)
        let pred = HKQuery.predicateForSamples(withStart: from, end: to, options: [])
        let q = HKSampleQueryDescriptor(predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: pred)],
                                        sortDescriptors: [SortDescriptor(\.startDate)])
        guard let samples = try? await q.result(for: hk) else { return nil }
        let asleepValues = HKCategoryValueSleepAnalysis.allAsleepValues.map(\.rawValue)
        let inBed = HKCategoryValueSleepAnalysis.inBed.rawValue
        let inWindow = samples.filter { $0.startDate >= from && $0.endDate <= to }
        var use = inWindow.filter { asleepValues.contains($0.value) }
        if use.isEmpty { use = inWindow.filter { $0.value == inBed } }
        guard !use.isEmpty else { return nil }

        // Merge pieces (stages, several sources) into sessions; gaps under 45 min are one night.
        var sessions: [(start: Date, end: Date)] = []
        for s in use.sorted(by: { $0.startDate < $1.startDate }) {
            if let last = sessions.last, s.startDate <= last.end.addingTimeInterval(45 * 60) {
                sessions[sessions.count - 1].end = max(last.end, s.endDate)
            } else {
                sessions.append((s.startDate, s.endDate))
            }
        }
        let earliestWake = midnight.addingTimeInterval(2 * 3600)
        return sessions
            .filter { $0.end >= earliestWake && $0.end.timeIntervalSince($0.start) >= 3 * 3600 }
            .max { $0.end.timeIntervalSince($0.start) < $1.end.timeIntervalSince($1.start) }
    }

    /// Workouts of at least 10 minutes that started in plan day `k` (walks left out).
    private static func workouts(_ k: String) async -> (minutes: Int, cardio: Bool)? {
        let (start, end) = dayRange(k)
        let pred = HKQuery.predicateForSamples(withStart: start, end: end, options: [.strictStartDate])
        let q = HKSampleQueryDescriptor(predicates: [.workout(pred)], sortDescriptors: [SortDescriptor(\.startDate)])
        guard let all = try? await q.result(for: hk) else { return nil }
        let ws = all.filter { $0.workoutActivityType != .walking && $0.duration >= 600 && $0.endDate <= Date() }
        guard !ws.isEmpty else { return nil }
        let minutes = Int((ws.reduce(0) { $0 + $1.duration } / 60).rounded())
        return (minutes, ws.allSatisfy { cardioTypes.contains($0.workoutActivityType) })
    }

    private static let cardioTypes: Set<HKWorkoutActivityType> = [
        .running, .cycling, .elliptical, .rowing, .stairClimbing, .stairs, .stepTraining, .swimming,
        .highIntensityIntervalTraining, .jumpRope, .mixedCardio, .cardioDance, .hiking, .crossCountrySkiing,
        .kickboxing, .boxing, .handCycling, .wheelchairRunPace,
    ]

    /// The first body weight logged in plan day `k`, in kg (30–200).
    private static func morningWeight(_ k: String) async -> Double? {
        let (start, end) = dayRange(k)
        let pred = HKQuery.predicateForSamples(withStart: start, end: end, options: [.strictStartDate])
        let q = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(.bodyMass), predicate: pred)],
                                        sortDescriptors: [SortDescriptor(\.startDate)], limit: 1)
        guard let s = (try? await q.result(for: hk))?.first else { return nil }
        let kg = s.quantity.doubleValue(for: .gramUnit(with: .kilo))
        return (30...200).contains(kg) ? kg : nil
    }

    // MARK: helpers

    private static func hhmm(_ d: Date) -> String {
        let c = Dates.cal.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    private static func filledOnce(_ k: String) -> Set<String> {
        let all = UserDefaults.standard.dictionary(forKey: onceKey) as? [String: [String]] ?? [:]
        return Set(all[k] ?? [])
    }
    private static func saveFilledOnce(_ k: String, _ fields: Set<String>) {
        var all = UserDefaults.standard.dictionary(forKey: onceKey) as? [String: [String]] ?? [:]
        if fields.isEmpty { all[k] = nil } else { all[k] = fields.sorted() }
        let oldest = Dates.add(Dates.todayKey(), -10)
        all = all.filter { $0.key >= oldest }
        UserDefaults.standard.set(all, forKey: onceKey)
    }
}
