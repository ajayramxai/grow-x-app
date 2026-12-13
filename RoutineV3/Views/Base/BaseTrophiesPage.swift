import SwiftUI

// Trophies (V2 §2.5.2, §4.7, §9.10): records, the 25 trophies with progress, and "How XP works".

struct BaseTrophiesPage: View {
    @Environment(Store.self) private var store

    var body: some View {
        let g = store.game()
        BaseScroll(title: BasePage.trophies.title) {
            records(g)
            trophies(g)
            howXP
        }
    }

    // MARK: records

    private func records(_ g: GameState) -> some View {
        let cells: [(String, String)] = [
            ("Level", "\(g.level) · \(lvTitle(g.level))"),
            ("Total XP", fmtInt(Double(g.total))),
            ("Best day", "\(g.bestDay) · \(TierStyle.of(score: g.bestDay).short)"),
            ("Longest streak", "\(g.streak.best) day\(g.streak.best == 1 ? "" : "s")"),
            ("S-rank days", "\(g.sDays)"),
            ("Bosses defeated", "\(g.bosses)"),
        ]
        return BaseSection("Records") {
            BaseCard {
                BaseGrid(items: cells, columns: 2) { c in BaseCell(label: c.0, value: c.1) }
            }
        }
    }

    // MARK: trophies

    private func trophies(_ g: GameState) -> some View {
        let on = g.trophies.filter(\.on).count
        // Unlocked first, then by progress, highest first; ties keep V2's list order.
        let sorted = g.trophies.enumerated().sorted { a, b in
            if a.element.on != b.element.on { return a.element.on }
            let ra = a.element.cur / a.element.goal, rb = b.element.cur / b.element.goal
            return ra != rb ? ra > rb : a.offset < b.offset
        }.map(\.element)
        return BaseSection("Trophies", detail: "\(on) of \(g.trophies.count) unlocked") {
            BaseGrid(items: sorted, columns: 2, spacing: 10) { t in BaseTrophyTile(t: t) }
        }
    }

    // MARK: how XP works (§9.10)

    private var howXP: some View {
        let keep = Int(store.keep)
        let items: [(String, String, String)] = [
            ("star.fill", "Day score = base XP.", "Score 80, earn 80 XP."),
            ("flame.fill", "Streak multiplier.", "Each productive day (\(keep)+) in a row adds 5%, up to ×1.5."),
            ("bolt.fill", "Hyper productive bonus.", "An 80+ day (rank S) adds 25 XP."),
            ("shield.lefthalf.filled", "Weekly boss.", "Your scores are damage. Beat it by Sunday for +150 XP. Screen time over your limit heals it."),
        ]
        return BaseSection("How XP works") {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(items.indices, id: \.self) { i in
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: items[i].0)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(T.fg)
                            .frame(width: 30, height: 30)
                            .background(T.surface3, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(items[i].1).font(.system(.subheadline, weight: .semibold)).foregroundStyle(T.fg)
                            Text(items[i].2).font(.subheadline).foregroundStyle(T.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.vertical, 12)
                    .overlay(alignment: .top) {
                        if i > 0 { Rectangle().fill(T.line).frame(height: 0.5).padding(.leading, 42) }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 2)
            .background(T.surface, in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))
        }
    }
}

/// One trophy tile: medal, name, description, then "Unlocked" or a progress bar and count.
private struct BaseTrophyTile: View {
    let t: TrophyState

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: t.on ? "medal.fill" : "medal")
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(t.on ? T.accent : T.dim)
                .frame(height: 28)
            Text(t.t).font(.system(.subheadline, weight: .semibold)).foregroundStyle(t.on ? T.fg : T.muted)
            Text(t.d).font(.caption).foregroundStyle(T.muted).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            if t.on {
                Label("Unlocked", systemImage: "checkmark")
                    .font(.system(.caption, weight: .semibold)).foregroundStyle(T.good)
            } else {
                Bar(value: t.goal > 0 ? t.cur / t.goal : 0, height: 4)
                    .padding(.top, 2)
                Text(progress).font(.system(.caption, weight: .medium)).foregroundStyle(T.muted).monospacedDigit()
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(T.surface, in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    /// Money trophies (goal ≥ 1000) show dollars.
    private var progress: String {
        t.goal >= 1000 ? baseUsd(t.cur) + " / " + baseUsd(t.goal) : "\(Int(t.cur.rounded())) / \(Int(t.goal))"
    }
}
