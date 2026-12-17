import AppKit

@main
struct WarningChecks {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let warning = Warning()
        let assessment = ClipboardSnapshot.Assessment(
            finding: Finding(verdict:.block,category:"Synthetic",method:"Local test"),
            source:.plain,original:true)
        var calls = 0
        warning.show(assessment,app:"SafeEyeReceiver") { _ in calls += 1 }
        guard let panel = app.windows.first(where:{ $0.title == "SafeEye" && $0.isVisible }) as? NSPanel,
              !panel.canBecomeKey, !panel.canBecomeMain, panel.contentView?.acceptsFirstMouse(for:nil) == true
        else { print("FAIL warning may take focus or discard first click"); exit(1) }
        let frame = panel.frame
        let point = CGPoint(x:frame.midX,y:frame.midY)
        guard warning.contains(point), !warning.contains(CGPoint(x:frame.minX-1,y:frame.midY)) else {
            print("FAIL panel geometry"); exit(1)
        }
        warning.dismiss(.cancel)
        warning.dismiss(.allow)
        guard !warning.contains(point), calls == 1 else { print("FAIL stale warning"); exit(1) }
        print("PASS non-key warning, first mouse, panel bounds and single dismissal")
    }
}
