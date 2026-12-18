import AppKit
#if DEBUG
import LinkPresentation
#endif

// This target has no dependency on the scanner. Only text-change notifications
// count as delivery. Edit/Paste goes through the normal responder chain.
@MainActor
final class Receiver: NSObject, NSApplicationDelegate, NSTextFieldDelegate, NSTextViewDelegate {
    private let marker = "pushover_token=" + String(repeating: "aB3", count: 10)
    private var windows: [NSWindow] = []
    private var fields: [NSTextField] = []
    private var views: [NSTextView] = []
    private var labels: [NSTextField] = []
    private var ordinary = 0, secrets = 0, other = 0, duplicates = 0
    private var expected: String?
    private var seen = Set<String>()
    private var timings: [Double] = []
    private var start: UInt64 = 0
    private var remaining = 0
    private var deadline: Task<Void, Never>?
    private var batch = false
    private var mixed = false
    private var stopped = false
    private var round = 0
    private var serial = 0
    private var edit: (location:Int, retained:Int)?
    private var monitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Observe selection geometry only. Return every key unchanged.
        monitor = NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] event in
            self?.edit = nil
            if event.keyCode == 9, event.modifierFlags.contains(.command),
               let editor = NSApp.keyWindow?.firstResponder as? NSTextView {
                let range = editor.selectedRange()
                self?.edit = (range.location,editor.textStorage!.length - range.length)
            }
            return event
        }
        let bar = NSMenu()
        let edit = NSMenu(title: "Edit")
        let root = bar.addItem(withTitle: "Edit", action: nil, keyEquivalent: "")
        root.submenu = edit
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        NSApp.mainMenu = bar
        for index in 0...1 {
            let frame = NSRect(x: 60 + index * 480, y: 240, width: 470, height: 370)
            let window = NSWindow(contentRect: frame, styleMask: [.titled,.closable], backing: .buffered, defer: false)
            window.title = index == 0 ? "Receiver A" : "Receiver B"
            window.isRestorable = false
            window.isReleasedWhenClosed = false
            let field = NSTextField()
            field.placeholderString = "Plain text"
            field.delegate = self
            let rich = NSTextView()
            rich.isRichText = true
            rich.isAutomaticLinkDetectionEnabled = false
            rich.isContinuousSpellCheckingEnabled = false
            rich.allowsUndo = false
            rich.delegate = self
            let result = NSTextField(wrappingLabelWithString: "")
            let buttons = NSStackView()
            for (name, action) in [("Ordinary",#selector(normal)), ("Secret",#selector(secret)),
                                   ("Delayed",#selector(delayed)), ("100 plain",#selector(series)), ("Reset",#selector(reset))] {
                buttons.addArrangedSubview(NSButton(title: name, target: self, action: action))
            }
            let extra = NSStackView(views:[
                NSButton(title:"100 mixed",target:self,action:#selector(mixedSeries)),
                NSButton(title:"Extra format",target:self,action:#selector(extraFormat))])
            let stack = NSStackView(views: [NSTextField(labelWithString: "Fixture buttons replace the clipboard. Use ⌘V in either field."),
                                            buttons,extra,field,rich,result])
            stack.orientation = .vertical
            stack.spacing = 12
            for v in [field, rich, result] as [NSView] { v.widthAnchor.constraint(equalToConstant: 434).isActive = true }
            rich.heightAnchor.constraint(equalToConstant: 100).isActive = true
            stack.frame = window.contentView!.bounds
            window.contentView?.addSubview(stack)
            fields.append(field); views.append(rich); labels.append(result); windows.append(window)
            window.orderFront(nil)
        }
        windows[0].makeKeyAndOrderFront(nil)
        windows[0].makeFirstResponder(fields[0])
        NSApp.activate(ignoringOtherApps: true)
        report("Ready")
        #if DEBUG
        let listSecret = CommandLine.arguments.contains("--arm-list-secret")
        let format = CommandLine.arguments.contains("--arm-format")
        let formatSecret = CommandLine.arguments.contains("--arm-format-secret")
        let hold = CommandLine.arguments.contains("--arm-hold") || listSecret || formatSecret
        let sensitive = CommandLine.arguments.contains("--arm-sensitive")
        let extra = CommandLine.arguments.contains("--arm-extra")
        let everyday = CommandLine.arguments.contains("--arm-mixed")
        let image = CommandLine.arguments.contains("--arm-image")
        let linkPreview = CommandLine.arguments.contains("--arm-link-preview")
        let safari = CommandLine.arguments.contains("--arm-safari-selection")
        let historyMarker = CommandLine.arguments.contains("--arm-history-marker")
        if hold || sensitive || extra || everyday || format || image || linkPreview || safari || historyMarker
            || CommandLine.arguments.contains("--arm-series") {
            Task { @MainActor in
                let deadline = ContinuousClock.now + .seconds(3)
                while !NSApp.isActive || !windows[0].isKeyWindow || fields[0].currentEditor() == nil
                        || fields[0].currentEditor() !== windows[0].firstResponder {
                    guard ContinuousClock.now < deadline else { fail("Activation timeout"); return }
                    try? await Task.sleep(for:.milliseconds(25))
                }
                if image {
                    // A synthetic 2×2 bitmap, the shape AppKit writes for a copied image.
                    let bitmap = NSImage(size:NSSize(width:2,height:2))
                    bitmap.lockFocus(); NSColor.systemBlue.setFill(); NSRect(x:0,y:0,width:2,height:2).fill(); bitmap.unlockFocus()
                    guard let tiff = bitmap.tiffRepresentation,
                          let version = Fixture.write(.general,types:["public.tiff":tiff])
                    else { fail("Fixture unavailable"); return }
                    // A text field ignores image data, so a delivered paste leaves it unchanged.
                    report("Ready for hold · generation \(version)")
                } else if linkPreview {
                    // The shape Safari writes for a copied address: text, URL and a link preview archive.
                    let link = Fixture.prefix + "SafeEye-1"
                    let metadata = LPLinkMetadata()
                    metadata.url = URL(string:link)
                    metadata.originalURL = metadata.url
                    metadata.title = "Documentation"
                    guard let archive = try? NSKeyedArchiver.archivedData(withRootObject:metadata,requiringSecureCoding:true),
                          let version = Fixture.write(.general,types:["public.utf8-plain-text":Data(link.utf8),
                              "public.url":Data(link.utf8),"com.apple.linkpresentation.metadata":archive])
                    else { fail("Fixture unavailable"); return }
                    report("Ready for hold · generation \(version)")
                } else if safari || historyMarker {
                    // Safari writes a web archive and WebKit data beside HTML and text. A
                    // clipboard history marker asks managers to skip the entry.
                    serial += 1
                    let (text,plain) = Fixture.sample(serial,mixed:false)
                    var types = plain
                    if safari {
                        types["public.html"] = Data(("<head><meta charset=\"UTF-8\"></head><p style=\"caret-color: rgb(0, 0, 0); "
                            + "font-family: -webkit-standard;\">\(text)</p>").utf8)
                        types["com.apple.webarchive"] = Data([1])
                        types["com.apple.WebKit.custom-pasteboard-data"] = Data([1])
                    } else {
                        types["org.nspasteboard.TransientType"] = Data()
                    }
                    guard let version = Fixture.write(.general,types:types) else { fail("Fixture unavailable"); return }
                    report("Ready for plain continuation · generation \(version)")
                } else if format || formatSecret {
                    let value = formatSecret ? marker : "SafeEye-1"
                    var types = Fixture.list(value)
                    types["public.html"] = Data("<span class=\"theme-dark\">\(value)</span>".utf8)
                    guard let version = Fixture.write(.general,types:types) else { fail("Fixture unavailable"); return }
                    let state = formatSecret ? "Ready for hold" : "Ready for plain continuation"
                    report(state + " · generation \(version)")
                } else if sensitive {
                    let types = ["public.utf8-plain-text":Data(marker.utf8),"org.example.extra":Data([1])]
                    guard let version = Fixture.write(.general,types:types) else { fail("Fixture unavailable"); return }
                    report("Ready for sensitive continuation · generation \(version)")
                } else if extra {
                    guard fields[0].currentEditor() === windows[0].firstResponder,
                          let version = writeExtra() else { fail("Fixture unavailable"); return }
                    report("Ready for plain continuation · generation \(version)")
                } else if listSecret {
                    guard let version = Fixture.write(.general,types:Fixture.list(marker))
                    else { fail("Fixture unavailable"); return }
                    report("Ready for hold · generation \(version)")
                } else if hold {
                    guard fields[0].currentEditor() === windows[0].firstResponder,
                          write(marker), let version = Fixture.version(.general,expected:marker)
                    else { fail("Fixture unavailable"); return }
                    report("Ready for hold · generation \(version)")
                } else if everyday { mixedSeries() } else { series() }
            }
        }
        #endif
    }

    private func report(_ state: String) {
        let counts = "Ordinary \(ordinary) · Secret \(secrets) · Other \(other) · Duplicates \(duplicates)"
        for label in labels { label.stringValue = counts + "\n" + state }
    }

    func controlTextDidChange(_ notification: Notification) {
        guard let field = notification.object as? NSTextField else { return }
        changed(field.stringValue, field === fields.first)
    }
    func textDidChange(_ notification: Notification) {
        guard let view = notification.object as? NSTextView else { return }
        changed(view.string, false)
    }

    private func changed(_ content: String, _ correctField: Bool) {
        let value = content as NSString
        let previous = edit
        edit = nil
        guard let previous, previous.location >= 0, previous.location <= previous.retained,
              value.length > previous.retained else {
            other += 1
            if batch { fail("Unexpected control change") } else { report("Unexpected control change") }
            return
        }
        let text = value.substring(with:NSRange(location:previous.location,length:value.length-previous.retained))
        let count = text.components(separatedBy: marker).count - 1
        let name = text.hasPrefix(Fixture.prefix) ? String(text.dropFirst(Fixture.prefix.count)) : text
        let ordinaryFixture = name.hasPrefix("SafeEye-") && name.count < 64 && Int(name.dropFirst(8)) != nil
        if count > 0 { secrets += count }
        else if ordinaryFixture { ordinary += 1 }
        else { other += 1 }
        let pieces = text.components(separatedBy: "SafeEye-").dropFirst()
        if pieces.count > 1 || count > 1 { duplicates += 1 }
        if ordinaryFixture, !seen.insert(text).inserted { duplicates += 1 }
        guard batch else { report("Control changed"); return }
        guard correctField, content == expected, text == expected, duplicates == 0, other == 0, secrets == 0 else {
            fail("Unexpected delivery or duplicate"); return
        }
        deadline?.cancel()
        timings.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6)
        expected = nil
        remaining -= 1
        report("Confirmed by field A")
        let current = round
        Task { @MainActor in
            guard batch, current == round else { return }
            if remaining > 0 { send() }
            else {
                batch = false
                let t = timings.sorted()
                report(String(format: "100 confirmed · ready to edit median %.2f ms · p95 %.2f ms", (t[49]+t[50])/2,t[94]))
            }
        }
    }

    private func write(_ value: String) -> Bool {
        let board = NSPasteboard.general
        board.clearContents()
        return board.setString(value, forType: .string)
    }
    @objc private func normal() { if !batch { serial += 1; report(write("SafeEye-\(serial)") ? "Ordinary ready" : "Copy failed") } }
    @objc private func secret() { if !batch { report(write(marker) ? "Synthetic ready" : "Copy failed") } }
    @objc private func delayed() {
        guard !batch else { return }
        report("Changing fixture in 2 seconds")
        deadline?.cancel()
        deadline = Task {
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { normal() }
        }
    }
    @objc private func reset() {
        deadline?.cancel()
        round += 1
        batch = false; stopped = false; expected = nil
        ordinary = 0; secrets = 0; other = 0; duplicates = 0
        seen.removeAll(); timings.removeAll()
        fields.forEach { $0.stringValue = "" }
        views.forEach { $0.string = "" }
        report("Ready")
    }
    @objc private func extraFormat() {
        guard !batch else { return }
        report(writeExtra() != nil ? "Extra format ready" : "Copy failed")
    }
    private func writeExtra() -> Int? {
        serial += 1
        var (_,types) = Fixture.sample(serial,mixed:false)
        types["org.example.extra"] = Data([1])
        return Fixture.write(.general,types:types)
    }
    @objc private func mixedSeries() { startSeries(mixed:true) }
    @objc private func series() { startSeries(mixed:false) }
    private func startSeries(mixed: Bool) {
        guard !batch else { return }
        reset()
        self.mixed = mixed
        windows[0].makeKeyAndOrderFront(nil)
        windows[0].makeFirstResponder(fields[0])
        remaining = 100
        batch = true
        let current = round
        Task { if batch && current == round { send() } }
    }
    private func fail(_ reason: String) {
        batch = false; stopped = true
        deadline?.cancel()
        report(reason)
    }
    private func send() {
        guard batch, !stopped, NSApp.isActive, windows[0].isKeyWindow,
              let editor = fields[0].currentEditor(), windows[0].firstResponder === editor else {
            fail("Focus lost"); return
        }
        serial += 1
        let (fixture,types) = Fixture.sample(serial,mixed:mixed)
        guard let version = Fixture.write(.general,types:types) else { fail("Fixture changed"); return }
        expected = fixture
        editor.selectAll(nil)
        guard NSPasteboard.general.changeCount == version else { fail("Fixture changed"); return }
        report("Ready for shortcut \(101-remaining) of 100 · generation \(version)")
        start = DispatchTime.now().uptimeNanoseconds
        deadline = Task {
            try? await Task.sleep(for: .seconds(15))
            if !Task.isCancelled && expected == fixture { fail("Delivery timeout") }
        }
        // An external operator sends ⌘V after this field is armed. No posting permission here.
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
let app = NSApplication.shared
let receiver = Receiver()
app.delegate = receiver
app.run()
