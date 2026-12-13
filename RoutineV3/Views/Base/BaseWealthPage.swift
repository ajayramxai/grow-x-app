import SwiftUI

// Wealth (V2 §2.5.3, §4.18): net worth, earned per year, year by year, where the money went,
// and "Close the month" (writes settings `mclose`).

struct BaseWealthPage: View {
    @Environment(Store.self) private var store
    @State private var spendYear: String?

    var body: some View {
        let all = store.baseMoneyMonths()
        let years = baseYearTotals(all)
        BaseScroll(title: BasePage.wealth.title) {
            netWorthCard(all, years)
            if !years.isEmpty {
                BaseSection("Earned per year", detail: "After business costs") {
                    BaseCard {
                        BaseYearChart(years: years)
                    }
                }
                yearTable(years)
            }
            spendingCard(all)
            BaseCloseMonthCard()
        }
    }

    // MARK: net worth

    @ViewBuilder
    private func netWorthCard(_ all: [BaseMoneyMonth], _ years: [BaseYearTotal]) -> some View {
        let nwMonths = all.filter { $0["nw"] != nil }
        if let last = nwMonths.last, let lastNW = last["nw"], let first = nwMonths.first {
            let yearAgo = nwMonths.first { $0.ym == baseYmAdd(last.ym, -12) }?["nw"]
            let change = yearAgo.map { lastNW - $0 }
            let inv = all.last { $0["inv"] != nil }?["inv"]
            let cy = years.last
            let cells: [BaseCellModel] = [
                .init(label: "Net worth", value: baseLakh(lastNW),
                      note: change.map { ($0 >= 0 ? "+" : "") + baseLakh($0) + " in 12 months" } ?? "–",
                      noteColor: (change ?? 0) > 0 ? T.good : (change ?? 0) < 0 ? T.bad : T.muted, noteBold: true),
                .init(label: "Investments", value: baseLakh(inv),
                      note: inv != nil && lastNW != 0 ? "\(Int((inv! / lastNW * 100).rounded()))% of net worth" : ""),
                .init(label: "Earned \(cy?.y ?? "")", value: baseUsdK(cy?.usd ?? 0),
                      note: cy.map { "\($0.n) month\($0.n > 1 ? "s" : "") · \(baseLakh($0.inr))" } ?? ""),
            ]
            BaseSection("Net worth", detail: "As of " + Dates.monthLong(last.ym)) {
                BaseCard {
                    BaseGrid(items: cells, columns: 3) { $0.view }
                    BaseLegend(items: [("Net worth", T.accent), ("Investments", T.good)])
                        .padding(.top, 4)
                    BaseNetWorthChart(months: all.filter { $0.ym >= first.ym })
                }
            }
        }
    }

    // MARK: year by year

    private func yearTable(_ years: [BaseYearTotal]) -> some View {
        BaseSection("Year by year", detail: "Totals") {
            VStack(spacing: 0) {
                tableRow(year: "Year", cells: [("Earned", nil), ("Spent", nil), ("Kept", nil), ("Net worth", nil)], header: true)
                ForEach(years) { o in
                    tableRow(year: o.y + (o.partial ? "*" : ""), cells: [
                        (baseUsdK(o.usd), baseLakh(o.inr)),
                        (baseLakh(o.spent), o.big != 0 ? "+" + baseLakh(o.big) + " big" : nil),
                        (baseLakh(o.final), o.final != nil && o.inr > 0 ? "\(Int((o.final! / o.inr * 100).rounded()))% saved" : nil),
                        (baseLakh(o.nw), nil),
                    ], header: false)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 4)
            .background(T.surface, in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))
            Text("Earned is after business costs. Spent is you, family, self improvement, travel and charity; big one-offs (like the house) are shown under it and kept out of Kept. Kept is your Final Earning. * means the year is not finished.")
                .font(.footnote).foregroundStyle(T.muted).fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
        }
    }

