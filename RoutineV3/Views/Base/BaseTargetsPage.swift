import SwiftUI
import UIKit
import UniformTypeIdentifiers

// Targets and backup (V2 §2.5.4, §3.3, §7.1–7.2): the rules banner, an editor for every
// setting V2 lets you change, and backup (save file / copy text / restore).

/// One numeric target row (V2 `TF`). `lo`/`hi` are the input's min/max from V2.
struct BaseTargetSpec {
    let key: String
    let label: String
    let step: Double
    var lo: Double = 0
    var hi: Double? = nil
    func clamp(_ v: Double) -> Double { min(hi ?? .greatestFiniteMagnitude, max(lo, v)) }
}

/// Every numeric setting in V2's "Daily targets" card, in V2's order.
let BASE_TARGETS: [BaseTargetSpec] = [
    .init(key: "work", label: "Work hours", step: 0.5),
    .init(key: "skill", label: "Skill learning hours", step: 0.5),
    .init(key: "brand", label: "Personal brand hours", step: 0.5),
    .init(key: "build", label: "Research & building hours", step: 0.5),
    .init(key: "read", label: "Pages to read per day", step: 5),
    .init(key: "posts", label: "Posts per day", step: 1),
    .init(key: "kcal", label: "Calories per day", step: 50),
    .init(key: "pro", label: "Protein per day (g)", step: 5),
    .init(key: "wk", label: "Workouts per week", step: 1, lo: 1, hi: 7),
    .init(key: "kg0", label: "Starting weight (kg)", step: 0.1, lo: 30),
    .init(key: "kg1", label: "Goal weight from (kg)", step: 0.5, lo: 30),
    .init(key: "kg2", label: "Goal weight to (kg)", step: 0.5, lo: 30),
    .init(key: "scr", label: "Max social media / TV hours", step: 0.5),
    .init(key: "rate", label: "Your time is worth (per hour)", step: 1),
    .init(key: "out", label: "Client outreach", step: 1),
    .init(key: "woMin", label: "Full workout points at (min)", step: 5, lo: 5),
    .init(key: "wo", label: "Workouts", step: 1),
    .init(key: "earn", label: "Value created per day ($)", step: 1),
    .init(key: "gMoney", label: "6-month goal: agency $ per month", step: 500),
    .init(key: "gFol", label: "6-month goal: total followers", step: 1000),
    .init(key: "gKg", label: "6-month goal: body weight (kg)", step: 0.5, lo: 30),
    .init(key: "month", label: "Monthly revenue goal ($ received)", step: 100),
    .init(key: "fx", label: "₹ per $1 (for profit)", step: 0.5, lo: 1),
]

/// Settings-style groups for the targets (every key of `BASE_TARGETS` appears once; anything
/// not listed here falls into "Other"). `BASE_TARGET_SHORT` is the label shown inside a group
/// whose title already says it (VoiceOver keeps the full label).
private let BASE_TARGET_GROUPS: [(title: String, keys: [String])] = [
    ("Daily hours", ["work", "skill", "brand", "build", "scr"]),
    ("Daily habits", ["read", "posts", "out"]),
    ("Training", ["wk", "wo", "woMin"]),
    ("Food and weight", ["kcal", "pro", "kg0", "kg1", "kg2"]),
    ("Money", ["earn", "rate", "month", "fx"]),
    ("6-month goals", ["gMoney", "gFol", "gKg"]),
]
private let BASE_TARGET_SHORT: [String: String] = [
    "gMoney": "Agency $ per month", "gFol": "Total followers", "gKg": "Body weight (kg)",
]

struct BaseTargetsPage: View {
    @Environment(Store.self) private var store
    @Environment(AppUI.self) private var ui
    @State private var showRestore = false
    @State private var pickFolder = false
    private let auto = AutoBackup.shared

