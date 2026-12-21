import SwiftUI
import ServiceManagement
import UniformTypeIdentifiers

@MainActor
final class MenuDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        PasteGuard.shared.install()
    }
}

struct SafeEyeMenu: App {
    @NSApplicationDelegateAdaptor(MenuDelegate.self) private var delegate
    @ObservedObject private var guardTap = PasteGuard.shared

    private var symbol: String {
        switch guardTap.status {
        case .paused: "eye.slash"
        case .unavailable, .secureInput: "eye.trianglebadge.exclamationmark"
        case .permission, .unverified: "exclamationmark.shield"
        case .outside: "eye"
        case .ready: "eye.fill"
        }
    }

    var body: some Scene {
        MenuBarExtra("SafeEye", systemImage:symbol) {
            ControlMenu(service: guardTap)
        }.menuBarExtraStyle(.window)
    }
}

struct ControlMenu: View {
    @ObservedObject var service: PasteGuard
    @State private var login = SMAppService.mainApp.status
    @State private var loginError = false

    private var state: String { service.status.rawValue }
    private static let buildDate = try? Bundle.main.executableURL?.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("SafeEye", systemImage: "eye").font(.headline)
                Spacer()
                Toggle(state, isOn: Binding(get: { service.enabled }, set: service.setEnabled))
                    .toggleStyle(.switch)
            }
            if let app = service.selectedApp {
                Text(app).font(.headline)
            }
            if service.status == .secureInput {
                Text("Another app turned on secure input, such as a password field or Terminal’s Secure Keyboard Entry. macOS hides ⌘V from SafeEye until it ends.")
                    .font(.caption).foregroundStyle(.orange)
            } else if service.status == .unavailable && service.enabled {
                Text(service.retry ? "⌘V is not being checked. SafeEye retries every 5 seconds." : "⌘V is not being checked.")
                    .font(.caption).foregroundStyle(.red)
            }
            if service.permissionMissing {
                Text("Allow this app in Privacy & Security → " + AppAccess.pane + " → SafeEye.")
                    .font(.caption).foregroundStyle(.orange)
            } else if service.status == .unverified {
                Text("Click a text field. If the shield stays visible, SafeEye cannot confirm the destination.").font(.caption)
            } else if service.status == .outside {
                Text("Paste Guard is enabled for selected apps only.").font(.caption)
            } else if !service.active {
                Text(service.message).foregroundStyle(.secondary)
            }
            LabeledContent("Last action",value:service.lastAction).font(.caption)
            if let reason = service.lastReason {
                LabeledContent("Last warning",value:reason).font(.caption)
            }
            if (!service.active || service.permissionMissing) && service.enabled {
                HStack {
                    Button("Request or retry access") { service.requestAccess(); service.install() }
                    Button("Privacy & Security") {
                        service.openPrivacySettings()
                    }
                }
            }
            Divider()
            LabeledContent("Scanned today", value: String(service.scanned))
            LabeledContent("Secrets blocked", value: String(service.blocked))
            LabeledContent("Last protected event", value: service.last)
            if service.restarts > 0 {
                LabeledContent("Protection restarts today", value: String(service.restarts))
            }
            Divider()
            Toggle("On-device AI · " + (Intelligence.available ? "available" : "unavailable"), isOn: $service.ai)
            Button("Protected Secrets…") { Preferences.shared.show(secrets: true) }
            Button("Settings…") { Preferences.shared.show(secrets: false) }
            Toggle("Launch at login", isOn: Binding(get: { login == .enabled || login == .requiresApproval }, set: setLogin))
            if login == .requiresApproval {
                Button("Approve in Login Items") { SMAppService.openSystemSettingsLoginItems() }
            }
            if loginError { Text("Could not change Login Items").foregroundStyle(.red) }
            Divider()
            HStack {
                Button("Report a problem") { Preferences.shared.report() }
                Button("View on GitHub") {}.disabled(true).help("No published repository configured")
                Spacer()
                Button("Quit SafeEye") { NSApp.terminate(nil) }.keyboardShortcut("q")
            }.controlSize(.small)
            if let date = Self.buildDate {
                Text("Build · \(date.formatted(date:.abbreviated,time:.standard))")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(16).frame(width: 384)
        .onAppear { login = SMAppService.mainApp.status }
    }

    private func setLogin(_ enabled: Bool) {
        loginError = false
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch { loginError = true }
        login = SMAppService.mainApp.status
    }
}

@MainActor
final class Preferences: NSObject, NSWindowDelegate {
    static let shared = Preferences()
    private var window: NSWindow?

