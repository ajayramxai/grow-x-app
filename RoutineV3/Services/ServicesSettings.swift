import SwiftUI

/// Settings rows for the Face ID lock, reminders and Apple Health. Placed inside a `Form`
/// (Base › Targets); provides its own sections.
struct ServicesSettingsSection: View {
    @Environment(Store.self) private var store
    @Environment(AppUI.self) private var ui
    @AppStorage(BlockReminders.key) private var remindersOn = false
    @AppStorage(BlockReminders.checkInsKey) private var checkInsOn = true
    @AppStorage(HealthSync.key) private var healthOn = false
    /// Bumped to redraw a toggle whose change was refused or is still waiting.
    @State private var redraw = 0
    @State private var busy = false
    private var lock = AppLock.shared
    private var health = HealthSync.status

    var body: some View {
        privacy
        reminders
        appleHealth
    }

    // MARK: privacy

    private var privacy: some View {
        Section {
            Toggle(isOn: Binding(get: { lock.isEnabled }, set: setLock)) {
                row("Lock with \(lock.methodName)", lock.methodName == "Touch ID" ? "touchid" : "faceid")
            }
            .settingsToggle("lock\(redraw)")
            .disabled(busy)
            if !lock.isAvailable {
                Text("Face ID isn't available on this device, so Grow X opens without it. Set up Face ID or a passcode in Settings to use the lock.")
                    .font(.footnote).foregroundStyle(T.muted)
                    .listRowBackground(T.surface)
            }
        } header: {
            header("Privacy")
        } footer: {
            Text("Asks for \(lock.methodName) when you open Grow X or come back after 10 seconds away.")
        }
        .listRowBackground(T.surface)
    }

    private func setLock(_ on: Bool) {
        Haptic.tap()
        busy = true
        lock.setEnabled(on) { ok in
            busy = false
            redraw += 1
            if !on && ok { ui.show("Lock off") }
            if on { ui.show("Lock on") }
        }
    }

    // MARK: reminders

    private var reminders: some View {
        Section {
            Toggle(isOn: Binding(get: { remindersOn }, set: setReminders)) {
                row("Block reminders", "bell.badge")
            }
            .settingsToggle("rem\(redraw)")
            if remindersOn {
                Toggle(isOn: Binding(get: { checkInsOn }, set: { v in
                    Haptic.tap()
                    BlockReminders.setCheckIns(v, store: store)
                })) {
                    row("Log after work blocks", "square.and.pencil")
                }
                .settingsToggle("log\(redraw)")
                if let next = BlockReminders.next(store) {
                    Text("Next: \(next.title) at \(next.at.formatted(date: .omitted, time: .shortened))")
                        .font(.footnote).foregroundStyle(T.muted)
                        .listRowBackground(T.surface)
                }
            }
        } header: {
            header("Reminders")
        } footer: {
            Text("A ping as each block starts. Press and hold one to start focus, snooze 10 min, or log hours without opening the app.")
        }
        .listRowBackground(T.surface)
    }

    private func setReminders(_ v: Bool) {
        Haptic.tap()
        BlockReminders.setOn(v, store: store) { ok in
            redraw += 1
            if v && !ok { ui.show("Allow notifications for Grow X in iPhone Settings") }
            else { ui.show(ok ? "Reminders on" : "Block reminders off") }
        }
    }

    // MARK: Apple Health

    private var appleHealth: some View {
        Section {
            if HealthSync.isAvailable {
                Toggle(isOn: Binding(get: { healthOn }, set: setHealth)) {
                    row("Fill from Health", "heart.text.square")
                }
                .settingsToggle("health\(redraw)")
                .disabled(busy)
                if healthOn {
                    Button {
                        Haptic.tap()
                        HealthSync.fill(store) { filled in
                            if filled.isEmpty { ui.show("Nothing new to fill") }
                            else { Haptic.success(); ui.show("Filled " + filled.joined(separator: ", ")) }
                        }
                    } label: {
                        HStack {
                            row("Fill now", "arrow.clockwise")
                            Spacer()
                            if health.running { ProgressView() }
                        }
                    }
                    .disabled(health.running)
                    .listRowBackground(T.surface)
                    Text(lastLine)
                        .font(.footnote).foregroundStyle(T.muted)
                        .listRowBackground(T.surface)
                }
            } else {
                Text("Apple Health isn't available on this device.")
                    .font(.footnote).foregroundStyle(T.muted)
                    .listRowBackground(T.surface)
            }
        } header: {
            header("Apple Health")
        } footer: {
            Text("Fills empty sleep, wake-up, workout and weight for today and yesterday. Never changes what you typed.")
        }
        .listRowBackground(T.surface)
    }

    private var lastLine: String {
        if let what = health.lastFilled, let at = health.lastFilledAt { return "Last filled: \(what) · \(when(at))" }
        if let at = health.lastCheckedAt { return "Checked \(when(at)) · nothing to fill yet" }
        return "Fills when you open the app"
    }

    private func when(_ d: Date) -> String {
        Calendar.current.isDateInToday(d)
            ? d.formatted(date: .omitted, time: .shortened)
            : d.formatted(.dateTime.weekday(.abbreviated).hour().minute())
    }

    private func setHealth(_ v: Bool) {
        Haptic.tap()
        busy = true
        HealthSync.setOn(v, store: store) { ok in
            busy = false
            redraw += 1
            if v && !ok { ui.show("Couldn't open Apple Health") }
            else if v { ui.show("Filling from Health") }
        }
    }

    // MARK: row

    /// Same as the other Base sections: sentence case, no automatic capitals.
    private func header(_ title: String) -> some View {
        Text(title).font(.system(.footnote, weight: .semibold)).foregroundStyle(T.muted).textCase(nil)
    }

    private func row(_ title: String, _ symbol: String) -> some View {
        Label {
            Text(title).foregroundStyle(T.fg)
        } icon: {
            Image(systemName: symbol).symbolRenderingMode(.hierarchical).foregroundStyle(T.fg)
        }
    }
}

private extension View {
    /// Native toggle look on a grouped row. `redraw` re-creates the switch so a refused or
    /// cancelled change snaps back to the saved state.
    func settingsToggle(_ id: String) -> some View {
        tint(T.good).listRowBackground(T.surface).id(id)
    }
}
