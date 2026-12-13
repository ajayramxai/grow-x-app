import SwiftUI
import UIKit
import LocalAuthentication
import Observation

/// Face ID lock (on by default). Locks on launch and when the app comes back after more than
/// 10 seconds in the background; unlocks with Face ID, falling back to the iPhone passcode.
/// While the app is inactive (app switcher, Control Center) a cover hides everything, so the
/// app-switcher snapshot shows no numbers.
///
/// The cover lives in its own window above the app, so it also hides sheets and focus mode.
/// Safety: if the iPhone has no passcode (or the Simulator has no Face ID enrolled) the app
/// never locks, and a lock that can no longer be checked opens by itself. Data is never touched.
@Observable
final class AppLock {
    static let shared = AppLock()
    static let key = "appLock"
    /// Seconds in the background before the app locks again.
    static let grace: TimeInterval = 10

    /// The setting (UserDefaults, on by default).
    private(set) var isEnabled: Bool
    private(set) var isLocked: Bool
    /// The plain cover while the app is inactive (also the app-switcher snapshot).
    private(set) var isCovered = false
    private(set) var isAuthenticating = false
    /// The iPhone has a passcode (and so Face ID / Touch ID can be used).
    private(set) var isAvailable: Bool
    /// "Face ID", "Touch ID", "Optic ID" or "passcode".
    private(set) var methodName: String
    /// One short line after a failed unlock (cancel shows nothing).
    private(set) var message: String?

    @ObservationIgnored private var backgroundedAt: Date?
    /// > 0 while a system permission prompt we asked for is up (it makes the app inactive too).
    @ObservationIgnored private var promptDepth = 0
    @ObservationIgnored private var autoPrompted = false
    @ObservationIgnored private var window: UIWindow?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    private init() {
        let enabled = UserDefaults.standard.object(forKey: Self.key) as? Bool ?? true
        let (ok, name) = Self.check()
        isEnabled = enabled
        isAvailable = ok
        methodName = name
        isLocked = enabled && ok && !Self.skipForTesting
        let nc = NotificationCenter.default
        func on(_ n: Notification.Name, _ f: @escaping (AppLock) -> Void) {
            observers.append(nc.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in if let self { f(self) } })
        }
        on(UIScene.willDeactivateNotification) { $0.willDeactivate() }
        on(UIScene.didEnterBackgroundNotification) { $0.didEnterBackground() }
        on(UIScene.willEnterForegroundNotification) { $0.willEnterForeground() }
        on(UIScene.didActivateNotification) { $0.didActivate() }
    }

    /// Simulator-only test hook: launch with `-noLock YES` to skip the launch lock for screenshots.
    private static var skipForTesting: Bool {
        #if targetEnvironment(simulator)
        return UserDefaults.standard.bool(forKey: "noLock")
        #else
        return false
        #endif
    }

    /// What must work for the lock to be used. On an iPhone: a passcode (Face ID falls back to it).
    /// The Simulator says it has a passcode but can't show the passcode screen, so there the
    /// lock is only used once Face ID is enrolled (Features › Face ID › Enrolled).
    private static var availabilityPolicy: LAPolicy {
        #if targetEnvironment(simulator)
        return .deviceOwnerAuthenticationWithBiometrics
        #else
        return .deviceOwnerAuthentication
        #endif
    }

    private static func check() -> (Bool, String) {
        let ctx = LAContext()
        var err: NSError?
        let ok = ctx.canEvaluatePolicy(availabilityPolicy, error: &err)
        _ = ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)   // fills biometryType
        let name: String
        switch ctx.biometryType {
        case .faceID: name = "Face ID"
        case .touchID: name = "Touch ID"
        case .opticID: name = "Optic ID"
        default: name = ok ? "passcode" : "Face ID"
        }
        return (ok, name)
    }

    private func refreshAvailability() {
        let (ok, name) = Self.check()
        isAvailable = ok
        methodName = name
    }

    // MARK: setting

    /// Turning the lock on needs nothing; turning it off needs Face ID / the passcode first.
    func setEnabled(_ on: Bool, done: @escaping (Bool) -> Void) {
        if on {
            UserDefaults.standard.set(true, forKey: Self.key)
            isEnabled = true
            done(true)
            return
        }
        authenticate(reason: "Turn off the lock for Grow X") { [weak self] ok in
            guard let self else { return }
            if ok {
                UserDefaults.standard.set(false, forKey: Self.key)
                self.isEnabled = false
            }
            done(ok)
        }
    }

    // MARK: unlocking

    /// The Unlock button and the automatic prompt.
    func unlock() {
        guard isLocked, !isAuthenticating else { return }
        authenticate(reason: "Unlock Grow X") { _ in }
    }

    /// Face ID, then the passcode. With no passcode on the iPhone it succeeds, so nobody is shut out.
    private func authenticate(reason: String, done: @escaping (Bool) -> Void) {
        let ctx = LAContext()
        var err: NSError?
        guard ctx.canEvaluatePolicy(Self.availabilityPolicy, error: &err) else {
            isAvailable = false
            open()
            done(true)
            return
        }
        isAuthenticating = true
        message = nil
        ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { ok, error in
            DispatchQueue.main.async {
                self.isAuthenticating = false
                if ok {
                    self.open()
                    done(true)
                    return
                }
                let code = (error as? LAError)?.code
                let active = UIApplication.shared.applicationState == .active
                // This device can't check who it is (no Face ID / passcode, or no way to show the
                // prompt while the app is in front): let them in rather than shut them out.
                // A prompt that failed only because the app wasn't in front is asked again later.
                let cannotCheck = !self.canCheckNow()
                    || code == .biometryNotEnrolled || code == .biometryNotAvailable || code == .passcodeNotSet
                    || (code == .notInteractive && active)
                if cannotCheck {
                    self.isAvailable = false
                    self.open()
                    done(true)
                    return
                }
                if code == .notInteractive {
                    self.autoPrompted = false                 // ask again when the app is next in front
                } else if let code, ![.userCancel, .userFallback, .systemCancel, .appCancel].contains(code) {
                    self.message = "Couldn't unlock. Try again."   // wrong face / passcode
                }
                done(false)
            }
        }
    }

    private func canCheckNow() -> Bool { LAContext().canEvaluatePolicy(Self.availabilityPolicy, error: nil) }

    private func open() {
        isLocked = false
        message = nil
        updateWindow()
        AppServices.flushPending()
    }

    private func lock() {
        guard !isLocked else { return }
        // Put the keyboard away so it can't show above the cover.
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        isLocked = true
        autoPrompted = false
        updateWindow()
    }

    // MARK: app life cycle

    /// Wrap a system permission request (notifications, Health) so its alert doesn't put the
    /// cover up behind it. Going to the background still covers.
    func duringSystemPrompt(_ start: Bool) {
        promptDepth = max(0, promptDepth + (start ? 1 : -1))
    }

    private func willDeactivate() {
        guard !isAuthenticating, promptDepth == 0 else { return }   // Face ID / permission sheets make the app inactive
        isCovered = true
        updateWindow()
    }

    private func didEnterBackground() {
        backgroundedAt = Date()
        autoPrompted = false
        isCovered = true
        updateWindow()
    }

    private func willEnterForeground() {
        refreshAvailability()
        if let t = backgroundedAt, Date().timeIntervalSince(t) > Self.grace, isEnabled, isAvailable {
            lock()
        }
        backgroundedAt = nil
    }

    fileprivate func didActivate() {
        isCovered = false
        if isLocked {
            if !isAvailable || !canCheckNow() {
                isAvailable = false
                open()                                     // nothing to unlock with: never block
            } else if !autoPrompted, !isAuthenticating {
                autoPrompted = true
                // A beat after becoming active, or iOS may cancel the prompt straight away.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                    guard let self, UIApplication.shared.applicationState == .active else {
                        self?.autoPrompted = false
                        return
                    }
                    self.unlock()
                }
            }
        }
        updateWindow()
        AppServices.flushPending()
    }

    // MARK: cover window

    /// Creates the cover window (once) when the root view first appears.
    fileprivate func install() {
        if window == nil,
           let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first {
            let host = UIHostingController(rootView: AppLockScreen())
            host.view.backgroundColor = .clear
            host.overrideUserInterfaceStyle = .dark
            let w = UIWindow(windowScene: scene)
            w.windowLevel = .alert + 1
            w.backgroundColor = .clear
            w.rootViewController = host
            window = w
        }
        updateWindow()
        if UIApplication.shared.applicationState == .active { didActivate() }
    }

    private func updateWindow() {
        window?.isHidden = !(isLocked || isCovered)
    }
}

