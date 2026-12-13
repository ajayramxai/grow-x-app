import ActivityKit
import SwiftUI
import WidgetKit

// Focus session Live Activity: Lock Screen banner and Dynamic Island. Updated only by the app
// (no push); the countdown, progress bar and ring run by themselves. When the planned end
// passes, the content goes stale and the system redraws it as "Target reached".

/// Everything the views need, worked out once from the context.
struct FocusLive {
    let title: String
    let category: String
    let state: FocusActivityAttributes.ContentState
    let total: TimeInterval
    let reached: Bool

    init(_ ctx: ActivityViewContext<FocusActivityAttributes>) {
        title = ctx.attributes.title
        category = ctx.attributes.category
        state = ctx.state
        let planned = ctx.attributes.duration
        total = planned > 0 ? planned : max(60, ctx.state.endsAt.timeIntervalSince(ctx.state.startedAt))
        reached = !ctx.state.paused && (ctx.isStale || ctx.state.endsAt <= Date())
    }

    var paused: Bool { state.paused }

    var symbol: String {
        switch category {
        case "work": "briefcase.fill"
        case "brand": "megaphone.fill"
        case "skill": "book.fill"
        case "build": "hammer.fill"
        default: "timer"
        }
    }

    /// The span the progress bar fills over (planned length ending at `endsAt`, so a pause that
    /// moves the end keeps the bar right).
    var range: ClosedRange<Date> { timerRange(state.endsAt.addingTimeInterval(-total), state.endsAt) }
    var pausedProgress: Double { max(0, min(1, 1 - state.pausedRemaining / total)) }

    /// Big countdown: live while running, frozen while paused, counting up past the target.
    @ViewBuilder func countdown() -> some View {
        if paused {
            Text(W.clock(state.pausedRemaining))
        } else if reached {
            Text("+") + Text(state.endsAt, style: .timer)
        } else {
            Text(timerInterval: range, countsDown: true)
        }
    }

    @ViewBuilder func bar() -> some View {
        if paused {
            ProgressView(value: pausedProgress).tint(W.muted)
        } else if reached {
            ProgressView(value: 1).tint(W.good)
        } else {
            ProgressView(timerInterval: range, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                .tint(W.accent)
        }
    }

    var status: String {
        paused ? "Paused" : reached ? "Target reached" : "Ends \(W.time(state.endsAt))"
    }
}

struct FocusLockScreenView: View {
    let f: FocusLive

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: f.symbol)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(f.paused ? W.muted : W.accent)
                Text(f.title).font(.headline).foregroundStyle(.white).lineLimit(1)
                Spacer(minLength: 8)
                if f.paused {
                    Label("Paused", systemImage: "pause.fill").font(.subheadline.weight(.semibold)).foregroundStyle(W.muted)
                } else if f.reached {
                    Label("Target reached", systemImage: "checkmark.circle.fill").font(.subheadline.weight(.semibold))
                        .foregroundStyle(W.good)
                }
            }
            HStack(alignment: .lastTextBaseline) {
                f.countdown()
                    .font(W.number(46))
                    .monospacedDigit()
                    .foregroundStyle(f.paused ? W.muted : .white)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !f.paused && !f.reached {
                    Text("Ends \(W.time(f.state.endsAt))").font(.subheadline).foregroundStyle(W.muted)
                }
            }
            f.bar().progressViewStyle(.linear)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
    }
}

struct FocusLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FocusActivityAttributes.self) { ctx in
            FocusLockScreenView(f: FocusLive(ctx))
                .activityBackgroundTint(Color.black.opacity(0.88))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { ctx in
            let f = FocusLive(ctx)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 8) {
                        Image(systemName: f.symbol)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(f.paused ? W.muted : W.accent)
                            .frame(width: 32, height: 32)
                            .background(Color.white.opacity(0.12), in: Circle())
                        VStack(alignment: .leading, spacing: 0) {
                            Text(f.title).font(.subheadline.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                            Text(f.paused ? "Paused" : "Focus").font(.caption).foregroundStyle(W.muted)
                        }
                    }
                    .padding(.leading, 4)
                    .frame(maxHeight: .infinity, alignment: .center)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    f.countdown()
                        .font(W.number(30))
                        .monospacedDigit()
                        .foregroundStyle(f.paused ? W.muted : f.reached ? W.good : W.accent)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 120, maxHeight: .infinity, alignment: .trailing)
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 6) {
                        f.bar().progressViewStyle(.linear)
                        HStack {
                            Text(f.status)
                            Spacer()
                            Text("\(Int((f.total / 60).rounded())) min session")
                        }
                        .font(.caption)
                        .foregroundStyle(W.muted)
                    }
                    .padding(.horizontal, 4)
                    .padding(.top, 4)
                }
            } compactLeading: {
                Image(systemName: f.paused ? "pause.fill" : f.symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(f.paused ? W.muted : W.accent)
            } compactTrailing: {
                Group {
                    if f.reached {
                        Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(W.good)
                    } else {
                        f.countdown()
                            .font(W.number(15))
                            .monospacedDigit()
                            .foregroundStyle(f.paused ? W.muted : W.accent)
                            .multilineTextAlignment(.trailing)
                            .frame(width: f.total >= 3600 ? 60 : 44, alignment: .trailing)
                    }
                }
            } minimal: {
                if f.paused {
                    ProgressView(value: f.pausedProgress) { EmptyView() } currentValueLabel: {
                        Image(systemName: "pause.fill").font(.system(size: 8, weight: .bold))
                    }
                    .progressViewStyle(.circular)
                    .tint(W.muted)
                } else if f.reached {
                    Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(W.good)
                } else {
                    ProgressView(timerInterval: f.range, countsDown: true) { EmptyView() } currentValueLabel: {
                        Image(systemName: f.symbol).font(.system(size: 8, weight: .bold))
                    }
                    .progressViewStyle(.circular)
                    .tint(W.accent)
                }
            }
            .keylineTint(W.accent)
        }
    }
}

// MARK: - Previews

extension FocusActivityAttributes {
    static var preview: FocusActivityAttributes { .init(title: "Client work", category: "work", duration: 50 * 60) }
}

extension FocusActivityAttributes.ContentState {
    static var running: Self { .init(endsAt: .now.addingTimeInterval(32 * 60), startedAt: .now.addingTimeInterval(-18 * 60), paused: false, pausedRemaining: 0) }
    static var pausedSample: Self { .init(endsAt: .now.addingTimeInterval(20 * 60), startedAt: .now.addingTimeInterval(-30 * 60), paused: true, pausedRemaining: 20 * 60) }
}

#Preview("Focus · Lock Screen", as: .content, using: FocusActivityAttributes.preview) {
    FocusLiveActivityWidget()
} contentStates: {
    FocusActivityAttributes.ContentState.running
    FocusActivityAttributes.ContentState.pausedSample
}

#Preview("Focus · Island", as: .dynamicIsland(.expanded), using: FocusActivityAttributes.preview) {
    FocusLiveActivityWidget()
} contentStates: {
    FocusActivityAttributes.ContentState.running
}

#Preview("Focus · Compact", as: .dynamicIsland(.compact), using: FocusActivityAttributes.preview) {
    FocusLiveActivityWidget()
} contentStates: {
    FocusActivityAttributes.ContentState.running
}
