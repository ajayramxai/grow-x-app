import SwiftUI

// Hero, monsters and Bolt, redrawn from V2's SVGs (docs/V2-SPEC.md §8.7–8.9).
// Colours follow the app palette (Apple's dark system colours): the accent yellow, soft
// whites, graphite greys, and one system colour per monster. Shapes are unchanged.

private func rr(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> Path {
    Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r)
}
private func circle(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat) -> Path {
    Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
}
private func ellipse(_ cx: CGFloat, _ cy: CGFloat, _ rx: CGFloat, _ ry: CGFloat) -> Path {
    Path(ellipseIn: CGRect(x: cx - rx, y: cy - ry, width: rx * 2, height: ry * 2))
}
private let YEL = T.accent, YEL_DEEP = Color(hex: 0xD9B200), CREAM = Color(hex: 0xF2F2F7), INK = Color(hex: 0x1C1C1E)
private let GRAPHITE = Color(hex: 0x3A3A3C), PAPER = Color(hex: 0xD1D1D6)
/// Monster body colours by index (Doomscroll, Captain Snooze, The Excuse, Distraction, Busy Work):
/// Apple's dark-mode red, indigo, mint, orange and grey.
private let MON_COLORS: [UInt32] = [0xFF6961, 0x7D7AFF, 0x66D4CF, 0xFF9F0A, 0x8E8E93]

/// Chunky yellow robot-knight. Gear unlocks: sword L5, shield L8, cape L12, crown L16.
struct HeroArt: View {
    var level: Int
    var body: some View {
        Canvas { ctx, size in
            let s = min(size.width / 100, size.height / 124)
            ctx.translateBy(x: (size.width - 100 * s) / 2, y: (size.height - 124 * s) / 2)
            ctx.scaleBy(x: s, y: s)
            ctx.fill(ellipse(50, 118, 30, 5), with: .color(.black.opacity(0.3)))
            if level >= 12 {
                var cape = Path(); cape.move(to: .init(x: 30, y: 52)); cape.addLine(to: .init(x: 22, y: 108))
                cape.addLine(to: .init(x: 78, y: 108)); cape.addLine(to: .init(x: 70, y: 52)); cape.closeSubpath()
                ctx.fill(cape, with: .color(T.bad))
            }
            ctx.fill(rr(35, 88, 11, 26, 4), with: .color(GRAPHITE))
            ctx.fill(rr(54, 88, 11, 26, 4), with: .color(GRAPHITE))
            ctx.fill(rr(28, 50, 44, 44, 12), with: .color(YEL))
            ctx.fill(rr(44, 58, 12, 20, 3), with: .color(YEL_DEEP))
            ctx.fill(rr(18, 54, 12, 30, 6), with: .color(YEL))
            ctx.fill(rr(70, 54, 12, 30, 6), with: .color(YEL))
            ctx.fill(circle(50, 32, 21), with: .color(CREAM))
            ctx.fill(rr(33, 27, 34, 12, 6), with: .color(INK))
            ctx.fill(rr(36, 30, 10, 3, 1.5), with: .color(YEL))
            ctx.fill(Path(CGRect(x: 32, y: 15, width: 36, height: 5)), with: .color(YEL))
            if level >= 16 {
                var cr = Path()
                cr.move(to: .init(x: 34, y: 12)); cr.addLine(to: .init(x: 40, y: 20)); cr.addLine(to: .init(x: 50, y: 8))
                cr.addLine(to: .init(x: 60, y: 20)); cr.addLine(to: .init(x: 66, y: 12)); cr.addLine(to: .init(x: 66, y: 22))
                cr.addLine(to: .init(x: 34, y: 22)); cr.closeSubpath()
                ctx.fill(cr, with: .color(YEL)); ctx.stroke(cr, with: .color(INK), lineWidth: 1.5)
            }
            if level >= 5 {
                var c2 = ctx
                c2.translateBy(x: 78, y: 70); c2.rotate(by: .degrees(-35)); c2.translateBy(x: -78, y: -70)
                c2.fill(rr(76, 20, 6, 46, 2), with: .color(CREAM))
                c2.fill(rr(69, 64, 20, 5, 2), with: .color(YEL))
                c2.fill(rr(76, 68, 6, 12, 2), with: .color(INK))
            }
            if level >= 8 {
                var sh = Path()
                sh.move(to: .init(x: 10, y: 62)); sh.addLine(to: .init(x: 32, y: 62)); sh.addLine(to: .init(x: 32, y: 80))
                sh.addQuadCurve(to: .init(x: 21, y: 96), control: .init(x: 32, y: 92))
                sh.addQuadCurve(to: .init(x: 10, y: 80), control: .init(x: 10, y: 92)); sh.closeSubpath()
                ctx.fill(sh, with: .color(GRAPHITE)); ctx.stroke(sh, with: .color(YEL), lineWidth: 3)
                var cross = Path(); cross.move(to: .init(x: 21, y: 67)); cross.addLine(to: .init(x: 21, y: 88))
                cross.move(to: .init(x: 14, y: 75)); cross.addLine(to: .init(x: 28, y: 75))
                ctx.stroke(cross, with: .color(YEL), lineWidth: 2.5)
            }
        }
        .aspectRatio(100 / 124, contentMode: .fit)
    }
}

