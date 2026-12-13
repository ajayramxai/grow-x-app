import SwiftUI

// The day's battle (V2 §2.1.5, §4.4). Today shows a compact card (monster, HP bar, one line);
// tapping it opens the full arena in a sheet: hero vs monster, HP bar with the win line,
// banner, damage numbers and the score breakdown.

/// A floating damage (−12) or heal (+3) number.
struct ArenaFloater: Identifiable { let id = UUID(); let text: String; let color: Color }

// MARK: - Compact card (Today)

/// Today's monster in one row. Owns the hit feedback on Today (damage number, monster recoil,
/// heavy haptic) and the "productive day" celebration, so they fire wherever the score is logged.
struct BattleCard: View {
    @Environment(Store.self) private var store
    @Environment(AppUI.self) private var ui
    let dayKey: String
    let open: () -> Void

    @State private var lastScore: [String: Int] = [:]
    @State private var hurtTick = 0
    @State private var floaters: [ArenaFloater] = []

    var body: some View {
        let raw = store.score(dayKey), sc = raw ?? 0
        let keep = Int(store.keep)
        let rest = store.isRest(dayKey)
        let won = sc >= keep || rest
        let past = dayKey < Dates.todayKey()
        let hp = max(0, 100 - sc)
        let mi = store.monIdx(dayKey), mon = MONS[mi]
        let mstate: MonState = sc >= 100 ? .ko : won ? .dizzy : .ok

        Button { Haptic.tap(); open() } label: {
            HStack(spacing: 14) {
                MonsterArt(index: mi, state: mstate)
                    .frame(width: 54, height: 54)
                    .modifier(Recoil(trigger: hurtTick))
                VStack(alignment: .leading, spacing: 7) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(mon.name).font(.headline).foregroundStyle(T.fg).lineLimit(1)
                        Spacer(minLength: 8)
                        Text("\(hp) HP")
                            .font(.subheadline.weight(.semibold)).monospacedDigit()
                            .foregroundStyle(T.muted)
                            .contentTransition(.numericText())
                    }
                    HPBar(hp: hp, keep: keep)
                    Text(line(sc: sc, raw: raw, keep: keep, won: won, rest: rest, past: past, mon: mon))
                        .font(.footnote).foregroundStyle(T.muted).lineLimit(1)
                }
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold)).foregroundStyle(T.dim)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(T.surface, in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: T.radius, style: .continuous))
            .overlay(alignment: .topLeading) {
                ZStack { ForEach(floaters) { FloatNumber(text: $0.text, color: $0.color) } }
                    .padding(.leading, 30).padding(.top, 4)
            }
        }
        .buttonStyle(PressScale(scale: 0.98))
        .accessibilityLabel("\(mon.name), \(hp) HP. \(line(sc: sc, raw: raw, keep: keep, won: won, rest: rest, past: past, mon: mon))")
        .accessibilityHint("Opens the battle and score breakdown")
        .onAppear { lastScore[dayKey] = sc }
        .onChange(of: sc) { old, new in hit(from: lastScore[dayKey] ?? old, to: new, rest: rest, mon: mon) }
        .onChange(of: dayKey) { _, k in lastScore[k] = store.score(k) ?? 0 }
    }

    private func line(sc: Int, raw: Int?, keep: Int, won: Bool, rest: Bool, past: Bool, mon: Monster) -> String {
        if rest { return "Rest day · streak protected" }
        if sc >= 100 { return "Perfect day. Nothing left to hit" }
        if won { return "Down · \(tierName(sc).lowercased()) day" }
        if past && raw != nil { return "Survived · \(sc) points" }
        return "\(max(0, keep - sc)) points to a productive day"
    }

    private func hit(from prev: Int, to new: Int, rest: Bool, mon: Monster) {
        lastScore[dayKey] = new
        guard Date().timeIntervalSince(ui.lastTap) < 2.5, new != prev else { return }
        let delta = new - prev
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
            floaters.append(delta > 0 ? .init(text: "−\(delta)", color: T.bad) : .init(text: "+\(-delta)", color: T.good))
        }
        if delta > 0 { hurtTick += 1; Haptic.hit() }
        let keep = Int(store.keep)
        if !rest && prev < keep && new >= keep { ui.celebrate("Productive day. \(mon.name) down") }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) { if !floaters.isEmpty { floaters.removeFirst() } }
    }
}

// MARK: - Battle sheet

/// The full arena plus the per-part score breakdown.
struct BattleSheet: View {
    let dayKey: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    ArenaView(dayKey: dayKey, primary: false)
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader("Score breakdown")
                        ScoreBreakdown(dayKey: dayKey)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 32)
            }
            .background(T.bg)
            .navigationTitle("Battle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }
}

// MARK: - Full arena

/// Hero vs the day's monster, HP bar with the win line, the message, a result banner and
/// damage numbers. `primary` = this view also plays the haptic and the celebration (off in the
/// sheet, where the Today card underneath already does it).
struct ArenaView: View {
    @Environment(Store.self) private var store
    @Environment(AppUI.self) private var ui
    let dayKey: String
    var primary = true