    var body: some View {
        Form {
            banner
            ForEach(groups.indices, id: \.self) { gi in
                let g = groups[gi]
                Section {
                    ForEach(g.specs, id: \.key) { spec in
                        BaseTargetField(spec: spec, title: BASE_TARGET_SHORT[spec.key] ?? spec.label)
                    }
                } header: {
                    header(g.title)
                }
                .listRowBackground(T.surface)
            }
            Section {
                BaseTargetChoice(title: "Currency", key: "cur",
                                 options: [("$ USD", JSONValue.string("$")), ("₹ INR", JSONValue.string("₹"))])
                BaseTargetChoice(title: "Streak needs day score of", key: "keep",
                                 options: [60, 70, 80, 90].map { (label: "\($0)%", value: JSONValue.number(Double($0))) })
            } header: {
                header("Game rules")
            }
            .listRowBackground(T.surface)

            // Face ID lock, Apple Health and reminders (each supplies its own Section).
            ServicesSettingsSection()
            InstallExpirySection()

            backupSection
            autoBackupSection
        }
        .formStyle(.grouped)
        .listSectionSpacing(24)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(T.bg)
        .navigationTitle(BasePage.targets.title)
        .navigationBarTitleDisplayMode(.inline)
        .modifier(BaseKeyboardDone())
        .sheet(isPresented: $showRestore) { restoreSheet }
        .fileImporter(isPresented: $pickFolder, allowedContentTypes: [.folder]) { r in
            guard case .success(let url) = r else { return }
            guard auto.setFolder(url) else { ui.show("Couldn't use that folder. Try another one"); return }
            backUpNow()
        }
    }

    /// The groups with their specs, in the order listed in `BASE_TARGET_GROUPS`.
    private var groups: [(title: String, specs: [BaseTargetSpec])] {
        let byKey = Dictionary(uniqueKeysWithValues: BASE_TARGETS.map { ($0.key, $0) })
        var out = BASE_TARGET_GROUPS.map { g in (title: g.title, specs: g.keys.compactMap { byKey[$0] }) }
        let grouped = Set(BASE_TARGET_GROUPS.flatMap { $0.keys })
        let rest = BASE_TARGETS.filter { !grouped.contains($0.key) }
        if !rest.isEmpty { out.append((title: "Other", specs: rest)) }
        return out
    }

    private func header(_ title: String) -> some View {
        Text(title).font(.system(.footnote, weight: .semibold)).foregroundStyle(T.muted).textCase(nil)
    }

    // MARK: banner

    private var banner: some View {
        let gm = store.setting("gMoney") == 0 ? 10000 : store.setting("gMoney")
        let gf = store.setting("gFol") == 0 ? 100000 : store.setting("gFol")
        let gk = store.setting("gKg") == 0 ? 75 : store.setting("gKg")
        return Section {
            VStack(alignment: .leading, spacing: 4) {
                Text("Productive at \(baseJS(store.keep)) · \(store.currency)\(baseJS(store.setting("rate")))/hr")
                    .font(.system(.title3, weight: .bold)).monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
                Text("6-month goals: $\(kfmt(gm))/mo · \(kfmt(gf)) followers · \(baseJS(gk)) kg")
                    .font(.subheadline).foregroundStyle(T.muted).monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 6)
        } header: {
            header("Rules of the game")
        } footer: {
            Text("Change any number below and the whole app updates.")
        }
        .listRowBackground(T.surface)
    }

    // MARK: backup (§7.1)

    private var backupSection: some View {
        Section {
            Button(action: saveFile) { actionLabel("Save backup file", "square.and.arrow.up") }
            Button(action: copyText) { actionLabel("Copy as text", "doc.on.doc") }
            Button { Haptic.tap(); showRestore = true } label: { actionLabel("Restore", "arrow.counterclockwise") }
        } header: {
            header("Backup")
        } footer: {
            Text(backupStatus)
        }
        .listRowBackground(T.surface)
    }