enum MonState { case ok, dizzy, ko }

struct MonsterArt: View {
    var index: Int
    var state: MonState
    var body: some View {
        Canvas { ctx, size in
            let s = min(size.width / 124, size.height / 116)
            ctx.translateBy(x: (size.width - 124 * s) / 2, y: (size.height - 116 * s) / 2)
            ctx.scaleBy(x: s, y: s)
            ctx.fill(ellipse(60, 110, 40, 5), with: .color(.black.opacity(0.3)))
            var b = ctx
            if state == .dizzy { b.translateBy(x: 60, y: 100); b.rotate(by: .degrees(-6)); b.translateBy(x: -60, y: -100) }
            if state == .ko { b.translateBy(x: 60, y: 100); b.rotate(by: .degrees(-80)); b.translateBy(x: -60, y: -100); b.translateBy(x: -30, y: 20) }
            let col = Color(hex: MON_COLORS[index % MON_COLORS.count])
            if index == 4 {
                b.fill(rr(22, 30, 76, 72, 14), with: .color(col))
            } else {
                var body = Path()
                body.move(to: .init(x: 18, y: 98)); body.addQuadCurve(to: .init(x: 60, y: 24), control: .init(x: 12, y: 40))
                body.addQuadCurve(to: .init(x: 102, y: 98), control: .init(x: 108, y: 40))
                body.addQuadCurve(to: .init(x: 60, y: 102), control: .init(x: 84, y: 110))
                body.addQuadCurve(to: .init(x: 18, y: 98), control: .init(x: 36, y: 110)); body.closeSubpath()
                b.fill(body, with: .color(col))
            }
            if state != .ok {
                var x = Path()
                for cx in [43.0, 77.0] {
                    x.move(to: .init(x: cx - 6, y: 51)); x.addLine(to: .init(x: cx + 6, y: 63))
                    x.move(to: .init(x: cx + 6, y: 51)); x.addLine(to: .init(x: cx - 6, y: 63))
                }
                b.stroke(x, with: .color(INK), style: .init(lineWidth: 4, lineCap: .round))
                var m = Path(); m.move(to: .init(x: 48, y: 84)); m.addQuadCurve(to: .init(x: 72, y: 84), control: .init(x: 60, y: 76))
                b.stroke(m, with: .color(INK), style: .init(lineWidth: 4, lineCap: .round))
            } else {
                drawFace(&b)
            }
            drawAccessory(&b)
        }
        .aspectRatio(124 / 116, contentMode: .fit)
        .overlay(alignment: .top) {
            if state == .dizzy { DizzyStars().frame(width: 44, height: 22).offset(y: 2) }
        }
        .opacity(state == .ko ? 0.45 : 1)
    }