    @State private var lastScore: [String: Int] = [:]
    @State private var lungeTick = 0
    @State private var hurtTick = 0
    @State private var floaters: [ArenaFloater] = []

    var body: some View {
        let g = store.game()
        let raw = store.score(dayKey), sc = raw ?? 0
        let keep = Int(store.keep)
        let rest = store.isRest(dayKey)
        let won = sc >= keep || rest
        let past = dayKey < Dates.todayKey()
        let hp = max(0, 100 - sc)
        let mi = store.monIdx(dayKey), mon = MONS[mi]
        let mstate: MonState = sc >= 100 ? .ko : won ? .dizzy : .ok

        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .bottom) {
                HeroArt(level: g.level)
                    .frame(width: 92, height: 116)
                    .keyframeAnimator(initialValue: LungeValue(), trigger: lungeTick) { v, k in
                        v.offset(x: k.x).rotationEffect(.degrees(k.r))
                    } keyframes: { _ in
                        KeyframeTrack(\.x) { CubicKeyframe(52, duration: 0.16); CubicKeyframe(0, duration: 0.29) }
                        KeyframeTrack(\.r) { CubicKeyframe(8, duration: 0.16); CubicKeyframe(0, duration: 0.29) }
                    }
                    .zIndex(2)
                Spacer(minLength: 8)
                MonsterArt(index: mi, state: mstate)
                    .frame(width: 100, height: 116)
                    .modifier(Recoil(trigger: hurtTick))
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 8)
            .overlay(alignment: .topTrailing) {
                ZStack { ForEach(floaters) { FloatNumber(text: $0.text, color: $0.color) } }
                    .padding(.trailing, 40)
            }
            .overlay { banner(sc: sc, raw: raw, won: won, rest: rest, past: past, mon: mon) }

            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text(mon.name).font(.system(.title3, weight: .bold))
                    Spacer(minLength: 8)
                    Text("\(hp) / 100 HP")
                        .font(.subheadline.weight(.semibold)).monospacedDigit()
                        .foregroundStyle(T.muted)
                        .contentTransition(.numericText())
                }
                Text(mon.tag).font(.footnote).foregroundStyle(T.muted)
                HPBar(hp: hp, keep: keep)
                    .padding(.top, 2)
                if !won {
                    Text("Productive at \(100 - keep) HP").font(.caption).foregroundStyle(T.dim)
                }
            }
            Text(message(sc: sc, raw: raw, won: won, rest: rest))
                .font(.subheadline).foregroundStyle(T.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(T.surface, in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))
        .onAppear { lastScore[dayKey] = sc }
        .onChange(of: sc) { old, new in hit(from: lastScore[dayKey] ?? old, to: new, rest: rest, mon: mon) }
        .onChange(of: dayKey) { _, k in lastScore[k] = store.score(k) ?? 0 }
    }

    // MARK: banner + message

    @ViewBuilder
    private func banner(sc: Int, raw: Int?, won: Bool, rest: Bool, past: Bool, mon: Monster) -> some View {
        let spec: (String, String, Color)? = {
            if rest { return ("Rest day", "Streak protected", T.fg) }
            if won { return ("\(tierName(sc)) day", "\(sc) points · \(mon.name) down", T.good) }
            if past && raw != nil { return ("\(tierName(sc)) day", "\(sc) points · \(mon.name) survived", T.bad) }
            return nil
        }()
        if let (title, line, col) = spec {
            VStack(spacing: 2) {
                Text(title).font(.system(.title3, weight: .bold)).foregroundStyle(col)
                Text(line).font(.footnote).foregroundStyle(T.fg)
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: T.radiusSmall, style: .continuous))
            .environment(\.colorScheme, .dark)
            .transition(.scale(scale: 0.9).combined(with: .opacity))
            .allowsHitTesting(false)
        }
    }

    private func message(sc: Int, raw: Int?, won: Bool, rest: Bool) -> AttributedString {
        let d = store.day(dayKey)
        let open = SCORE_PARTS.filter { !$0.pen }.map { ($0, store.part($0, d)) }.filter { $0.1.left > 0.05 }.sorted { $0.1.left > $1.1.left }
        let fmt: (Double) -> String = { fmtNum($0, 1) }
        var md: String
        if rest { md = "Rest and recharge. Anything you log still counts." }
        else if won && sc >= 100 { md = "Perfect day. Nothing left to hit." }
        else if won {
            md = open.first.map { "Monster down. Extra hits are bonus XP: **\(ATK_NAME[$0.0.id]!)** for +\(fmt($0.1.left))." } ?? "Monster down."
        } else {
            md = "**\(max(0, Int(store.keep) - sc)) points** to a productive day" + (raw == nil ? "." : " (\(tierName(sc).lowercased()) now).")
            if let o = open.first { md += " Biggest hit: **\(ATK_NAME[o.0.id]!)** for \(fmt(o.1.left))." }
        }
        var a = (try? AttributedString(markdown: md)) ?? AttributedString(md)
        for run in a.runs where run.inlinePresentationIntent?.contains(.stronglyEmphasized) == true {
            a[run.range].foregroundColor = T.fg
        }
        return a
    }

    // MARK: hit effects

    private func hit(from prev: Int, to new: Int, rest: Bool, mon: Monster) {
        lastScore[dayKey] = new
        guard Date().timeIntervalSince(ui.lastTap) < 2.5, new != prev else { return }
        let delta = new - prev
        if delta > 0 {
            floaters.append(.init(text: "−\(delta)", color: T.bad))
            lungeTick += 1; hurtTick += 1
            if primary { Haptic.hit() }
        } else {
            floaters.append(.init(text: "+\(-delta)", color: T.good))
        }
        let keep = Int(store.keep)
        if primary && !rest && prev < keep && new >= keep { ui.celebrate("Productive day. \(mon.name) down") }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) { if !floaters.isEmpty { floaters.removeFirst() } }
    }
}

