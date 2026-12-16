import SwiftUI

@MainActor
final class Warning {
    enum Choice { case cancel, allow, redact, plain }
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

    func show(_ finding: Finding, app: String, complete: Bool, canCopyPlain: Bool,
              completion: @escaping (Choice) -> Void) {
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
            if canCopyPlain {
                Text("Copy Plain Text replaces the clipboard with the checked text only. Press ⌘V again to paste.").font(.caption)
            } else {
                Text(complete ? "Copy replaces the entire clipboard with [REDACTED]." : "Some formats couldn’t be checked. Copy a plain text selection and retry.").font(.caption)
            }
            HStack {
                Button("Cancel paste") { respond(.cancel) }
                if complete {
                    Button("Allow once") { respond(.allow) }
                    Button("Copy redacted text") { respond(.redact) }
                } else if canCopyPlain {
                    Button("Copy Plain Text") { respond(.plain) }
                }
            }
        }.padding(20))
        window.center()
        panel = window
        window.orderFrontRegardless()
    }
}

/// Only fixed instructions are displayed. Never activate or take keyboard focus.
@MainActor
final class PasteNotice {
    private var window: NSPanel?
    private var expiry: Task<Void,Never>?

    func hide() {
        expiry?.cancel()
        expiry = nil
        window?.orderOut(nil)
        window = nil
    }

    func show(_ hint: String, title heading: String) {
        hide()
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })
                ?? NSScreen.main else { return }
        let area = screen.visibleFrame
        let frame = NSRect(x:area.midX - 185,y:area.maxY - 94,width:370,height:80)
        let panel = NSPanel(contentRect:frame,styleMask:[.borderless,.nonactivatingPanel],
                            backing:.buffered,defer:false)
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.isRestorable = false
        panel.collectionBehavior = [.moveToActiveSpace,.fullScreenAuxiliary]
        // Keep this borderless panel independent of SwiftUI window size negotiation.
        let title = NSTextField(labelWithString:heading)
        title.font = .boldSystemFont(ofSize:NSFont.systemFontSize)
        title.frame = NSRect(x:14,y:48,width:342,height:20)
        let message = NSTextField(wrappingLabelWithString:hint)
        message.textColor = .secondaryLabelColor
        message.frame = NSRect(x:14,y:6,width:342,height:40)
        panel.contentView?.addSubview(title)
        panel.contentView?.addSubview(message)
        window = panel
        panel.orderFrontRegardless()
        expiry = Task { [weak self] in
            try? await Task.sleep(for:.seconds(4))
            if !Task.isCancelled { self?.hide() }
        }
    }
}
