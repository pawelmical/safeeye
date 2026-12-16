import SwiftUI

@MainActor
final class Warning {
    enum Choice { case cancel, allow, redact }
    private var panel: NSPanel?
    func contains(_ point: CGPoint) -> Bool {
        guard let panel, let screen = NSScreen.screens.first else { return false }
        return panel.frame.contains(CGPoint(x:point.x,y:screen.frame.maxY-point.y))
    }
    private var answer: ((Choice) -> Void)?
    func dismiss(_ choice: Choice = .cancel) {
        panel?.orderOut(nil)
        panel = nil
        let callback = answer
        answer = nil
        callback?(choice)
    }

    func show(_ finding: Finding, app: String, complete: Bool, completion: @escaping (Choice) -> Void) {
        dismiss()
        answer = completion
        let window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 436, height: 260),
                             styleMask: [.titled, .nonactivatingPanel], backing: .buffered, defer: false)
        window.title = "SafeEye"
        window.level = .floating
        window.hidesOnDeactivate = false
        window.isRestorable = false
        let respond: (Choice) -> Void = { [weak self,weak window] choice in
            guard let self, let window, self.panel === window else { return }
            self.dismiss(choice)
        }
        window.contentView = NSHostingView(rootView: VStack(alignment: .leading, spacing: 12) {
            Label(finding.verdict == .block ? "Sensitive data detected" : "Paste needs review", systemImage: "exclamationmark.shield").font(.title2.bold())
            Text(finding.verdict == .block ? "Potential API credentials were detected before pasting." : "SafeEye could not confirm that all content is safe.")
            Text("\(finding.category) · \(app)").bold()
            Text(finding.method).foregroundStyle(.secondary)
            Text(complete ? "Copy replaces the entire clipboard with [REDACTED]." : "Incomplete inspection. Copy plain text and try again.").font(.caption)
            HStack {
                Button("Cancel paste") { respond(.cancel) }
                Button("Allow once") { respond(.allow) }.disabled(!complete)
                Button("Copy redacted text") { respond(.redact) }.disabled(!complete)
            }
        }.padding(20))
        window.center()
        panel = window
        window.orderFrontRegardless()
    }
}