private struct LungeValue { var x: CGFloat = 0; var r: Double = 0 }

/// One short recoil when hit (no repeated shake).
private struct Recoil: ViewModifier {
    let trigger: Int
    func body(content: Content) -> some View {
        content.keyframeAnimator(initialValue: CGFloat(0), trigger: trigger) { v, x in
            v.offset(x: x)
        } keyframes: { _ in
            KeyframeTrack {
                LinearKeyframe(0, duration: 0.12)
                SpringKeyframe(9, duration: 0.12, spring: .snappy)
                SpringKeyframe(0, duration: 0.35, spring: .smooth)
            }
        }
    }
}

private struct FloatNumber: View {
    let text: String
    let color: Color
    @State private var go = false
    var body: some View {
        Text(text)
            .font(T.number(26, .bold)).foregroundStyle(color)
            .offset(y: go ? -44 : 6)
            .opacity(go ? 0 : 1)
            .onAppear { withAnimation(.easeOut(duration: 1.2)) { go = true } }
            .allowsHitTesting(false)
    }
}

/// Monster HP bar with the white win-line marker (productive once HP is left of it).
struct HPBar: View {
    let hp: Int
    let keep: Int
    var body: some View {
        GeometryReader { g in
            let low = hp <= 100 - keep
            ZStack(alignment: .leading) {
                Capsule().fill(T.surface2)
                Capsule().fill(T.bad.opacity(low ? 0.5 : 1))
                    .frame(width: g.size.width * CGFloat(hp) / 100)
                    .animation(.spring(response: 0.6, dampingFraction: 0.85), value: hp)
                RoundedRectangle(cornerRadius: 1, style: .continuous).fill(T.fg)
                    .frame(width: 2, height: 14)
                    .offset(x: g.size.width * CGFloat(100 - keep) / 100 - 1)
            }
        }
        .frame(height: 8)
        .padding(.vertical, 3)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(hp) of 100 HP, productive at \(100 - keep)")
    }
}

/// Per-part breakdown (§4.1.4): points, why, and a bar for each part, then the day level.
struct ScoreBreakdown: View {
    @Environment(Store.self) private var store
    let dayKey: String
    var body: some View {
        let d = store.day(dayKey), sc = store.score(dayKey) ?? 0, keep = store.keep
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(SCORE_PARTS) { c in
                    let p = store.part(c, d)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(c.title).font(.subheadline.weight(.semibold))
                            Spacer(minLength: 8)
                            Text(c.pen ? (p.got < 0 ? "−5 penalty" : "No penalty") : "\(fmtNum(p.got)) / \(Int(c.pts))")
                                .font(.subheadline.weight(.semibold)).monospacedDigit()
                                .foregroundStyle(c.pen && p.got < 0 ? T.bad : T.fg)
                        }
                        Text(store.why(c.id, d)).font(.footnote).foregroundStyle(T.muted)
                            .fixedSize(horizontal: false, vertical: true)
                        Bar(value: p.r, color: c.pen ? (p.r >= 1 ? T.good : T.bad) : p.r >= 1 ? T.good : T.accent, height: 4)
                            .padding(.top, 2)
                    }
                    .padding(.vertical, 12)
                    Divider().overlay(T.line)
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Day level").font(.subheadline.weight(.semibold))
                        Spacer(minLength: 8)
                        Text("\(sc) · \(tierName(sc))").font(.subheadline.weight(.semibold)).monospacedDigit()
                    }
                    Text(Double(sc) >= keep ? "Productive or better: streak kept" : "Need \(Int(keep) - sc) more points for a productive day")
                        .font(.footnote).foregroundStyle(T.muted)
                    Bar(value: min(1, Double(sc) / keep), color: Double(sc) >= keep ? T.good : T.accent, height: 4)
                        .padding(.top, 2)
                }
                .padding(.vertical, 12)
            }
            .padding(.horizontal, 16)
            .background(T.surface, in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))
            Text("Only output scores: priorities, work, value, outreach, brand, workout, learning and screen time.")
                .font(.footnote).foregroundStyle(T.muted)
                .padding(.horizontal, 4)
        }
    }
}