    /// One grouped row (hairline above every year row; the header row has none).
    private func tableRow(year: String, cells: [(String, String?)], header: Bool) -> some View {
        HStack(alignment: .top, spacing: 0) {
            tableText(year, header: header, year: true)
                .frame(width: 50, alignment: .leading)
            ForEach(cells.indices, id: \.self) { i in
                VStack(alignment: .trailing, spacing: 1) {
                    tableText(cells[i].0, header: header, year: false)
                    if let sub = cells[i].1 {
                        Text(sub).font(.caption2).foregroundStyle(T.muted).monospacedDigit()
                            .multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .padding(.vertical, header ? 8 : 11)
        .overlay(alignment: .top) { if !header { Rectangle().fill(T.line).frame(height: 0.5) } }
        .accessibilityElement(children: .combine)
    }

    private func tableText(_ s: String, header: Bool, year: Bool) -> some View {
        Group {
            if header {
                Text(s).font(.system(.caption, weight: .semibold)).foregroundStyle(T.muted)
                    .multilineTextAlignment(year ? .leading : .trailing)
            } else {
                Text(s).font(.system(.subheadline, weight: year ? .semibold : .regular)).foregroundStyle(T.fg)
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
            }
        }
        .padding(.horizontal, 4)
    }

    // MARK: where the money went

    @ViewBuilder
    private func spendingCard(_ all: [BaseMoneyMonth]) -> some View {
        let years = Array(Set(all.filter { $0["my"] != nil }.map { String($0.ym.prefix(4)) })).sorted()
        if let latest = years.last {
            let y = spendYear.flatMap { years.contains($0) ? $0 : nil } ?? latest
            let months = all.filter { $0.ym.hasPrefix(y) }
            let sum: (String) -> Double = { k in months.reduce(0.0) { $0 + ($1[k] ?? 0) } }
            let total = BASE_LIFE.reduce(0) { $0 + sum($1.key) }
            let n = Double(max(1, months.count))
            let cells: [BaseCellModel] = BASE_LIFE.map { c in
                let v = sum(c.key)
                return .init(label: c.name, value: baseLakh(v),
                             note: "\(total != 0 ? Int((v / total * 100).rounded()) : 0)% · avg \(baseLakh(v / n))/mo")
            } + [.init(label: "Big one-offs", value: baseLakh(sum("big")), note: "not in Kept")]

            BaseSection("Where the money went", detail: "\(y) · \(months.count) month\(months.count > 1 ? "s" : "")") {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(years, id: \.self) { yr in
                            BaseChip(title: yr, on: yr == y) {
                                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { spendYear = yr }
                            }
                        }
                    }
                }
                .scrollClipDisabled()
                BaseCard {
                    BaseGrid(items: cells, columns: 2) { $0.view }
                    BaseLegend(items: BASE_LIFE.map { ($0.name, $0.color) })
                        .padding(.top, 4)
                    BaseSpendChart(months: months)
                }
            }
        }
    }
}

/// Data for one record cell, so grids can be built from arrays.
struct BaseCellModel {
    let label: String
    let value: String
    var note: String? = nil
    var noteColor: Color = T.muted
    var noteBold = false
    var view: BaseCell { BaseCell(label: label, value: value, note: note, noteColor: noteColor, noteBold: noteBold) }
}

// MARK: - Close the month

/// Month picker, the 8 ₹ fields, a live preview and "Save month" (V2 §4.18).
private struct BaseCloseMonthCard: View {
    @Environment(Store.self) private var store
    @Environment(AppUI.self) private var ui
    @State private var picked: String?
    @State private var form: [String: String] = [:]
    @FocusState private var focus: String?

    private var current: String { String(Dates.todayKey().prefix(7)) }
    /// Nov 2026 → this month.
    private var options: [String] {
        var o: [String] = [], ym = BASE_FIRST_CLOSE_YM
        while ym <= current && o.count < 600 { o.append(ym); ym = baseYmAdd(ym, 1) }
        return o
    }
    /// Past months with nothing saved yet.
    private var toClose: [String] { options.filter { $0 < current && store.baseMonthCloses[$0] == nil } }
    /// The picked month, else the first one still to close, else this month.
    private var selected: String {
        if let p = picked, options.contains(p) { return p }
        return toClose.first ?? current
    }

    var body: some View {
        if !options.isEmpty {
            let sel = selected, saved = store.baseMonthCloses[sel] != nil
            BaseSection("Close the month", detail: toClose.isEmpty ? nil : "\(toClose.count) to close") {
                BaseCard {
                    monthMenu(sel)
                    Text(explanation(sel, saved: saved))
                        .font(.footnote).foregroundStyle(T.muted).fixedSize(horizontal: false, vertical: true)
                    BaseGrid(items: BASE_CLOSE_FIELDS.map(\.key), columns: 2, spacing: 10) { key in field(key) }
                    preview(sel)
                    Button("Save month") { save(sel) }
                        .buttonStyle(PrimaryButtonStyle())
                }
            }
            .onAppear { load(sel) }
            .onChange(of: sel) { _, s in load(s) }
            .onChange(of: store.baseMonthCloses[sel]) { _, _ in if focus == nil { load(sel) } }
        }
    }

    private func explanation(_ ym: String, saved: Bool) -> String {
        if ym == current && !saved {
            return "\(Dates.monthLong(ym)) is still running. Close it on the last day or early next month: 8 numbers, 2 minutes. Earnings and business costs come from your logs."
        }
        return saved ? "Saved. Change any number and save again."
                     : "Add the 8 numbers for \(Dates.monthLong(ym)). Earnings and business costs come from your logs."
    }

    private func optionLabel(_ ym: String) -> String {
        Dates.monthLong(ym) + (store.baseMonthCloses[ym] != nil ? " · saved" : ym == current ? " · in progress" : " · to close")
    }

    private func monthMenu(_ sel: String) -> some View {
        Menu {
            Picker("Month to close", selection: Binding(get: { sel }, set: { Haptic.tap(); picked = $0 })) {
                ForEach(options, id: \.self) { ym in Text(optionLabel(ym)).tag(ym) }
            }
        } label: {
            HStack {
                Text("Month").font(.subheadline).foregroundStyle(T.muted)
                Spacer(minLength: 8)
                Text(optionLabel(sel)).font(.system(.subheadline, weight: .semibold)).foregroundStyle(T.fg)
                    .lineLimit(1).minimumScaleFactor(0.8)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .semibold)).foregroundStyle(T.muted)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(T.surface2, in: RoundedRectangle(cornerRadius: T.radiusSmall, style: .continuous))
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Month to close")
    }

    private func field(_ key: String) -> some View {
        let label = BASE_CLOSE_FIELDS.first { $0.key == key }?.label ?? key
        return VStack(alignment: .leading, spacing: 6) {
            Text(label + " (₹)").font(.caption).foregroundStyle(T.muted).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            TextField("0", text: Binding(get: { form[key] ?? "" }, set: { form[key] = $0 }))
                .keyboardType(.decimalPad)
                .font(.body.monospacedDigit())
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(focus == key ? T.surface3 : T.surface2,
                            in: RoundedRectangle(cornerRadius: T.radiusSmall, style: .continuous))
                .focused($focus, equals: key)
                .accessibilityLabel(label + " in rupees")
        }
    }

    /// "Received $R − business ₹E = earned ₹X · kept ₹Y (N% saved)", live as you type.
    private func preview(_ ym: String) -> some View {
        let ks = store.baseMonthKeys(ym), recv = store.recvOf(ks), exp = store.expOf(ks)
        let inr = recv * store.baseFx - exp
        let spent = ["my", "fam", "self", "travel", "charity"].reduce(0) { $0 + (baseParse(form[$1] ?? "") ?? 0) }
        let kept = inr - spent
        return (Text("Received \(baseUsd(recv)) − business \(baseInr(exp)) = earned ")
            + Text(baseLakh(inr)).bold().foregroundStyle(T.fg)
            + Text(" · kept ")
            + Text(baseLakh(kept)).bold().foregroundStyle(T.fg)
            + Text(inr > 0 ? " (\(Int((kept / inr * 100).rounded()))% saved)" : ""))
            .font(.footnote).foregroundStyle(T.muted).monospacedDigit()
            .fixedSize(horizontal: false, vertical: true)
    }

    private func load(_ ym: String) {
        let c = store.baseMonthCloses[ym]?.object ?? [:]
        var f: [String: String] = [:]
        for k in BASE_CLOSE_FIELDS.map(\.key) { f[k] = c[k]?.double.map(baseJS) ?? "" }
        form = f
    }

    private func save(_ ym: String) {
        var o: JSONObject = [:]
        for k in BASE_CLOSE_FIELDS.map(\.key) { if let v = baseParse(form[k] ?? "") { o[k] = .number(v) } }
        guard !o.isEmpty else {
            Haptic.tap()
            ui.show("Add at least one number")
            return
        }
        focus = nil
        picked = ym            // stay on the saved month (V2 keeps the select's value)
        var all = store.baseMonthCloses
        all[ym] = .object(o)
        store.setSetting("mclose", .object(all))
        ui.tapped()
        ui.celebrate("\(Dates.monthLong(ym)) closed")
    }
}