    private var autoBackupSection: some View {
        Section {
            LabeledContent("Status") {
                Text(auto.isOn ? "On" : "Off")
                    .fontWeight(.semibold)
                    .foregroundStyle(auto.isOn ? (auto.failed ? T.bad : T.good) : T.muted)
            }
            if auto.isOn {
                Button { Haptic.tap(); backUpNow() } label: { actionLabel("Back up now", "arrow.clockwise.icloud") }
                Button { Haptic.tap(); pickFolder = true } label: { actionLabel("Change folder", "folder") }
                Button { Haptic.tap(); auto.turnOff(); ui.show("Weekly backup off. Saved files stay") } label: {
                    actionLabel("Turn off", "xmark.circle", color: T.bad)
                }
            } else {
                Button { Haptic.tap(); pickFolder = true } label: { actionLabel("Choose a folder", "folder.badge.plus") }
            }
        } header: {
            header("Weekly auto-backup")
        } footer: {
            Text(autoStatus).foregroundStyle(auto.failed ? T.bad : T.muted)
        }
        .listRowBackground(T.surface)
    }

    /// Settings-style action row: accent symbol and title.
    private func actionLabel(_ title: String, _ symbol: String, color: Color = T.accent) -> some View {
        Label {
            Text(title).foregroundStyle(color)
        } icon: {
            Image(systemName: symbol).foregroundStyle(color).symbolRenderingMode(.hierarchical)
        }
        .contentShape(Rectangle())
    }

    private var autoStatus: String {
        guard let folder = auto.folderName else {
            return "Pick a folder once, ideally a \"Grow X Backups\" folder in iCloud Drive. Every week Grow X saves a fresh copy there by itself, and it shows up on your Mac too."
        }
        if auto.failed { return "The last weekly copy couldn't be saved to \"\(folder)\". Tap Back up now, or choose the folder again." }
        guard let last = auto.last else { return "Saving to \"\(folder)\". The first copy saves when you leave the app." }
        let age = max(0, Dates.diff(Dates.key(last), Dates.key(Date())))
        let when = age == 0 ? "today" : age == 1 ? "yesterday" : "\(age) days ago"
        let left = max(0, 7 - age)
        let next = left == 0 ? "next one when you leave the app" : "next in \(left) day\(left == 1 ? "" : "s")"
        return "Saving to \"\(folder)\" · last copy \(when), \(next)."
    }

    private func backUpNow() {
        if auto.backUp(store.backupFilePayload()) {
            store.markBackup()
            Haptic.success()
            ui.show("Backup saved to \(auto.folderName ?? "your folder")")
        } else {
            ui.show("Backup not saved. Choose the folder again")
        }
    }

    private var backupStatus: String {
        let last = store.setting("lastBk"), n = store.data.days.count
        guard last > 0 else {
            return "No backup yet. Save a file to iCloud Drive or Files. If anything ever happens to this app, that file restores everything."
        }
        let age = max(0, Dates.diff(Dates.key(Date(timeIntervalSince1970: last / 1000)), Dates.key(Date())))
        let when = age == 0 ? "today" : age == 1 ? "yesterday" : "\(age) days ago"
        let tail = auto.isOn ? "Weekly auto-backup is on." : "Turn on the weekly auto-backup below, or save one yourself."
        return "Last backup \(when) · \(n) day\(n == 1 ? "" : "s") of data. " + tail
    }

    private func backupPayload() -> Data { store.backupFilePayload() }

    private func markBackup() { store.markBackup() }

    /// Share sheet with routine-backup-YYYY-MM-DD.json; "Save to Files" (or any share) counts as a backup.
    private func saveFile() {
        Haptic.tap()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("routine-backup-\(Dates.todayKey()).json")
        do { try backupPayload().write(to: url, options: .atomic) } catch {
            ui.show("Backup not saved. Try Copy as text")
            return
        }
        guard let host = baseTopViewController() else { copyText(); return }
        let vc = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        vc.completionWithItemsHandler = { _, completed, _, error in
            DispatchQueue.main.async {
                if completed {
                    markBackup()
                    Haptic.success()
                    ui.show("Backup saved")
                } else if error != nil {
                    ui.show("Backup not saved. Try Copy as text")
                }
            }
        }
        vc.popoverPresentationController?.sourceView = host.view
        host.present(vc, animated: true)
    }

    private func copyText() {
        Haptic.tap()
        UIPasteboard.general.string = String(decoding: backupPayload(), as: UTF8.self)
        markBackup()
        ui.show("Backup copied. Paste it into Notes")
    }

    // MARK: restore (§7.2) — the shared backup screen, in a sheet

