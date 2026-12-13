import SwiftUI
import UserNotifications

@main
struct RoutineV3App: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate   // rotation: upright except focus mode
    @State private var store: Store
    @State private var ui = AppUI()
    @Environment(\.scenePhase) private var phase

    init() {
        let s = Store()
        _store = State(initialValue: s)
        AppServices.store = s          // notification buttons write to this store, also in the background
        UNUserNotificationCenter.current().delegate = NotificationPresenter.shared
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .modifier(AppLockModifier())
                .environment(store)
                .environment(ui)
                .preferredColorScheme(.dark)
                .onChange(of: store.rev) { _, _ in WidgetSync.update(store) }
        }
        .onChange(of: phase) { _, p in
            if p != .active { store.saveNow() }
            if p == .background { store.weeklyBackupIfDue(); WidgetSync.update(store) }
            if p == .active { WidgetSync.applyInbox(store); HealthSync.fillIfEnabled(store); InstallExpiry.scheduleReminders() }
            // Re-plan block reminders from the latest data (shift, rest day) whenever the app opens or closes.
            if p == .active || p == .background { BlockReminders.refresh(store) }
        }
    }
}
