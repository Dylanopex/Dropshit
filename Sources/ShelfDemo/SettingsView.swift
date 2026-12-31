import AppKit
import ServiceManagement
import SwiftUI

enum ShelfExpiry: Int, CaseIterable, Identifiable {
    case never = 0
    case oneDay = 1
    case sevenDays = 7
    case tenDays = 10
    case thirtyDays = 30

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .never: return L("Never")
        case .oneDay: return L("After 1 day")
        case .sevenDays: return L("After 7 days")
        case .tenDays: return L("After 10 days")
        case .thirtyDays: return L("After 30 days")
        }
    }
}

struct SettingsView: View {
    /// The default must match AppDelegate.runShelfExpiryPrune, where an unset
    /// value means shelves are never deleted.
    @AppStorage("shelf.expiryDays") private var expiryDays: Int = ShelfExpiry.never.rawValue
    @AppStorage("shelf.autoParkTopRight") private var autoParkTopRight: Bool = false
    @AppStorage("shelf.closeOnOutsideClick") private var closeOnOutsideClick: Bool = false
    @AppStorage("SUEnableAutomaticChecks") private var autoCheckUpdates: Bool = true

    /// Source of truth is whether our LaunchAgent plist exists in
    /// `~/Library/LaunchAgents/`. Mirrored into local state so the toggle
    /// stays in sync if the file is removed externally.
    @State private var launchAtLogin: Bool = LaunchAtLoginManager.isEnabled

    @State private var pickedLanguage: AppLanguage = LanguagePreference.current

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(L("Settings"))
                .font(.system(size: 17, weight: .semibold))

            VStack(alignment: .leading, spacing: 6) {
                Text(L("Auto-delete shelves"))
                    .font(.system(size: 13, weight: .medium))
                Picker("", selection: $expiryDays) {
                    ForEach(ShelfExpiry.allCases) { opt in
                        Text(opt.label).tag(opt.rawValue)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                // The .menu Picker bridges to NSPopUpButton and caches its
                // option Text views, so the dropdown doesn't relabel when
                // the language flips. A fresh identity on language change
                // forces it to rebuild from scratch.
                .id(pickedLanguage)

                Text(L("settings.expiry.description"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Toggle(L("Park new shelves at the top-right corner"), isOn: $autoParkTopRight)
                    .toggleStyle(.switch)
                Text(L("settings.park.description"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 6) {
                Toggle(L("Collapse expanded shelf when clicking outside"), isOn: $closeOnOutsideClick)
                    .toggleStyle(.switch)
                Text(L("settings.collapse.description"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text(L("Language"))
                    .font(.system(size: 13, weight: .medium))
                // Custom binding so the LanguagePreference write happens
                // synchronously inside the Picker's setter, before SwiftUI
                // tears down anything in response to the @State change.
                // .onChange is unreliable here — when the surrounding view
                // gets re-identified by a peer Picker's .id(), the handler
                // can be discarded before it runs.
                Picker("", selection: Binding(
                    get: { pickedLanguage },
                    set: { newValue in
                        pickedLanguage = newValue
                        LanguagePreference.current = newValue
                    }
                )) {
                    ForEach(AppLanguage.allCases) { lang in
                        Text(lang.displayName).tag(lang)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)

                Text(L("settings.language.description"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Toggle(L("Launch at login"), isOn: Binding(
                    get: { launchAtLogin },
                    set: { newValue in applyLaunchAtLogin(newValue) }
                ))
                .toggleStyle(.switch)
                Text(L("settings.launch.description"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text(L("Updates"))
                    .font(.system(size: 13, weight: .medium))
                let canUpdate = UpdateController.isConfigured
                Toggle(
                    L("Automatically check for updates"),
                    isOn: canUpdate ? $autoCheckUpdates : .constant(false)
                )
                .toggleStyle(.switch)
                .disabled(!canUpdate)
                Text(L(canUpdate
                       ? "settings.updates.description"
                       : "settings.updates.unavailable"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(20)
        .frame(width: 380, alignment: .leading)
        .onAppear {
            launchAtLogin = LaunchAtLoginManager.isEnabled
            pickedLanguage = LanguagePreference.current
        }
    }

    private func applyLaunchAtLogin(_ enable: Bool) {
        do {
            try LaunchAtLoginManager.setEnabled(enable)
            launchAtLogin = LaunchAtLoginManager.isEnabled
        } catch {
            NSLog("Shelf: launch-at-login toggle failed — \(error)")
            launchAtLogin = LaunchAtLoginManager.isEnabled
            let alert = NSAlert()
            alert.messageText = L("Couldn't Update Login Items")
            alert.informativeText = error.localizedDescription
            alert.alertStyle = .warning
            alert.addButton(withTitle: L("OK"))
            alert.runModal()
        }
    }
}

/// Manages launch-at-login registration. Uses `SMAppService.mainApp` when
/// running as a `.app` bundle (native macOS 13+ Login Items integration),
/// falling back to a LaunchAgent plist in `~/Library/LaunchAgents/` for raw
/// SwiftPM debug executables.
enum LaunchAtLoginManager {
    static let label = "com.boski.dropshit.LaunchAgent"
    private static let legacyLabel = "com.shelf.ShelfDemo.LaunchAgent"

    static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }

    private static var legacyPlistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(legacyLabel).plist")
    }

    static var isEnabled: Bool {
        if isPackagedApp {
            return SMAppService.mainApp.status == .enabled
        }
        return FileManager.default.fileExists(atPath: plistURL.path)
    }

    static func setEnabled(_ enable: Bool) throws {
        // Clean up any legacy LaunchAgent plist written by older builds.
        if FileManager.default.fileExists(atPath: legacyPlistURL.path) {
            try? FileManager.default.removeItem(at: legacyPlistURL)
        }

        if isPackagedApp {
            if enable {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            return
        }

        if enable {
            try installLaunchAgent()
        } else {
            try uninstallLaunchAgent()
        }
    }

    private static func installLaunchAgent() throws {
        let dir = plistURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: dir, withIntermediateDirectories: true
        )

        let arguments = [Bundle.main.executablePath ?? CommandLine.arguments[0]]
        let plist: [String: Any] = [
            "Label": label,
            "ProgramArguments": arguments,
            "RunAtLoad": true,
        ]
        let data = try PropertyListSerialization.data(
            fromPropertyList: plist, format: .xml, options: 0
        )
        try data.write(to: plistURL, options: .atomic)
    }

    private static func uninstallLaunchAgent() throws {
        if FileManager.default.fileExists(atPath: plistURL.path) {
            try FileManager.default.removeItem(at: plistURL)
        }
    }

    private static var isPackagedApp: Bool {
        Bundle.main.bundlePath.hasSuffix(".app")
    }
}
