import SwiftUI

// The whole day as a vertical timeline (Structured-style): each block is a capsule as tall as it is
// long, with an icon, its time and a tick once it's over. The live block glows and a "now" line
// shows the time. Opened from "Full day" on the plan bar in Today's Right-now card.

/// SF Symbol for a block: a few blocks by id, the rest by kind.
func blockSymbol(_ b: RoutineBlock) -> String {
    switch b.id {
    case "bfast", "lunch", "dinner": return "fork.knife"
    case "fresh": return "sunrise.fill"
    case "read": return "book.fill"
    case "walk": return "figure.walk"
    case "wind", "sleep": return "moon.fill"
    default: break
    }
    switch b.k {
    case "outreach": return "paperplane.fill"
    case "client": return "laptopcomputer"
    case "brand": return "megaphone.fill"
    case "pages": return "doc.text.fill"
    case "fitness": return "figure.strengthtraining.traditional"
    case "learn": return "lightbulb.fill"
    default: return "cup.and.saucer.fill"
    }
}

struct DayTimelineSheet: View {
    @Environment(\.dismiss) private var dismiss
    let dayKey: String
    let shift: Int

    /// Points per minute of plan: a 2-hour block is ~132 pt tall.
    private let ppm: CGFloat = 1.1
    private let minPill: CGFloat = 46

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 30)) { tl in
                content(now: dayKey == Dates.todayKey() ? planMinute(tl.date) : nil)
            }
            .background(T.bg)
            .navigationTitle(dayKey == Dates.todayKey() ? "Today's plan" : "Plan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }.fontWeight(.semibold)
                }
            }
        }
        .presentationDragIndicator(.visible)
    }

    /// Minutes on the plan's clock (after midnight counts on from 1440), like the Now card.
    private func planMinute(_ date: Date) -> Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        var m = c.hour! * 60 + c.minute!
        let s0 = dayBounds(dayKey).start + shift
        if c.hour! < Dates.dayStartHour || (shift != 0 && m < s0 - 240) { m += 1440 }
        return m
    }

    private func content(now: Int?) -> some View {
        let blocks = dayBlocks(dayKey)
        let live = now.flatMap { m in blocks.firstIndex { m >= $0.s + shift && m < $0.e + shift } }
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(summary(blocks, now: now))
                        .font(.subheadline).foregroundStyle(T.muted)
                        .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 18)
                    ForEach(blocks.indices, id: \.self) { i in
                        row(blocks[i], index: i, live: live == i, now: now).id(i)
                    }
                    endRow(blocks.last, now: now)
                }
                .padding(.bottom, 40)
            }
            .onAppear {
                if let live { proxy.scrollTo(max(0, live - 1), anchor: .top) }
            }
        }
    }

    private func summary(_ blocks: [RoutineBlock], now: Int?) -> String {
        let start = Dates.fmt12((blocks.first?.s ?? 360) + shift), end = Dates.fmt12((blocks.last?.e ?? 1380) + shift)
        guard let now else { return "\(blocks.count) blocks · \(start) to \(end)" }
        let left = blocks.filter { $0.e + shift > now }.count
        return "\(start) to \(end) · \(left) of \(blocks.count) blocks to go"
    }

    @ViewBuilder
    private func row(_ b: RoutineBlock, index: Int, live: Bool, now: Int?) -> some View {
        let s = b.s + shift, e = b.e + shift
        let done = now.map { $0 >= e } ?? false
        let h = min(220, max(minPill, CGFloat(b.e - b.s) * ppm))
        let color = blockColor(b.k)
        HStack(alignment: .top, spacing: 12) {
            Text(Dates.fmt12(s))
                .font(.caption.weight(.semibold)).monospacedDigit()
                .foregroundStyle(live ? T.fg : T.muted)
                .frame(width: 62, alignment: .trailing)
                .padding(.top, 4)
            // The capsule: as tall as the block, icon at the top.
            ZStack(alignment: .top) {
                Capsule(style: .continuous)
                    .fill(color.opacity(done ? 0.28 : b.k == "rest" ? 0.6 : 1))
                    .shadow(color: live ? color.opacity(0.75) : .clear, radius: 12)
                Image(systemName: done ? "checkmark" : blockSymbol(b))
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(done ? T.fg.opacity(0.7) : (b.k == "outreach" || b.k == "client" ? T.bg : T.fg))
                    .padding(.top, 12)
            }
            .frame(width: 44, height: h)
            .overlay(alignment: .topLeading) {
                if live, let now {
                    nowLine(offset: CGFloat(now - s) / CGFloat(max(1, e - s)) * h, time: now)
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(b.t)
                    .font(.body.weight(live ? .bold : .semibold))
                    .foregroundStyle(done ? T.muted : T.fg)
                    .strikethrough(done, color: T.muted)
                Text("\(Dates.fmt12(s)) – \(Dates.fmt12(e)) · \(blockDuration(b.e - b.s))")
                    .font(.footnote).monospacedDigit().foregroundStyle(live ? T.accent : T.dim)
                if live || h >= 90 {
                    Text(b.d).font(.footnote).foregroundStyle(T.muted)
                        .lineLimit(live ? 4 : 2).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.top, 2)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 5)
        .background(live ? T.surface.opacity(0.9) : .clear,
                    in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))
        .padding(.horizontal, 6)
        .accessibilityElement(children: .combine)
    }

    /// A white line across the live capsule at the current time, with the time on the left.
    private func nowLine(offset: CGFloat, time: Int) -> some View {
        HStack(spacing: 6) {
            Circle().fill(T.fg).frame(width: 8, height: 8)
            Rectangle().fill(T.fg).frame(width: 36, height: 2)
        }
        .offset(x: -4, y: max(0, offset) - 4)
        .accessibilityHidden(true)
    }

    /// Lights out at the end of the day.
    private func endRow(_ last: RoutineBlock?, now: Int?) -> some View {
        HStack(spacing: 12) {
            Text(Dates.fmt12((last?.e ?? 1380) + shift))
                .font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(T.muted)
                .frame(width: 62, alignment: .trailing)
            Image(systemName: "moon.zzz.fill").font(.system(size: 16, weight: .bold)).foregroundStyle(T.muted)
                .frame(width: 44)
            Text("Lights out").font(.body.weight(.semibold)).foregroundStyle(T.muted)
            Spacer()
        }
        .padding(.horizontal, 22).padding(.top, 10)
    }
}