    private func drawFace(_ c: inout GraphicsContext) {
        let round = StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round)
        switch index % 5 {
        case 0: // Doomscroll
            for cx in [43.0, 77.0] { c.fill(circle(cx, 56, 11), with: .color(.white)); c.fill(circle(cx + 4, 59, 4), with: .color(INK)) }
            var m = Path(); m.move(to: .init(x: 42, y: 78)); m.addQuadCurve(to: .init(x: 78, y: 78), control: .init(x: 60, y: 102)); m.closeSubpath()
            c.fill(m, with: .color(INK))
            var teeth = Path(); teeth.move(to: .init(x: 45, y: 79))
            for i in 0..<6 { teeth.addLine(to: .init(x: 48 + Double(i) * 5, y: i % 2 == 0 ? 84 : 79)) }
            c.stroke(teeth, with: .color(.white), lineWidth: 2)
        case 1: // Captain Snooze
            var e = Path()
            for cx in [43.0, 77.0] { e.move(to: .init(x: cx - 8, y: 56)); e.addQuadCurve(to: .init(x: cx + 8, y: 56), control: .init(x: cx, y: 64)) }
            c.stroke(e, with: .color(INK), style: round)
            c.fill(ellipse(60, 82, 6, 4.5), with: .color(INK))
        case 2: // The Excuse
            for cx in [43.0, 77.0] { c.fill(circle(cx, 58, 10), with: .color(.white)); c.fill(circle(cx - 4, 58, 4), with: .color(INK)) }
            var br = Path(); br.move(to: .init(x: 33, y: 42)); br.addLine(to: .init(x: 52, y: 47)); br.move(to: .init(x: 87, y: 42)); br.addLine(to: .init(x: 68, y: 47))
            c.stroke(br, with: .color(INK), style: round)
            var m = Path(); m.move(to: .init(x: 46, y: 82))
            m.addQuadCurve(to: .init(x: 53, y: 82), control: .init(x: 49.5, y: 77)); m.addQuadCurve(to: .init(x: 60, y: 82), control: .init(x: 56.5, y: 87))
            m.addQuadCurve(to: .init(x: 67, y: 82), control: .init(x: 63.5, y: 77)); m.addQuadCurve(to: .init(x: 74, y: 82), control: .init(x: 70.5, y: 87))
            c.stroke(m, with: .color(INK), style: round)
        case 3: // Distraction
            for cx in [43.0, 77.0] {
                c.fill(circle(cx, 56, 11), with: .color(.white))
                var sp = Path(); var a = 0.0; sp.move(to: .init(x: cx, y: 56))
                while a < 12 { let r = a * 0.7; sp.addLine(to: .init(x: cx + cos(a) * r, y: 56 + sin(a) * r)); a += 0.4 }
                c.stroke(sp, with: .color(INK), lineWidth: 1.6)
            }
            var m = Path(); m.move(to: .init(x: 46, y: 80)); m.addQuadCurve(to: .init(x: 74, y: 80), control: .init(x: 60, y: 92))
            c.stroke(m, with: .color(INK), style: round)
        default: // Busy Work
            var e = Path()
            for cx in [43.0, 77.0] {
                e.move(to: .init(x: cx - 7, y: 60)); e.addLine(to: .init(x: cx + 7, y: 60))
                e.move(to: .init(x: cx - 8, y: 50)); e.addQuadCurve(to: .init(x: cx + 8, y: 50), control: .init(x: cx, y: 43))
            }
            var m = Path(); m.move(to: .init(x: 48, y: 82)); m.addLine(to: .init(x: 72, y: 82)); e.addPath(m)
            c.stroke(e, with: .color(INK), style: round)
        }
    }

    private func drawAccessory(_ c: inout GraphicsContext) {
        switch index % 5 {
        case 0:
            var p = c; p.translateBy(x: 102, y: 66); p.rotate(by: .degrees(14)); p.translateBy(x: -102, y: -66)
            let ph = rr(91, 48, 22, 36, 4)
            p.fill(ph, with: .color(INK)); p.stroke(ph, with: .color(CREAM), lineWidth: 2)
            for (i, w) in [14.0, 10, 12].enumerated() { p.fill(rr(95, 55 + Double(i) * 8, w, 3, 1.5), with: .color(T.grow)) }
        case 1:
            var cap = Path(); cap.move(to: .init(x: 34, y: 34)); cap.addLine(to: .init(x: 86, y: 34)); cap.addLine(to: .init(x: 96, y: 8)); cap.closeSubpath()
            c.fill(cap, with: .color(GRAPHITE))
            c.fill(circle(96, 8, 5), with: .color(CREAM))
            c.draw(Text("Z").font(.system(size: 15, weight: .bold, design: .rounded)).foregroundColor(CREAM), at: .init(x: 108, y: 22))
            c.draw(Text("z").font(.system(size: 11, weight: .bold, design: .rounded)).foregroundColor(CREAM), at: .init(x: 117, y: 10))
        case 2:
            let bub = rr(82, 4, 38, 22, 10)
            c.fill(bub, with: .color(CREAM))
            var tail = Path(); tail.move(to: .init(x: 88, y: 24)); tail.addLine(to: .init(x: 84, y: 34)); tail.addLine(to: .init(x: 96, y: 25)); tail.closeSubpath()
            c.fill(tail, with: .color(CREAM))
            c.draw(Text("but…").font(.system(size: 11, weight: .semibold, design: .rounded)).foregroundColor(INK), at: .init(x: 101, y: 15))
        case 3:
            for (x, y) in [(16.0, 20.0), (106.0, 18.0)] {
                var bell = Path()
                bell.move(to: .init(x: x - 8, y: y + 8)); bell.addQuadCurve(to: .init(x: x, y: y - 9), control: .init(x: x - 8, y: y - 9))
                bell.addQuadCurve(to: .init(x: x + 8, y: y + 8), control: .init(x: x + 8, y: y - 9)); bell.closeSubpath()
                c.fill(bell, with: .color(CREAM)); c.fill(circle(x, y + 10, 2.5), with: .color(CREAM))
                c.fill(circle(x + 7, y - 7, 4), with: .color(T.bad))
            }
        default:
            var p = c; p.translateBy(x: 60, y: 26); p.rotate(by: .degrees(-6)); p.translateBy(x: -60, y: -26)
            p.fill(rr(36, 24, 48, 7, 1), with: .color(PAPER))
            p.fill(rr(38, 18, 46, 7, 1), with: .color(CREAM))
            p.fill(rr(35, 12, 47, 7, 1), with: .color(PAPER))
            var drop = Path(); drop.move(to: .init(x: 104, y: 40)); drop.addQuadCurve(to: .init(x: 104, y: 54), control: .init(x: 96, y: 50))
            drop.addQuadCurve(to: .init(x: 104, y: 40), control: .init(x: 112, y: 50))
            c.fill(drop, with: .color(T.grow))
        }
    }
}

