import SwiftUI

/// Goals tab (V2 §1.4, §2.3): large title, a native Business / Brand / Fitness segmented control,
/// then the selected sub-view. The selected sub-view lives in `Nav.goalSub`, so the Play goal
/// rings can open the matching one.
struct GoalsView: View {
    @Environment(Nav.self) private var nav

    var body: some View {
        @Bindable var nav = nav
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        Picker("Goal area", selection: $nav.goalSub) {
                            ForEach(GoalSub.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)

                        switch nav.goalSub {
                        case .biz: GoalsBusinessView()
                        case .brand: GoalsBrandView(proxy: proxy)
                        case .fit: GoalsFitnessView(proxy: proxy)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 4)
                    .padding(.bottom, 32)
                    .frame(maxWidth: 640)
                    .frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .background(T.bg.ignoresSafeArea())
            .navigationTitle("Goals")
            .navigationBarTitleDisplayMode(.large)
            .modifier(GoalsKeyboardDone())
        }
        .onChange(of: nav.goalSub) { _, _ in goalsEndEditing() }
        .onAppear { GoalsState.shared.rollOverIfNeeded() }
    }
}
