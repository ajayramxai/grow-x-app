import Foundation
import ActivityKit

/// Starts / updates / ends the focus-session Live Activity (Lock Screen + Dynamic Island).
/// Local only (pushType nil): every change comes from the app; the countdown and progress run
/// on their own between updates. Calls run in order on a small serial chain because ending an
/// activity is async.
enum FocusLiveActivity {
    private typealias Focus = Activity<FocusActivityAttributes>
    private static let lock = NSLock()
    nonisolated(unsafe) private static var tail: Task<Void, Never>?

    static func start(title: String, category: String, startedAt: Date, endsAt: Date) {
        enqueue {
            // One focus session at a time: clear any left over from an earlier run first.
            for a in Focus.activities { await a.end(nil, dismissalPolicy: .immediate) }
            guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
            let attrs = FocusActivityAttributes(title: title, category: category,
                                                duration: max(0, endsAt.timeIntervalSince(startedAt)))
            let state = FocusActivityAttributes.ContentState(endsAt: endsAt, startedAt: startedAt, paused: false,
                                                             pausedRemaining: max(0, endsAt.timeIntervalSinceNow))
            _ = try? Focus.request(attributes: attrs, content: content(state), pushType: nil)
        }
    }

    /// Updates the running activity, or starts a fresh one when there is none: iOS removes the
    /// app's Live Activities when the app is reinstalled or the user swipes it away, while the
    /// session itself keeps running (it lives in UserDefaults).
    static func sync(title: String, category: String, paused: Bool, endsAt: Date, startedAt: Date, remaining: TimeInterval) {
        enqueue {
            // Ended or dismissed activities can linger in the list; only a live one counts.
            let live = Focus.activities.filter { $0.activityState == .active || $0.activityState == .stale }
            if live.isEmpty {
                for a in Focus.activities { await a.end(nil, dismissalPolicy: .immediate) }
                guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
                let attrs = FocusActivityAttributes(title: title, category: category,
                                                    duration: max(0, endsAt.timeIntervalSince(startedAt)))
                let state = FocusActivityAttributes.ContentState(endsAt: endsAt, startedAt: startedAt, paused: paused,
                                                                 pausedRemaining: max(0, remaining))
                _ = try? Focus.request(attributes: attrs, content: content(state), pushType: nil)
                return
            }
            for a in live {
                var s = a.content.state
                s.paused = paused
                s.endsAt = endsAt
                s.pausedRemaining = max(0, remaining)
                await a.update(content(s))
            }
        }
    }

    static func end() {
        enqueue {
            for a in Focus.activities { await a.end(nil, dismissalPolicy: .immediate) }
        }
    }

    /// While running, the content goes stale at the planned end, so the system redraws it as
    /// "Target reached" even if the app is asleep.
    private static func content(_ s: FocusActivityAttributes.ContentState) -> ActivityContent<FocusActivityAttributes.ContentState> {
        ActivityContent(state: s, staleDate: s.paused ? nil : s.endsAt)
    }

    private static func enqueue(_ op: @escaping @Sendable () async -> Void) {
        lock.lock(); defer { lock.unlock() }
        let prev = tail
        tail = Task {
            await prev?.value
            await op()
        }
    }
}