private struct DizzyStars: View {
    @State private var spin = false
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "star.fill"); Image(systemName: "star.fill")
        }
        .font(.system(size: 11)).foregroundStyle(YEL)
        .rotationEffect(.degrees(spin ? 360 : 0))
        .onAppear { withAnimation(.linear(duration: 2.4).repeatForever(autoreverses: false)) { spin = true } }
    }
}

enum BoltMood { case neutral, happy, stern }

/// Coach Bolt, the yellow robot.
struct BoltArt: View {
    var mood: BoltMood = .happy
    var body: some View {
        Canvas { ctx, size in
            let s = min(size.width / 64, size.height / 72)
            ctx.translateBy(x: (size.width - 64 * s) / 2, y: (size.height - 72 * s) / 2)
            ctx.scaleBy(x: s, y: s)
            var ant = Path(); ant.move(to: .init(x: 32, y: 5)); ant.addLine(to: .init(x: 32, y: 13))
            ctx.stroke(ant, with: .color(YEL), lineWidth: 3)
            let led: Color = mood == .happy ? T.good : mood == .stern ? T.bad : T.fg
            ctx.fill(circle(32, 5, 3.5), with: .color(led))
            ctx.fill(rr(3, 24, 6, 12, 3), with: .color(YEL)); ctx.fill(rr(55, 24, 6, 12, 3), with: .color(YEL))
            ctx.fill(rr(8, 12, 48, 36, 13), with: .color(YEL))
            ctx.fill(rr(14, 20, 36, 19, 9.5), with: .color(T.accentInk))
            switch mood {
            case .happy:
                var e = Path(); e.move(to: .init(x: 21, y: 32)); e.addQuadCurve(to: .init(x: 29, y: 32), control: .init(x: 25, y: 26))
                e.move(to: .init(x: 35, y: 32)); e.addQuadCurve(to: .init(x: 43, y: 32), control: .init(x: 39, y: 26))
                ctx.stroke(e, with: .color(T.fg), style: .init(lineWidth: 3, lineCap: .round))
            case .neutral:
                ctx.fill(circle(25, 29.5, 3.6), with: .color(T.fg)); ctx.fill(circle(39, 29.5, 3.6), with: .color(T.fg))
            case .stern:
                var br = Path(); br.move(to: .init(x: 20, y: 25)); br.addLine(to: .init(x: 29, y: 28)); br.move(to: .init(x: 44, y: 25)); br.addLine(to: .init(x: 35, y: 28))
                ctx.stroke(br, with: .color(T.fg), style: .init(lineWidth: 2.5, lineCap: .round))
                ctx.fill(circle(25, 32, 2.6), with: .color(T.fg)); ctx.fill(circle(39, 32, 2.6), with: .color(T.fg))
            }
            let bd = rr(18, 51, 28, 17, 7)
            ctx.fill(bd, with: .color(T.surface2)); ctx.stroke(bd, with: .color(YEL), lineWidth: 2.5)
            ctx.fill(circle(32, 59.5, 3.2), with: .color(YEL))
        }
        .aspectRatio(64 / 72, contentMode: .fit)
    }
}

/// Gentle up-down bob used by the hero, monsters and Bolt.
struct Bob: ViewModifier {
    var amount: CGFloat = 4
    var duration: Double = 2.6
    var reverse = false
    @State private var up = false
    @Environment(\.accessibilityReduceMotion) private var reduce
    func body(content: Content) -> some View {
        content
            .offset(y: reduce ? 0 : (up != reverse ? -amount : 0))
            .onAppear {
                guard !reduce else { return }
                withAnimation(.easeInOut(duration: duration / 2).repeatForever(autoreverses: true)) { up = true }
            }
    }
}
extension View {
    func bob(_ amount: CGFloat = 4, _ duration: Double = 2.6, reverse: Bool = false) -> some View {
        modifier(Bob(amount: amount, duration: duration, reverse: reverse))
    }
}
