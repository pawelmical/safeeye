import SwiftUI

@MainActor
final class Warning {
    enum Choice { case cancel, allow, redact, plain, pastePlain }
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

    func show(_ assessment: ClipboardSnapshot.Assessment, app: String,
              completion: @escaping (Choice) -> Void) {
        dismiss()
        answer = completion
        let finding = assessment.finding
        let canCopyPlain = assessment.plainCopy != nil
        let blocked = finding.verdict == .block
        let title = canCopyPlain ? "Paste as plain text?" : blocked ? "Sensitive data detected" : "Paste needs review"
        let window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 480, height: 260),
                             styleMask: [.titled, .nonactivatingPanel], backing: .buffered, defer: false)
        window.title = "SafeEye"
        window.level = .floating
        window.hidesOnDeactivate = false
        window.isRestorable = false
        let respond: (Choice) -> Void = { [weak self,weak window] choice in
            guard let self, let window, self.panel === window else { return }
            self.dismiss(choice)
        }
        let host = NSHostingView(rootView: VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: canCopyPlain ? "doc.plaintext" : "exclamationmark.shield").font(.title2.bold())
            Text("\(finding.category) · \(app)").bold().lineLimit(2)
            Text("\(finding.method) · \(assessment.source.rawValue)").foregroundStyle(.secondary)
            if canCopyPlain {
                Text("SafeEye checked the text but couldn’t verify every format. Both options replace the clipboard with plain text. Continue also pastes it once.")
            } else if assessment.original {
                Text(blocked ? "This paste may contain a credential. Continue only if you intend to share it." : "Check the content before continuing.")
                if blocked { Text("Copy Redacted Text replaces the entire clipboard with [REDACTED].").font(.caption) }
            } else {
                Text("Some content couldn’t be verified. Copy a plain text selection and try again.")
            }
            HStack {
                Button("Cancel") { respond(.cancel) }
                Spacer()
                if assessment.original {
                    if blocked { Button("Copy Redacted Text") { respond(.redact) } }
                    Button("Continue Once") { respond(.allow) }
                } else if canCopyPlain {
                    Button("Copy Plain Text") { respond(.plain) }
                    Button("Continue as Plain Text") { respond(.pastePlain) }
                }
            }
        }.padding(20).frame(width:480).fixedSize(horizontal:false,vertical:true))
        window.contentView = host
        window.setContentSize(host.fittingSize)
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
