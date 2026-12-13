import SwiftUI
import UserNotifications

/// Free Apple ID installs stop opening after 7 days. The app reads its own expiry date from the
/// provisioning profile Xcode embeds, shows "Reinstall by …" and reminds you the day before.
/// In the Simulator (no profile) everything here stays hidden.
enum InstallExpiry {
    /// When this install stops opening, or nil if unknown (Simulator, App Store, TestFlight).
    static let date: Date? = {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let text = String(data: data, encoding: .isoLatin1),
              let start = text.range(of: "<?xml"), let end = text.range(of: "</plist>"),
              let plistData = String(text[start.lowerBound..<end.upperBound]).data(using: .isoLatin1),
              let plist = try? PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any]
        else { return nil }
        return plist["ExpirationDate"] as? Date
    }()

    static var daysLeft: Int? {
        guard let d = date else { return nil }
        return Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: Date()),
                                               to: Calendar.current.startOfDay(for: d)).day
    }

    /// "Reinstall by Tue 16 Dec, 2:04 PM".
    static var line: String? {
        guard let d = date else { return nil }
        let f = DateFormatter()
        f.dateFormat = "EEE d MMM, h:mm a"
        return "Reinstall by " + f.string(from: d)
    }

    /// One reminder the evening before (8 PM) and one 2 hours before it stops opening.
    static func scheduleReminders() {
        guard let d = date else { return }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["install-expiry-1", "install-expiry-2"])
        var dayBefore = Calendar.current.date(byAdding: .day, value: -1, to: d) ?? d
        dayBefore = Calendar.current.date(bySettingHour: 20, minute: 0, second: 0, of: dayBefore) ?? dayBefore
        let items: [(String, Date, String)] = [
            ("install-expiry-1", dayBefore, "Grow X needs a reinstall tomorrow. Keep your iPhone near the Mac."),
            ("install-expiry-2", d.addingTimeInterval(-2 * 3600), "Grow X stops opening in 2 hours. Reinstall it from the Mac. Your data stays."),
        ]
        for (id, at, body) in items where at > Date() {
            let c = UNMutableNotificationContent()
            c.title = "Reinstall Grow X"
            c.body = body
            c.sound = .default
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: at)
            center.add(UNNotificationRequest(identifier: id, content: c,
                                             trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
        }
    }
}

/// A slim banner on Today when the install has 2 days or less left.
struct InstallExpiryBanner: View {
    var body: some View {
        if let left = InstallExpiry.daysLeft, left <= 2, let line = InstallExpiry.line {
            HStack(spacing: 12) {
                Image(systemName: "arrow.clockwise.circle.fill")
                    .font(.title2).foregroundStyle(T.warn)
                VStack(alignment: .leading, spacing: 2) {
                    Text(left <= 0 ? "Reinstall today" : left == 1 ? "Reinstall tomorrow" : "Reinstall in 2 days")
                        .font(.subheadline.weight(.semibold))
                    Text(line + ". Plug in near the Mac; your data stays.")
                        .font(.footnote).foregroundStyle(T.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(14)
            .background(T.surface, in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))
        }
    }
}

/// Settings row for Base › Targets and backup.
struct InstallExpirySection: View {
    var body: some View {
        if let line = InstallExpiry.line {
            Section {
                HStack(spacing: 12) {
                    Image(systemName: "iphone.and.arrow.forward").foregroundStyle(T.muted)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(line).font(.body)
                        Text("Free Apple ID installs last 7 days. You'll get a reminder the evening before. Reinstalling keeps all your data.")
                            .font(.footnote).foregroundStyle(T.muted)
                    }
                }
                .listRowBackground(T.surface)
            } header: {
                Text("This install")
            }
        }
    }
}
