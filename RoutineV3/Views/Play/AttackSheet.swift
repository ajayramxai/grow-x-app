import SwiftUI

extension Store {
    /// V2 toggleWo: workout on/off, keeps the `train` routine block in step.
    func playToggleWorkout(_ k: String) {
        var d = data.days[k] ?? ["blocks": .object([:]), "focus": .object([:])]
        var blocks = d["blocks"]?.object ?? [:]
        if d.n("wo") >= 1 {
            d["wo"] = .number(0); d["woMin"] = nil
            if blocks["train"]?.string == "done" { blocks["train"] = nil }
        } else {
            d["wo"] = .number(1); blocks["train"] = .string("done")
        }
        d["blocks"] = .object(blocks)
        replaceDay(k, d)
    }
    /// V2 setWoMin: tapping the selected chip clears it.
    func playSetWorkoutMinutes(_ k: String, _ m: Int) {
        var d = data.days[k] ?? ["blocks": .object([:]), "focus": .object([:])]
        if Int(d.n("woMin")) == m { d["woMin"] = nil }
        else {
            d["woMin"] = .number(Double(m)); d["wo"] = .number(1)
            var blocks = d["blocks"]?.object ?? [:]; blocks["train"] = .string("done"); d["blocks"] = .object(blocks)
        }
        replaceDay(k, d)
    }
    private func replaceDay(_ k: String, _ d: JSONObject) {
        // Write each changed field through setValue so `updated` and saving stay consistent.
        let old = data.days[k] ?? [:]
        for key in Set(old.keys).union(d.keys) where key != "updated" && old[key] != d[key] { setValue(k, key, d[key]) }
    }
}

/// Log one score category (V2 §4.5 attack sheet): a summary (points, bar, why), the inputs as a
/// grouped list, an optional focus session, and Strike.
struct AttackSheet: View {
    @Environment(Store.self) private var store
    @Environment(AppUI.self) private var ui
    let id: String
    let dayKey: String
    let close: () -> Void

    private struct F { let k: String; let t: String; let step: Double; var u = ""; var sub: String? = nil }
    private var fields: [F] {
        switch id {
        case "work": return [F(k: "work", t: "Work hours", step: 0.5, u: "h"), F(k: "vMe", t: "Videos you edited", step: 1), F(k: "vTeam", t: "Videos team edited", step: 1)]
        case "earn": return [F(k: "earn", t: "Value created (\(store.currency))", step: 10, sub: "What today's finished work is worth, you + team")]
        case "brand": return [F(k: "brand", t: "Brand hours", step: 0.5, u: "h"), F(k: "posts", t: "Posts published", step: 1)]
        case "out": return [F(k: "out", t: "Messages sent", step: 1)]
        case "grow": return [F(k: "skill", t: "Skill learning", step: 0.5, u: "h"), F(k: "build", t: "Research & building", step: 0.5, u: "h"), F(k: "read", t: "Pages read", step: 5)]
        case "scr": return [F(k: "scr", t: "Social media / TV hours", step: 0.5, u: "h", sub: "Check Settings, Screen Time. Over your limit takes 5 points off the day.")]
        default: return []
        }
    }
    private var title: String {
        ["prio": "Top 3 priorities", "work": "Deep work", "earn": "Value created", "brand": "Personal brand", "out": "Client outreach",
         "grow": "Learn, build, read", "wo": "Workout", "scr": "Screen shield"][id] ?? id
    }

