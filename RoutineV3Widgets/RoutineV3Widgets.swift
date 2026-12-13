import WidgetKit
import SwiftUI

/// Routine's widgets: Now (current block), Top 3 (interactive ticks), Score (ring), plus the
/// focus-session Live Activity. All read `WidgetSnapshot` from the App Group; the app writes it.
@main
struct RoutineV3WidgetsBundle: WidgetBundle {
    var body: some Widget {
        NowWidget()
        Top3Widget()
        ScoreWidget()
        ConsistencyWidget()
        FocusLiveActivityWidget()
    }
}