    private var restoreSheet: some View {
        NavigationStack {
            BackupView()
                .navigationTitle("Restore")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { showRestore = false }.fontWeight(.semibold)
                    }
                }
        }
        .foregroundStyle(T.fg)
        .tint(T.accent)
        .environment(store)
        .environment(ui)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }
}

// MARK: - Inputs

/// One numeric setting as a Settings row: the label, the value (tap to type) and a stepper.
/// Typing commits on return or when the field loses focus; an empty or invalid entry puts the
/// current value back.
private struct BaseTargetField: View {
    @Environment(Store.self) private var store
    @Environment(AppUI.self) private var ui
    let spec: BaseTargetSpec
    /// Row label (a shorter one inside groups whose title already says it).
    var title: String
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        let v = store.setting(spec.key)
        let canDown = v > spec.lo, canUp = spec.hi.map { v < $0 } ?? true
        HStack(spacing: 10) {
            Text(title).font(.body).foregroundStyle(T.fg)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            TextField("0", text: $text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.center)
                .font(.body.monospacedDigit())
                .foregroundStyle(focused ? T.fg : T.fg.opacity(0.9))
                .frame(width: 66, height: 34)
                .background(focused ? T.surface3 : T.surface2,
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .focused($focused)
                .onSubmit(commit)
                .onChange(of: focused) { _, f in if !f { commit() } }
                .accessibilityLabel(spec.label)
            Stepper(spec.label,
                    onIncrement: canUp ? { Haptic.tap(); apply(stepped(store.setting(spec.key), 1)) } : nil,
                    onDecrement: canDown ? { Haptic.tap(); apply(stepped(store.setting(spec.key), -1)) } : nil)
                .labelsHidden()
                .fixedSize()
        }
        .frame(minHeight: 44)
        .onAppear(perform: sync)
        .onChange(of: store.rev) { _, _ in if !focused { sync() } }
    }

    private func sync() { text = baseJS(store.setting(spec.key)) }

    private func commit() {
        guard let typed = baseParse(text) else { sync(); return }
        apply(typed)
    }

    /// One step up or down, rounded to 2 decimals so 0.1 steps don't drift (65.30000000000001).
    private func stepped(_ v: Double, _ dir: Double) -> Double { ((v + spec.step * dir) * 100).rounded() / 100 }

    private func apply(_ raw: Double) {
        let v = spec.clamp(raw)
        text = baseJS(v)
        guard v != store.setting(spec.key) else { return }
        store.setSetting(spec.key, .number(v))
        ui.tapped()
        ui.show("Targets updated")
    }
}

/// A native menu picker row for a setting with fixed choices (Currency, streak line).
private struct BaseTargetChoice: View {
    @Environment(Store.self) private var store
    @Environment(AppUI.self) private var ui
    let title: String
    let key: String
    let options: [(label: String, value: JSONValue)]

    var body: some View {
        let cur = store.data.set[key] ?? DEFAULT_SETTINGS[key]
        let idx = options.firstIndex { same($0.value, cur) }
        Picker(title, selection: Binding(get: { idx ?? -1 }, set: { i in
            if options.indices.contains(i) { pick(options[i].value) }
        })) {
            if idx == nil { Text("–").tag(-1) }
            ForEach(options.indices, id: \.self) { i in Text(options[i].label).tag(i) }
        }
        .pickerStyle(.menu)
        .tint(T.muted)
        .frame(minHeight: 44)
    }

    private func same(_ a: JSONValue, _ b: JSONValue?) -> Bool {
        guard let b else { return false }
        if case .string(let x) = a, case .string(let y) = b { return x == y }
        if let x = a.double, let y = b.double { return x == y }
        return false
    }

    private func pick(_ v: JSONValue) {
        Haptic.tap()
        guard !same(v, store.data.set[key] ?? DEFAULT_SETTINGS[key]) else { return }
        store.setSetting(key, v)
        ui.tapped()
        ui.show("Targets updated")
    }
}

/// The view controller on top, to present the share sheet from.
private func baseTopViewController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let window = scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? scenes.first?.windows.first
    var vc = window?.rootViewController
    while let presented = vc?.presentedViewController { vc = presented }
    return vc
}
