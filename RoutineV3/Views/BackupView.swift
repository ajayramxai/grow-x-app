import SwiftUI
import UniformTypeIdentifiers

/// Backup & restore. Export shares a JSON file ({days, set}); import accepts a V2 backup
/// (copied from V2's Backup screen) or a V3 file, merged day by day by the `updated` time.
struct BackupView: View {
    @Environment(Store.self) private var store
    @State private var pasted = ""
    @State private var message: String?
    @State private var showImporter = false

    var body: some View {
        Form {
            Section {
                ShareLink(item: BackupFile(data: store.backupJSON()),
                          preview: SharePreview("Grow X backup \(Dates.todayKey())")) {
                    Label("Share backup file", systemImage: "square.and.arrow.up")
                        .foregroundStyle(T.accent)
                }
            } header: {
                header("Save a backup")
            } footer: {
                Text("All \(store.loggedKeys.count) days and your settings, as one file. Save it to Files or send it to yourself.")
            }
            .listRowBackground(T.surface)

            Section {
                TextEditor(text: $pasted)
                    .font(.system(.footnote, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 120)
                    .overlay(alignment: .topLeading) {
                        if pasted.isEmpty {
                            Text("Paste backup text here")
                                .font(.system(.footnote, design: .monospaced)).foregroundStyle(T.dim)
                                .padding(.top, 8).padding(.leading, 5)
                                .allowsHitTesting(false)
                        }
                    }
                Button {
                    if pasted.isEmpty, let s = UIPasteboard.general.string { pasted = s }
                    importData(Data(pasted.utf8))
                } label: {
                    Label("Paste & import", systemImage: "doc.on.clipboard").foregroundStyle(T.accent)
                }
                Button { showImporter = true } label: {
                    Label("Choose file", systemImage: "folder").foregroundStyle(T.accent)
                }
                if let m = message {
                    Label(m, systemImage: m.hasPrefix("Imported") ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .font(.system(.subheadline, weight: .semibold))
                        .foregroundStyle(m.hasPrefix("Imported") ? T.good : T.bad)
                }
            } header: {
                header("Bring data in")
            } footer: {
                Text("From V2: open Base → Backup in V2, copy the backup text, paste it here. Days that are newer in the backup replace the ones here; nothing else is lost.")
            }
            .listRowBackground(T.surface)
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(T.bg)
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json, .plainText]) { r in
            if case .success(let url) = r {
                let ok = url.startAccessingSecurityScopedResource()
                defer { if ok { url.stopAccessingSecurityScopedResource() } }
                if let d = try? Data(contentsOf: url) { importData(d) }
            }
        }
    }

    private func header(_ title: String) -> some View {
        Text(title).font(.system(.footnote, weight: .semibold)).foregroundStyle(T.muted).textCase(nil)
    }

    private func importData(_ d: Data) {
        do {
            let n = try store.importBackup(d)
            message = "Imported. \(n) day\(n == 1 ? "" : "s") updated."
            Haptic.success()
            pasted = ""
        } catch {
            message = "That doesn't look like a backup from Grow X or Routine V2."
        }
    }
}

struct BackupFile: Transferable {
    let data: Data
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { $0.data }
            .suggestedFileName("routine-v3-backup.json")
    }
}

/// Compact button: accent fill when primary, grey fill otherwise. No outline.
struct PillButton: ButtonStyle {
    var primary = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.subheadline, weight: .semibold))
            .foregroundStyle(primary ? T.accentInk : T.fg)
            .padding(.horizontal, 14)
            .frame(minHeight: 40)
            .background(primary ? T.accent : (configuration.isPressed ? T.surface3 : T.surface2),
                        in: RoundedRectangle(cornerRadius: T.radiusSmall, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.8), value: configuration.isPressed)
    }
}