// MARK: - Views

/// Applied once to the root view. Covers the app from the first frame (before the cover
/// window exists) and installs the window that covers sheets too.
struct AppLockModifier: ViewModifier {
    @Environment(\.scenePhase) private var phase
    private var lock = AppLock.shared

    func body(content: Content) -> some View {
        let hidden = lock.isLocked || lock.isCovered
        content
            .accessibilityHidden(hidden)
            .overlay {
                if hidden { AppLockCover().ignoresSafeArea() }
            }
            .onAppear { lock.install() }
            .onChange(of: phase) { _, p in if p == .active { lock.didActivate() } }
    }
}

/// Black with a material: nothing behind it shows through.
private struct AppLockCover: View {
    var body: some View {
        ZStack {
            Color.black
            Rectangle().fill(.ultraThinMaterial)
        }
        .environment(\.colorScheme, .dark)
    }
}

/// The lock screen shown in the cover window: app name, lock icon and Unlock while locked;
/// the plain cover while the app is only inactive.
private struct AppLockScreen: View {
    private var lock = AppLock.shared

    var body: some View {
        ZStack {
            AppLockCover().ignoresSafeArea()
            if lock.isLocked {
                VStack(spacing: 14) {
                    Spacer()
                    Image(systemName: "lock.fill")
                        .font(.system(size: 40, weight: .semibold))
                        .foregroundStyle(T.fg)
                        .symbolRenderingMode(.hierarchical)
                    Text("Grow X").font(.system(.title, weight: .bold)).foregroundStyle(T.fg)
                    Text("Locked").font(.subheadline).foregroundStyle(T.muted)
                    Spacer()
                    if let m = lock.message {
                        Text(m).font(.footnote).foregroundStyle(T.muted)
                    }
                    Button {
                        Haptic.tap()
                        lock.unlock()
                    } label: {
                        Label("Unlock", systemImage: lock.methodName == "Touch ID" ? "touchid" : lock.methodName == "passcode" ? "lock.open.fill" : "faceid")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(lock.isAuthenticating)
                    .padding(.horizontal, 32)
                    .padding(.bottom, 24)
                }
                .transition(.opacity)
            } else {
                Image(systemName: "lock.fill")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(T.dim)
            }
        }
        .preferredColorScheme(.dark)
    }
}
