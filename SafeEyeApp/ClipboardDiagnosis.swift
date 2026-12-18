#if DEBUG
import AppKit
import CryptoKit

/// Debug only: `SafeEye --diagnose-clipboard` reads the general pasteboard once and
/// prints its shape and SafeEye's decision. It prints type names, byte counts and
/// fixed decision labels, never clipboard content. Opaque types are not fetched.
enum ClipboardDiagnosis {
    @MainActor static func run() {
        let board = NSPasteboard.general
        let version = board.changeCount
        let items = board.pasteboardItems ?? []
        ReceiverDriver.write("SafeEye clipboard diagnosis · types and sizes only, no content")
        ReceiverDriver.write("items \(items.count)")
        for (index,item) in items.prefix(16).enumerated() {
            let types = item.types.prefix(16).map { type -> String in
                guard ClipboardSnapshot.reads(type.rawValue) else { return "\(type.rawValue) (not read)" }
                return "\(type.rawValue) \(item.data(forType:type)?.count ?? -1) B"
            }
            ReceiverDriver.write("item \(index+1): " + types.joined(separator:" · "))
        }
        let snapshot: ClipboardSnapshot
        do { snapshot = try ClipboardSnapshot.capture(board,version:version) } catch {
            ReceiverDriver.write("capture failed: \(error)")
            return
        }
        // Registered secrets stay in the Keychain. Only built-in rules run here.
        let vault = Protected(key:SymmetricKey(size:.bits256))
        let done = DispatchSemaphore(value:0)
        nonisolated(unsafe) var result: ClipboardSnapshot.Assessment?
        Task.detached {
            result = await snapshot.inspect(vault:vault,ai:false)
            done.signal()
        }
        done.wait()
        guard let assessment = result else { ReceiverDriver.write("inspection cancelled"); return }
        let finding = assessment.finding
        ReceiverDriver.write("decision \(finding.verdict) · \(finding.category) · \(finding.method) · \(assessment.source.rawValue)")
        for strip in [true,false] {
            let label = switch assessment.automaticDelivery(stripFormatting:strip) {
            case .original: "paste original"
            case .plain: "paste plain text automatically"
            case .ask: "warning"
            }
            ReceiverDriver.write("strip formatting \(strip ? "on" : "off"): \(label)")
        }
        var actions = [String]()
        if assessment.textOnlyPaste != nil { actions.append("Continue as Plain Text") }
        else if assessment.sensitivePaste != nil { actions.append("Paste Sensitive Text Once") }
        else if assessment.original {
            if finding.verdict == .block { actions.append("Copy Redacted Text") }
            actions.append("Continue Once")
        } else if assessment.plainCopy != nil { actions += ["Copy Plain Text","Continue as Plain Text"] }
        ReceiverDriver.write("warning actions: Cancel" + actions.map { " · " + $0 }.joined())
    }
}
#endif
