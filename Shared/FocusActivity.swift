import Foundation
#if canImport(ActivityKit)
import ActivityKit

/// Live Activity for a running focus session (Lock Screen + Dynamic Island). Shared by the app
/// (starts / updates / ends it) and the widget extension (draws it).
struct FocusActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var endsAt: Date          // planned end; the countdown runs to this
        var startedAt: Date
        var paused: Bool
        var pausedRemaining: TimeInterval   // seconds left when paused
    }
    var title: String             // e.g. "Client work"
    var category: String          // focus category key
    /// Planned length in seconds (target), for the progress bar after a pause moves `endsAt`.
    var duration: TimeInterval = 0
}
#endif
