import SwiftUI
import UserNotifications

// The day's plan as one bar from wake-up to lights out (Play › Right now card), and a reminder as
// each block starts ("Time for Client outreach"). Blocks come from the weekly plan
// (WeekPlan.swift); a day's "shift" (Running late? Start my day now) moves the bar and that
// day's reminders with it.

/// "3h", "1h 30m", "45 min".
func blockDuration(_ m: Int) -> String {
    m < 60 ? "\(m) min" : "\(m / 60)h" + (m % 60 > 0 ? " \(m % 60)m" : "")
}

private let WEEKDAY_NAMES = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]

// MARK: - The bar

struct DayPlanBar: View {
    let dayKey: String
    /// Minutes the day is shifted by.
    let shift: Int
    /// Current minute on the plan's clock (past midnight counts on from 1440); nil when the card shows another day.
    let now: Int?
    @State private var showTimeline = false

    private var blocks: [RoutineBlock] { dayBlocks(dayKey) }
    private var s0: Int { blocks.first?.s ?? 360 }
    private var e0: Int { blocks.last?.e ?? 1380 }

    var body: some View {
        let blocks = blocks
        let name = WEEKDAY_NAMES[Dates.weekday(dayKey)]
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label11((dayKey == Dates.todayKey() ? "Today's plan · " : "Plan · ") + name)
                Spacer()
                Button { Haptic.tap(); showTimeline = true } label: {
                    Label("Full day", systemImage: "list.bullet.below.rectangle")
                        .font(.footnote.weight(.semibold))
                }
                .tint(T.accent)
            }
            bar(blocks)
                .frame(height: 24)
                .chartTips(owner: "plan", slots: { size in blocks.map { rect($0, width: size.width, height: size.height) } }) { i in
                    let b = blocks[i]
                    return ([b.t, "\(Dates.fmt12(b.s + shift)) – \(Dates.fmt12(b.e + shift)) · " + blockDuration(b.e - b.s), b.d], nil)
                }
            timeLabels.frame(height: 13)
            BaseFlow(spacing: 12, lineSpacing: 6) {
                ForEach(BLOCK_KINDS.filter { kind in blocks.contains { $0.k == kind.k } }, id: \.k) { kind in
                    legend(kind.name, kind.k)
                }
            }
            .padding(.top, 2)
        }
        .sheet(isPresented: $showTimeline) { DayTimelineSheet(dayKey: dayKey, shift: shift) }
    }

    private func rect(_ b: RoutineBlock, width w: CGFloat, height h: CGFloat) -> CGRect {
        let span = CGFloat(max(1, e0 - s0))
        return CGRect(x: CGFloat(b.s - s0) / span * w, y: 0, width: CGFloat(b.e - b.s) / span * w, height: h)
    }

    /// Blocks as one segmented bar: finished blocks fade, the live block is full strength and a
    /// little taller, and a white marker shows the time.
    private func bar(_ blocks: [RoutineBlock]) -> some View {
        GeometryReader { g in
            let w = g.size.width, span = CGFloat(max(1, e0 - s0))
            ZStack(alignment: .topLeading) {
                ForEach(blocks.indices, id: \.self) { i in
                    let b = blocks[i], r = rect(b, width: w, height: 14)
                    let done = now.map { $0 >= b.e + shift } ?? false
                    let live = now.map { $0 >= b.s + shift && $0 < b.e + shift } ?? false
                    let h: CGFloat = live ? 18 : 14
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(blockColor(b.k).opacity(done ? 0.3 : live ? 1 : b.k == "rest" ? 0.55 : 0.85))
                        .frame(width: max(1, r.width - 2), height: h)
                        .offset(x: r.minX + 1, y: (24 - h) / 2)
                }
                if let now, now >= s0 + shift, now <= e0 + shift {
                    Capsule().fill(T.fg)
                        .frame(width: 3, height: 24)
                        .offset(x: CGFloat(now - shift - s0) / span * w - 1.5)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Plan from \(Dates.fmt12(s0 + shift)) to \(Dates.fmt12(e0 + shift))")
    }

    /// Start, noon, 6 PM and end of the day under the bar.
    private var timeLabels: some View {
        GeometryReader { g in
            let w = g.size.width, span = CGFloat(max(1, e0 - s0))
            let marks = [720, 1080].filter { $0 > s0 + 60 && $0 < e0 - 60 }
            ZStack(alignment: .topLeading) {
                ForEach(marks, id: \.self) { m in
                    Text(Dates.fmt12(m + shift).replacingOccurrences(of: ":00", with: ""))
                        .position(x: CGFloat(m - s0) / span * w, y: 6.5)
                }
                HStack {
                    Text(Dates.fmt12(s0 + shift))
                    Spacer()
                    Text(Dates.fmt12(e0 + shift))
                }
                .frame(width: w, height: 13)
            }
            .font(.caption2).foregroundStyle(T.muted).monospacedDigit()
        }
    }

    private func legend(_ name: String, _ k: String) -> some View {
        HStack(spacing: 5) {
            Circle().fill(blockColor(k)).frame(width: 7, height: 7)
            Text(name).font(.caption2).foregroundStyle(T.muted)
        }
    }
}

/// On/off switch for block reminders, with the next one when on.
struct BlockReminderRow: View {
    @Environment(Store.self) private var store
    @Environment(AppUI.self) private var ui
    @AppStorage(BlockReminders.key) private var on = false

    var body: some View {
        let next = on ? BlockReminders.next(store) : nil
        Toggle(isOn: Binding(get: { on }, set: { v in
            Haptic.tap()
            BlockReminders.setOn(v, store: store) { ok in
                if v && !ok { ui.show("Allow notifications for Grow X in iPhone Settings") }
                else { ui.show(ok ? "Reminders on. A ping as each block starts" : "Block reminders off") }
            }
        })) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Block reminders").font(.subheadline.weight(.semibold)).foregroundStyle(T.fg)
                Text(next.map { "Next: \($0.title) at " + Dates.fmt12(minutes($0.at)) } ?? (on ? "On" : "A ping as each block starts"))
                    .font(.footnote).foregroundStyle(T.muted)
            }
        }
        .tint(T.good)
        .frame(minHeight: 44)
    }

    private func minutes(_ d: Date) -> Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }
}
