import SwiftUI
import UIKit

/// "Replay in Play" hand-off. Play keeps its viewed day in its own state, so the sheet leaves
/// the day here and posts `.journeyReplayInPlay`; Play takes it with `JourneyReplay.take()` when
/// it appears (or reacts to the notification if it is already on screen).
enum JourneyReplay {
    private(set) static var pending: String?

    static func request(_ day: String) {
        pending = day
        NotificationCenter.default.post(name: .journeyReplayInPlay, object: day)
    }

    /// The requested day (nil when none), cleared once read.
    static func take() -> String? {
        defer { pending = nil }
        return pending
    }
}

extension Notification.Name {
    /// Posted by the Journey day sheet's "Replay in Play"; `object` is the day key (String).
    static let journeyReplayInPlay = Notification.Name("JourneyReplayInPlay")
}


/// Edit any day (V2 §6.7). Opened via Nav.journeyDay from any tab. A Settings-style grouped list
/// that shows and edits every field for any date from START_DAY to today; every change is
/// written through Store straight away. Prev / next day sit in the navigation bar.
struct JourneyDaySheet: View {
    let startKey: String

    @Environment(Store.self) private var store
    @Environment(AppUI.self) private var ui
    /// Optional: the sheet may be presented outside the view that provides Nav.
    @Environment(Nav.self) private var nav: Nav?
    @Environment(\.dismiss) private var dismiss

    @State private var key: String
    /// Top 3 text being typed; written on return, on leaving the field, on day change and on close.
    @State private var prio = ["", "", ""]
    @State private var keyboardUp = false
    @State private var detent: PresentationDetent = .large
    @FocusState private var focus: Field?

    private enum Field: Hashable { case prio(Int), note }

    private static let woMinutes = [15, 30, 45, 60, 90]

    init(startKey: String) {
        self.startKey = startKey
        _key = State(initialValue: max(START_DAY, min(Dates.todayKey(), startKey)))
    }