    var body: some View {
        let c = SCORE_PARTS.first { $0.id == id }!
        let d = store.day(dayKey)
        let p = store.part(c, d)
        let full = p.r >= 1
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    summary(c, p, d, full: full)
                    if id == "prio" {
                        group(footer: "P1 = 12.5 points, P2 = 7.5, P3 = 5.") {
                            ForEach(0..<3, id: \.self) { i in
                                PrioRow(dayKey: dayKey, index: i, placeholders: ["The one thing that makes today a win", "Second", "Third"])
                                if i < 2 { divider(inset: 44) }
                            }
                        }
                    } else if id == "wo" {
                        workout(d)
                    } else {
                        group {
                            ForEach(fields, id: \.k) { f in
                                StepperRow(title: f.t, sub: sub(f), day: dayKey, field: f.k, step: f.step)
                                if f.k != fields.last?.k { divider(inset: 0) }
                            }
                        }
                    }
                    VStack(spacing: 10) {
                        if ["work", "brand", "grow"].contains(id) {
                            Button {
                                close()
                                Flows.shared.openFocus(dayKey: dayKey, category: id == "grow" ? "skill" : id)
                            } label: {
                                Label("Start a focus session", systemImage: "play.fill")
                            }
                            .buttonStyle(SecondaryButtonStyle(fullWidth: true))
                        }
                        Button { Haptic.hit(); close() } label: { Text("Strike") }
                            .buttonStyle(PrimaryButtonStyle())
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(T.bg)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { close() }.fontWeight(.semibold)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") {
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .presentationDragIndicator(.visible)
    }

    // MARK: pieces

    /// Points (or penalty state), a progress bar and the why line.
    private func summary(_ c: ScorePart, _ p: PartResult, _ d: JSONObject, full: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: attackSymbol(id))
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(full ? T.good : c.pen ? T.bad : T.accent)
                    .frame(width: 40, height: 40)
                    .background(T.surface2, in: Circle())
                if c.pen {
                    Text(full ? "Safe · no penalty" : "Over the limit · −5")
                        .font(.system(.title3, weight: .bold))
                        .foregroundStyle(full ? T.good : T.bad)
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(fmtNum(p.got)).font(T.number(34, .bold)).monospacedDigit()
                            .contentTransition(.numericText())
                        Text("/ \(Int(c.pts)) points").font(.subheadline).foregroundStyle(T.muted)
                    }
                }
                Spacer(minLength: 0)
            }
            Bar(value: p.r, color: full ? T.good : c.pen ? T.bad : T.accent, height: 6)
            Text(store.why(id, d)).font(.footnote).foregroundStyle(T.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: p.got)
    }

    /// Inset-grouped block: rows on a grey card, optional header and footer.
    private func group<Content: View>(header: String? = nil, footer: String? = nil, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let header { Label11(header).padding(.horizontal, 16) }
            VStack(spacing: 0) { content() }
                .padding(.horizontal, 16).padding(.vertical, 4)
                .background(T.surface, in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))
            if let footer { Text(footer).font(.footnote).foregroundStyle(T.muted).padding(.horizontal, 16) }
        }
    }

    private func divider(inset: CGFloat) -> some View {
        Divider().overlay(T.line).padding(.leading, inset)
    }

    private func sub(_ f: F) -> String {
        if f.k == "scr" { return (f.sub.map { $0 + " · " } ?? "") + "limit \(fmtNum(store.screenLimit(store.day(dayKey))))h" }
        let tg = store.setting(f.k)
        let target = tg > 0 ? "target \(fmtNum(tg))\(f.u)" : nil
        return [f.sub, target].compactMap { $0 }.joined(separator: " · ")
    }

    @ViewBuilder
    private func workout(_ d: JSONObject) -> some View {
        let on = d.n("wo") >= 1
        group {
            Toggle(isOn: Binding(get: { on }, set: { _ in
                Haptic.tap(); ui.tapped(); store.playToggleWorkout(dayKey)
            })) {
                Text("Workout done").font(.body.weight(.semibold))
            }
            .tint(T.good)
            .frame(minHeight: 50)
        }
        VStack(alignment: .leading, spacing: 8) {
            Label11("How long?").padding(.horizontal, 16)
            HStack(spacing: 8) {
                ForEach([15, 30, 45, 60, 90], id: \.self) { m in
                    let sel = Int(d.n("woMin")) == m
                    Button {
                        Haptic.tap(); ui.tapped(); store.playSetWorkoutMinutes(dayKey, m)
                    } label: {
                        Text(m < 60 ? "\(m) min" : m == 60 ? "1 hr" : "1.5 hr")
                            .font(.subheadline.weight(sel ? .semibold : .regular))
                            .foregroundStyle(sel ? Color.black : T.fg)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .background(sel ? T.fg : T.surface2, in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(sel ? .isSelected : [])
                }
            }
        }
        group(header: "Fuel", footer: "Tracked in Fitness. No points.") {
            StepperRow(title: "Calories", sub: "target \(fmtInt(store.setting("kcal")))", day: dayKey, field: "kcal", step: 100)
            divider(inset: 0)
            StepperRow(title: "Protein (g)", sub: "target \(fmtInt(store.setting("pro")))g", day: dayKey, field: "pro", step: 10)
        }
    }
}
