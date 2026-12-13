import SwiftUI

// Base tab (V2 §2.5.1, §4.10): hero card with level, XP and gear, the five hero stats, the trophy
// shelf and the menu, as one inset-grouped list. Trophies, Wealth and Targets and backup are
// real navigation pushes (system back button, large titles); the tab bar stays visible.

enum BasePage: Hashable {
    case trophies, wealth, targets
    var title: String {
        switch self {
        case .trophies: "Trophies"
        case .wealth: "Wealth"
        case .targets: "Targets and backup"
        }
    }
}

struct BaseView: View {
    @State private var path: [BasePage] = []

    var body: some View {
        NavigationStack(path: $path) {
            BaseHome()
                .navigationDestination(for: BasePage.self) { page in
                    switch page {
                    case .trophies: BaseTrophiesPage()
                    case .wealth: BaseWealthPage()
                    case .targets: BaseTargetsPage()
                    }
                }
        }
    }
}

// MARK: - Base home

/// Gear unlocks by level (hero art changes, §4.10 / §8.7).
let BASE_GEAR: [(level: Int, name: String)] = [(5, "Sword"), (8, "Shield"), (12, "Cape"), (16, "Crown")]

private struct BaseHome: View {
    @Environment(Store.self) private var store
    @Environment(Nav.self) private var nav

    var body: some View {
        let g = store.game()
        let earned = g.trophies.filter(\.on).count
        List {
            Section {
                heroRow(g)
            }
            .listRowBackground(T.surface)

            Section {
                ForEach(store.heroStats()) { s in statRow(s) }
            } header: {
                header("Stats")
            }
            .listRowBackground(T.surface)

            Section {
                NavigationLink(value: BasePage.trophies) { shelf(g) }
                    .accessibilityLabel("Trophy shelf, \(earned) of \(g.trophies.count) unlocked")
                    .accessibilityHint("Opens Trophies")
            } header: {
                header("Trophies", detail: "\(earned) of \(g.trophies.count)")
            }
            .listRowBackground(T.surface)

            Section {
                NavigationLink(value: BasePage.wealth) {
                    menuRow("Wealth", "Net worth, earnings since 2021, where the money went", icon: "chart.line.uptrend.xyaxis")
                }
                Button {
                    Haptic.tap()
                    nav.journeyDay = Dates.todayKey()
                } label: {
                    HStack(spacing: 0) {
                        menuRow("Edit any day", "Every number, Top 3 and notes for any date", icon: "calendar")
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(T.dim)
                    }
                    .contentShape(Rectangle())
                }
                NavigationLink(value: BasePage.targets) {
                    menuRow("Targets and backup", "Goals, rates, save or restore", icon: "slider.horizontal.3")
                }
            }
            .listRowBackground(T.surface)
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(24)
        .scrollContentBackground(.hidden)
        .background(T.bg)
        .listRowSeparatorTint(T.line)
        .navigationTitle("Base")
        .navigationBarTitleDisplayMode(.large)
    }

    /// iOS "prominent" section header: title3 bold, sentence case, optional muted count.
    private func header(_ title: String, detail: String? = nil) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.system(.title3, weight: .bold)).foregroundStyle(T.fg)
            Spacer()
            if let detail {
                Text(detail).font(.footnote).foregroundStyle(T.muted).monospacedDigit()
            }
        }
        .textCase(nil)
        .padding(.bottom, 2)
    }

    // MARK: hero

    private func heroRow(_ g: GameState) -> some View {
        let next = BASE_GEAR.first { g.level < $0.level }
        return HStack(alignment: .center, spacing: 16) {
            HeroArt(level: g.level)
                .frame(width: 76, height: 96)
                .padding(8)
                .background(T.surface2, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .accessibilityLabel("Hero, level \(g.level)")

            VStack(alignment: .leading, spacing: 6) {
                Text("Level \(g.level)")
                    .font(.system(.subheadline, weight: .semibold)).foregroundStyle(T.muted).monospacedDigit()
                    .contentTransition(.numericText())
                Text(lvTitle(g.level))
                    .font(.system(.title2, weight: .bold)).lineLimit(1).minimumScaleFactor(0.6)
                Bar(value: g.need > 0 ? Double(g.into) / Double(g.need) : 0, height: 8)
                    .padding(.vertical, 2)
                Text("\(g.into) / \(g.need) XP · \(fmtInt(Double(g.total))) total")
                    .font(.footnote).foregroundStyle(T.muted).monospacedDigit()
                Text(next.map { "Next gear: \($0.name) at level \($0.level)" } ?? "All gear unlocked")
                    .font(.footnote).foregroundStyle(T.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }

    // MARK: stats

    private func statRow(_ s: Store.HeroStat) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                iconTile(Self.statIcon(s.id))
                VStack(alignment: .leading, spacing: 1) {
                    Text(s.name).font(.system(.body, weight: .semibold))
                    Text("\(s.sub) · \(s.desc)").font(.footnote).foregroundStyle(T.muted).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
                Spacer(minLength: 8)
                Text("Lv \(s.lv)").font(T.number(17)).monospacedDigit()
                    .contentTransition(.numericText())
            }
            Bar(value: s.p, height: 4)
                .padding(.leading, 42)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    private static func statIcon(_ id: String) -> String {
        switch id {
        case "focus": "scope"
        case "wealth": "dollarsign"
        case "influence": "megaphone.fill"
        case "strength": "dumbbell.fill"
        case "wisdom": "book.fill"
        default: "circle"
        }
    }

    private func iconTile(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(T.fg)
            .frame(width: 30, height: 30)
            .background(T.surface3, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    // MARK: trophy shelf

    /// The first 8 trophies, unlocked first: accent medal when earned, dim when locked.
    private func shelf(_ g: GameState) -> some View {
        let on = g.trophies.filter(\.on), off = g.trophies.filter { !$0.on }
        let shelf = Array((on + off).prefix(8))
        let rows = stride(from: 0, to: shelf.count, by: 4).map { Array(shelf[$0..<min($0 + 4, shelf.count)]) }
        return Grid(horizontalSpacing: 8, verticalSpacing: 8) {
            ForEach(rows.indices, id: \.self) { r in
                GridRow {
                    ForEach(rows[r]) { t in
                        Image(systemName: t.on ? "medal.fill" : "medal")
                            .font(.system(size: 20, weight: .medium))
                            .foregroundStyle(t.on ? T.accent : T.dim)
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(T.surface2.opacity(t.on ? 1 : 0.6),
                                        in: RoundedRectangle(cornerRadius: T.radiusSmall, style: .continuous))
                    }
                    ForEach(0..<(4 - rows[r].count), id: \.self) { _ in
                        Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                    }
                }
            }
        }
        .padding(.vertical, 6)
    }

    // MARK: menu (§1.4)

    private func menuRow(_ title: String, _ sub: String, icon: String) -> some View {
        HStack(spacing: 12) {
            iconTile(icon)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.body).foregroundStyle(T.fg)
                Text(sub).font(.footnote).foregroundStyle(T.muted).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 4)
    }
}