    var body: some View {
        let t = Dates.todayKey()
        let s = store.score(key)
        NavigationStack {
            Form {
                Section { header(today: t, score: s) }
                    .journeyRows()
                top3Section
                workSection
                growthSection
                bodySection
                screenSection
                noteSection
                Section {
                    Button { replayInPlay() } label: {
                        Label("Replay in Play", systemImage: "play.circle")
                            .foregroundStyle(T.accent)
                    }
                } footer: {
                    Text("Opens this day on the Today tab.")
                }
                .journeyRows()
            }
            .scrollContentBackground(.hidden)
            .background(T.bg)
            .listSectionSpacing(20)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(Dates.monthLong(String(key.prefix(7))))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarLeading) {
                    Button { go(-1) } label: { Image(systemName: "chevron.left") }
                        .disabled(key <= START_DAY)
                        .accessibilityLabel("Previous day")
                    Button { go(1) } label: { Image(systemName: "chevron.right") }
                        .disabled(key >= t)
                        .accessibilityLabel("Next day")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { close() }.fontWeight(.semibold)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { endEditing() }
                        .font(.system(.body, weight: .semibold))
                        .foregroundStyle(T.accent)
                }
            }
        }
        .foregroundStyle(T.fg)
        .tint(T.accent)
        .presentationDetents([.medium, .large], selection: $detent)
        .presentationDragIndicator(.visible)
        .presentationBackground(T.bg)
        .onAppear(perform: loadPrio)
        .onDisappear { commitPrio(for: key) }
        .onChange(of: focus) { old, _ in
            if case .prio(let i)? = old { commitPrio(i, for: key) }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in keyboardUp = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in keyboardUp = false }
    }

    // MARK: - Header

    private func header(today t: String, score s: Int?) -> some View {
        let title = key == t ? "Today" : key == Dates.add(t, -1) ? "Yesterday" : journeyNice(key)
        let state = store.isRest(key) ? "Rest day" : s.map { "\(tierName($0)) · score \($0)" } ?? "Nothing logged yet"
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(.title2, weight: .bold))
                    .contentTransition(.numericText())
                Text(state + " · " + MONS[store.monIdx(key)].name)
                    .font(.subheadline).foregroundStyle(T.muted)
                    .contentTransition(.numericText())
            }
            Spacer(minLength: 0)
            RankChip(rank: s.map(rankOf), size: 44)
                .animation(.spring(response: 0.35, dampingFraction: 0.85), value: s)
        }
        .padding(.vertical, 4)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: key)
    }

    // MARK: - Sections

    private var top3Section: some View {
        let p = store.day(key).prio
        return Section("Top 3") {
            ForEach(0..<3, id: \.self) { i in prioRow(i, stored: p[i]).id("\(key)-p\(i)") }
        }
        .journeyRows()
    }

    private func prioRow(_ i: Int, stored p: (t: String, done: Bool)) -> some View {
        let hasText = !p.t.isEmpty || !prio[i].trimmingCharacters(in: .whitespaces).isEmpty
        return HStack(spacing: 10) {
            Button { togglePrio(i) } label: {
                Image(systemName: p.done ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22, weight: .regular))
                    .foregroundStyle(p.done ? T.good : T.dim)
                    .frame(width: 32, height: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .disabled(!hasText)
            .opacity(hasText ? 1 : 0.4)
            .accessibilityLabel("Mark P\(i + 1) done")
            .accessibilityAddTraits(p.done ? .isSelected : [])
            Text("P\(i + 1)")
                .font(.system(.footnote, weight: .semibold))
                .foregroundStyle(T.muted)
                .frame(width: 22, alignment: .leading)
            TextField("", text: $prio[i], prompt: Text("Priority \(i + 1)").foregroundStyle(T.dim))
                .font(.body)
                .foregroundStyle(p.done ? T.muted : T.fg)
                .strikethrough(p.done, color: T.muted)
                .submitLabel(.done)
                .focused($focus, equals: .prio(i))
                .onSubmit { focus = nil }
                .onChange(of: prio[i]) { _, v in if v.count > 80 { prio[i] = String(v.prefix(80)) } }
        }
    }

    private var workSection: some View {
        Section("Work") {
            numRow("Work hours", "work", step: 0.5)
            numRow("Videos you edited", "vMe", step: 1)
            numRow("Videos team edited", "vTeam", step: 1)
            numRow("Value created (\(store.currency))", "earn", step: 10)
        }
        .journeyRows()
    }

    private var growthSection: some View {
        Section("Growth") {
            numRow("Brand hours", "brand", step: 0.5)
            numRow("Posts", "posts", step: 1)
            numRow("Outreach", "out", step: 1)
            numRow("Skill learning", "skill", step: 0.5)
            numRow("Research & building", "build", step: 0.5)
            numRow("Pages read", "read", step: 5)
        }
        .journeyRows()
    }

    private var bodySection: some View {
        let d = store.day(key)
        let did = d.n("wo") >= 1
        return Section("Body") {
            Toggle("Workout done", isOn: Binding(get: { did }, set: { _ in
                Haptic.tap(); ui.tapped()
                toggleWorkout()
            }))
            .tint(T.good)

            VStack(alignment: .leading, spacing: 8) {
                Text("How long?").font(.subheadline).foregroundStyle(T.muted)
                JourneyFlowLayout(hSpacing: 6, vSpacing: 6) {
                    ForEach(Self.woMinutes, id: \.self) { m in
                        JourneyChip(title: m < 60 ? "\(m) min" : m == 60 ? "1 hr" : "1.5 hr",
                                    on: d.n("woMin") == Double(m)) {
                            ui.tapped()
                            setWorkoutMinutes(m)
                        }
                    }
                }
            }
            .padding(.vertical, 6)

            numRow("Calories", "kcal", step: 100)
            numRow("Protein (g)", "pro", step: 10)

            JourneyTimeRow(label: "Slept at", day: key, field: "sleep", fallback: "22:30")
            JourneyTimeRow(label: "Woke up", day: key, field: "wake", fallback: "06:00")
        }
        .journeyRows()
    }

    private var screenSection: some View {
        Section("Screen") {
            numRow("Social media / TV", "scr", step: 0.25)
        }
        .journeyRows()
    }

    private var noteSection: some View {
        let k = key
        let note = Binding<String>(
            get: { store.str(k, "note") ?? "" },
            set: { store.setStr(k, "note", $0) })     // saves on every keystroke, like V2
        return Section("Note") {
            TextField("", text: note, prompt: Text("What moved the needle?").foregroundStyle(T.dim), axis: .vertical)
                .lineLimit(3...10)
                .font(.body)
                .focused($focus, equals: .note)
                .id("\(k)-note")
        }
        .journeyRows()
    }

    /// One numeric field: title on the left, the shared stepper (2-decimal rounding, as in V2's sheet).
    /// Keyed by day so nothing typed carries over to another day.
    private func numRow(_ title: String, _ field: String, step: Double) -> some View {
        HStack(spacing: 8) {
            Text(title).font(.body).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            DayStepper(day: key, field: field, step: step, decimals: 2, width: 72)
        }
        .id("\(key)-\(field)")
    }

    // MARK: - Day navigation and closing

    private func go(_ dir: Int) {
        let target = Dates.add(key, dir)
        guard target >= START_DAY, target <= Dates.todayKey() else { return }
        Haptic.tap()
        commitPrio(for: key)
        if keyboardUp {
            // Let a half-typed number commit to the day it was typed on before switching.
            endEditing()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { show(target) }
        } else {
            show(target)
        }
    }

    private func show(_ k: String) {
        key = k
        loadPrio()
    }

    private func close() {
        Haptic.tap()
        commitPrio(for: key)
        endEditing()
        dismiss()
    }

    /// V2: view this day on Play (today when it is today), then switch to Play.
    private func replayInPlay() {
        Haptic.tap()
        commitPrio(for: key)
        endEditing()
        JourneyReplay.request(min(key, Dates.todayKey()))
        nav?.tab = .play
        dismiss()
    }

    private func endEditing() {
        focus = nil
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    // MARK: - Top 3 writes

    private func loadPrio() {
        let p = store.day(key).prio
        prio = p.map(\.t)
    }

    private func commitPrio(for k: String) {
        for i in 0..<3 { commitPrio(i, for: k) }
    }

    /// Writes typed text when it differs from what is saved. Clearing a priority also un-ticks it.
    private func commitPrio(_ i: Int, for k: String) {
        let stored = store.day(k).prio[i].t
        guard prio[i] != stored else { return }          // untouched: never rewrite the day
        let text = prio[i].trimmingCharacters(in: .whitespacesAndNewlines)
        prio[i] = text
        guard text != stored else { return }
        ui.tapped()
        writePrio(i, for: k) { o in
            o["t"] = .string(text)
            if text.isEmpty { o["done"] = .bool(false) }
        }
    }

    private func togglePrio(_ i: Int) {
        commitPrio(i, for: key)
        let p = store.day(key).prio[i]
        guard !p.t.isEmpty else { return }
        Haptic.tap(); ui.tapped()
        writePrio(i, for: key) { $0["done"] = .bool(!p.done) }
    }

    /// Edits one slot of `prio` (always 3 objects), keeping any other keys it holds.
    private func writePrio(_ i: Int, for k: String, _ edit: (inout JSONObject) -> Void) {
        var arr = store.value(k, "prio")?.array ?? []
        while arr.count < 3 { arr.append(.object([:])) }
        var o = arr[i].object ?? [:]
        edit(&o)
        arr[i] = .object(o)
        store.setValue(k, "prio", .array(arr))
    }

    // MARK: - Workout writes (V2 toggleWo / setWoMin)

    private func toggleWorkout() {
        let d = store.day(key)
        var blocks = d["blocks"]?.object ?? [:]
        if d.n("wo") >= 1 {
            store.setNum(key, "wo", 0)
            store.setValue(key, "woMin", nil)
            if blocks["train"]?.string == "done" {
                blocks["train"] = nil
                store.setValue(key, "blocks", .object(blocks))
            }
        } else {
            store.setNum(key, "wo", 1)
            blocks["train"] = .string("done")
            store.setValue(key, "blocks", .object(blocks))
        }
    }

    /// Tapping the selected chip clears the minutes; any other chip sets them and marks the workout done.
    private func setWorkoutMinutes(_ m: Int) {
        let d = store.day(key)
        if d.n("woMin") == Double(m) {
            store.setValue(key, "woMin", nil)
            return
        }
        store.setNum(key, "woMin", Double(m))
        store.setNum(key, "wo", 1)
        var blocks = d["blocks"]?.object ?? [:]
        blocks["train"] = .string("done")
        store.setValue(key, "blocks", .object(blocks))
    }
}

// MARK: - Pieces

extension View {
    /// Row look for the day sheet's grouped list: grey rows, thin separators.
    func journeyRows() -> some View {
        listRowBackground(T.surface).listRowSeparatorTint(T.line)
    }
}

/// "Slept at" / "Woke up" row: a compact time picker when set (with a clear button), or a
/// "Set" button that fills in a sensible default time when tapped. Stored as "HH:MM".
private struct JourneyTimeRow: View {
    @Environment(Store.self) private var store
    @Environment(AppUI.self) private var ui
    let label: String
    let day: String
    let field: String
    let fallback: String

    var body: some View {
        let mins = Dates.minutes(store.str(day, field))
        HStack(spacing: 8) {
            Text(label).font(.body)
            Spacer(minLength: 4)
            if let mins {
                DatePicker(label, selection: time(mins), displayedComponents: .hourAndMinute)
                    .labelsHidden()
                    .datePickerStyle(.compact)
                Button {
                    Haptic.tap(); ui.tapped()
                    store.setValue(day, field, nil)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(T.dim)
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Clear \(label.lowercased())")
            } else {
                Button {
                    Haptic.tap(); ui.tapped()
                    store.setStr(day, field, fallback)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus").font(.system(size: 12, weight: .semibold))
                        Text("Set")
                    }
                    .font(.system(.subheadline, weight: .semibold))
                    .foregroundStyle(T.fg)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 34)
                    .background(T.surface2, in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Set \(label.lowercased())")
            }
        }
    }

    private func time(_ mins: Int) -> Binding<Date> {
        Binding(
            get: { Dates.cal.date(bySettingHour: mins / 60, minute: mins % 60, second: 0, of: Date()) ?? Date() },
            set: { d in
                let c = Dates.cal.dateComponents([.hour, .minute], from: d)
                ui.tapped()
                store.setStr(day, field, String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0))
            })
    }
}
