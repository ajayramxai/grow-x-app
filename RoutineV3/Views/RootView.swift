import SwiftUI

enum Tab: String, CaseIterable, Identifiable {
    case play, journey, goals, stats, base
    var id: String { rawValue }
    var title: String {
        switch self {
        case .play: "Today"
        case .journey: "Journey"
        case .goals: "Goals"
        case .stats: "Stats"
        case .base: "Base"
        }
    }
    var icon: String {
        switch self {
        case .play: "sun.max.fill"
        case .journey: "map.fill"
        case .goals: "target"
        case .stats: "chart.bar.fill"
        case .base: "person.crop.circle.fill"
        }
    }
}

/// Which Goals sub-view is open (Business / Brand / Fitness). Shared so the Play goal rings can jump there.
enum GoalSub: String, CaseIterable { case biz = "Business", brand = "Brand", fit = "Fitness" }

@Observable
final class Nav {
    var tab: Tab = .play
    var goalSub: GoalSub = .biz
    /// Journey day sheet target (nil = closed). Any tab can open it.
    var journeyDay: String?
}

struct RootView: View {
    @Environment(Store.self) private var store
    @Environment(AppUI.self) private var ui
    @State private var nav = Nav()
    /// Chart callouts outside Stats (Stats keeps its own, which also hides on scroll).
    @State private var chartTips = StatsTipModel()
    @State private var showWin = false
    @Environment(\.scenePhase) private var phase

    var body: some View {
        @Bindable var nav = nav
        // Apple's own tab bar (glass on current iOS). Each tab keeps its own navigation.
        TabView(selection: $nav.tab) {
            ForEach(Tab.allCases) { t in
                tabContent(t)
                    .foregroundStyle(T.fg)
                    .background(T.bg.ignoresSafeArea())
                    // Running focus / scroll timers sit just above the tab bar, on every tab.
                    .safeAreaInset(edge: .bottom, spacing: 0) { FlowBars() }
                    .tabItem { Label(t.title, systemImage: t.icon) }
                    .tag(t)
            }
        }
        .tint(T.accent)
        .overlay(alignment: .bottom) {
            if let t = ui.toast {
                ToastView(text: t)
                    .padding(.bottom, 96 + CGFloat(Flows.shared.activeBars) * 66)
                    .allowsHitTesting(false)
            }
        }
        .overlay { ConfettiView(tick: ui.confettiTick) }
        .overlay {
            if showWin {
                WinMomentView { withAnimation(.easeOut(duration: 0.25)) { showWin = false } }
                    .transition(.opacity)
            }
        }
        .onChange(of: store.rev) { _, _ in checkWin() }
        .task { try? await Task.sleep(for: .seconds(1)); checkWin() }
        .onChange(of: phase) { _, p in if p == .active { checkWin() } }
        .onChange(of: Flows.shared.focusModeShown) { _, _ in checkWin() }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: ui.toast)
        .sheet(item: Binding(get: { nav.journeyDay.map { DayKeyBox(key: $0) } }, set: { nav.journeyDay = $0?.key })) { box in
            JourneyDaySheet(startKey: box.key)
        }
        .modifier(FlowsHost())
        .onChange(of: nav.tab) { _, _ in chartTips.hide() }
        .onAppear {
            // Test hook: launch with `-tab stats` (etc.) to open a tab directly.
            if let t = UserDefaults.standard.string(forKey: "tab"), let tab = Tab(rawValue: t) { nav.tab = tab }
        }
        // "Start focus" on a block notification: show Today behind the focus sheet.
        .onReceive(NotificationCenter.default.publisher(for: .routineShowToday)) { _ in nav.tab = .play }
        // Environment last, so every sheet presented above (journey day, flows) can read it.
        .environment(nav)
        .environment(Flows.shared)
        .environment(chartTips)
    }

    /// Shows the daily win card once today's score reaches the win line, when nothing else is on top.
    private func checkWin() {
        guard !showWin, WinMoment.isDue(store), !Flows.shared.focusModeShown, Flows.shared.sheet == nil,
              nav.journeyDay == nil else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
            guard !showWin, WinMoment.isDue(store), !Flows.shared.focusModeShown, Flows.shared.sheet == nil else { return }
            WinMoment.markShown()
            withAnimation(.easeOut(duration: 0.3)) { showWin = true }
        }
    }

    @ViewBuilder private func tabContent(_ t: Tab) -> some View {
        switch t {
        case .play: PlayView()
        case .journey: JourneyView()
        case .goals: GoalsView()
        case .stats: StatsView(onOpenReview: { Flows.shared.openReview() })
        case .base: BaseView()
        }
    }
}

struct DayKeyBox: Identifiable { let key: String; var id: String { key } }

/// Shown until a tab is built.
struct PlaceholderTab: View {
    let title: String
    var body: some View {
        VStack { Text(title).font(T.display(32)); Text("Coming next").foregroundStyle(T.muted) }
    }
}

/// Back bar used by Base sub-pages.
struct BackBar: View {
    let title: String
    let back: () -> Void
    var body: some View {
        HStack(spacing: 12) {
            Button { Haptic.tap(); back() } label: {
                HStack(spacing: 4) { Image(systemName: "chevron.left").font(.system(size: 13, weight: .bold)); Text("Base") }
                    .font(T.body(13, .bold))
                    .padding(.leading, 8).padding(.trailing, 12).padding(.vertical, 7)
                    .background(T.surface, in: Capsule()).overlay(Capsule().stroke(T.line))
            }
            .buttonStyle(.plain)
            Text(title).font(T.display(20))
            Spacer()
        }
    }
}