    func show(secrets: Bool) {
        window?.close()
        let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 420),
                             styleMask: [.titled, .closable], backing: .buffered, defer: false)
        panel.isRestorable = false
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.title = secrets ? "Protected Secrets" : "SafeEye Settings"
        panel.contentView = NSHostingView(rootView: SettingsView(service: .shared, secrets: secrets))
        window = panel
        panel.center()
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        window?.contentView = nil
        window = nil
    }

    func report() {
        let alert = NSAlert()
        alert.messageText = "Report a problem"
        alert.informativeText = "No reporting channel is configured. Copy a blank report for the maintainer. Never include pasted data or credentials."
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Copy template")
        if alert.runModal() == .alertSecondButtonReturn {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString("SafeEye · macOS version\nTarget app\nSynthetic steps\nExpected result\nActual result", forType: .string)
        }
    }
}

struct SettingsView: View {
    @ObservedObject var service: PasteGuard
    let secrets: Bool
    @State private var value = ""
    @State private var note = ""
    @State private var catalog: [AppCatalog.Entry] = []
    @State private var missing = Set<String>()
    private func refresh() {
        let common = PasteGuard.defaults + ["com.apple.Terminal", "com.googlecode.iterm2", "com.apple.Safari", "com.google.Chrome"]
        catalog = AppCatalog.entries(Set(service.apps + common))
        missing = Set(catalog.filter {
            service.apps.contains($0.id) && !$0.urls.isEmpty && !AppAccess.system.allows($0.id)
        }.map(\.id))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if secrets {
                Text("Exact matches only · 4–512 UTF-8 bytes · up to 32 entries")
                Text("Only keyed fingerprints and lengths are saved in Keychain. Encoded or modified copies can escape detection.")
                    .foregroundStyle(.secondary)
                HStack {
                    SecureField("Enter a secret", text: $value)
                    Button("Register") { change(nil) }.disabled(value.isEmpty || service.vault == nil)
                }
                List {
                    ForEach(Array((service.vault?.entries ?? []).enumerated()), id: \.element) { index, item in
                        HStack {
                            Text("Secret \(index + 1) · \(item.count) bytes")
                            Spacer()
                            Button("Remove", role: .destructive) { change(index) }
                        }
                    }
                }
                if service.vault == nil { Text("Keychain unavailable") }
            } else {
                Text("Check Command-V in selected apps").font(.headline)
                Text("Experimental. Other paste methods and typing bypass the guard. If focus cannot be verified, the paste is cancelled.")
                Toggle("Use plain text when formatting can’t be verified",isOn:$service.stripFormatting)
                Text("If the text passes inspection, SafeEye replaces the clipboard with plain text and pastes once. Formatting is lost.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                List {
                    ForEach(catalog) { item in
                        let id = item.id
                        Toggle(isOn: Binding(get: { service.apps.contains(id) }, set: { enabled in
                            service.select(enabled ? service.apps + [id] : service.apps.filter { $0 != id })
                        })) {
                            HStack {
                                if let url = item.urls.first {
                                    Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                                        .resizable().frame(width: 24, height: 24)
                                }
                                VStack(alignment: .leading) {
                                    Text(item.name)
                                    if service.apps.contains(id) && !item.urls.isEmpty {
                                        Text(missing.contains(id) ? "Permission required" : "Permission granted at last check")
                                            .font(.caption).foregroundStyle(missing.contains(id) ? Color.orange : Color.secondary)
                                    }
                                    Text(id).font(.caption).foregroundStyle(.secondary)
                                    if item.urls.count > 1 { Text("All matching installations").font(.caption) }
                                }
                            }.help(item.urls.map(\.path).joined(separator: "\n"))
                        }
                    }
                }
                .onAppear { refresh() }
                .onChange(of:service.apps) { refresh() }
                .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)) { _ in refresh() }
                .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didLaunchApplicationNotification)) { _ in refresh() }
                if !missing.isEmpty {
                    Button("Privacy & Security → " + AppAccess.pane) { service.openPrivacySettings() }
                }
                Button("Refresh applications") { refresh() }
                Button("Add application…") {
                    let chooser = NSOpenPanel()
                    chooser.allowedContentTypes = [.application]
                    chooser.allowsMultipleSelection = false
                    guard chooser.runModal() == .OK else { return }
                    guard let url = chooser.url, let item = AppCatalog.record(url),
                          item.id != Bundle.main.bundleIdentifier else { note = "Cannot identify this application"; return }
                    service.select(service.apps + [item.id])
                    note = "Selected " + item.name
                    refresh()
                }
            }
            Text(note).foregroundStyle(.secondary)
        }.padding(20).frame(width: 440, height: 420)
    }

    private func change(_ index: Int?) {
        guard var vault = service.vault else { return }
        defer { value = "" }
        do {
            if let index { vault.remove(index) } else { try vault.add(value) }
            try service.update(vault)
            note = "Saved in Keychain"
        } catch { note = "Could not save. Check length, capacity and Keychain access." }
    }
}
