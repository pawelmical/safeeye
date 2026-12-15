import SwiftUI

@MainActor
final class Warning {
    enum Choice { case cancel, allow, redact }
    private var panel: NSPanel?
    var visible: Bool { panel != nil }
    private var answer: ((Choice) -> Void)?
    func dismiss(_ choice: Choice = .cancel) {
        panel?.orderOut(nil)
        panel = nil
        let callback = answer
        answer = nil
        callback?(choice)
    }

    func show(_ finding: Finding, app: String, completion: @escaping (Choice) -> Void) {
        dismiss()
        answer = completion
        let window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 436, height: 260),
                             styleMask: [.titled, .nonactivatingPanel], backing: .buffered, defer: false)
        window.title = "SafeEye"
        window.level = .floating
        window.hidesOnDeactivate = false
        window.isRestorable = false
        window.contentView = NSHostingView(rootView: VStack(alignment: .leading, spacing: 12) {
            Label("Sensitive data detected", systemImage: "exclamationmark.shield").font(.title2.bold())
            Text("Potential API credentials were detected before pasting.")
            Text("\(finding.category) · \(app)").bold()
            Text(finding.method).foregroundStyle(.secondary)
            Text("Copy replaces the entire clipboard with [REDACTED].").font(.caption)
            HStack {
                Button("Cancel paste") { [weak self] in self?.dismiss() }
                Button("Allow once") { [weak self] in self?.dismiss(.allow) }
                Button("Copy redacted text") { [weak self] in self?.dismiss(.redact) }
            }
        }.padding(20))
        window.center()
        panel = window
        window.orderFrontRegardless()
    }
}
