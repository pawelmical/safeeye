import AppKit

@main
struct IdentityChecks {
    @MainActor static func main() {
        let local = URL(fileURLWithPath: "/Applications/ChatGPT.app")
        if let id = Bundle(url: local)?.bundleIdentifier {
            let item = AppCatalog.record(local)!
            precondition(item.id == id && item.name == "ChatGPT")
            precondition(AppCatalog.entries([id]).contains { $0.id == id && $0.urls.contains(item.url) })
            print("PASS installed ChatGPT", id)
        } else { print("NOT TESTED installed ChatGPT") }
        precondition(AppCatalog.record(URL(fileURLWithPath: "/")) == nil)
        precondition(AppCatalog.entries(["pl.safeeye.test.uninstalled"]).first?.urls.isEmpty == true)
        let id = "pl.safeeye.same"
        let one = AppCatalog.Record(id: id, name: "One", url: local)
        let two = AppCatalog.Record(id: id, name: "Two", url: local.appendingPathComponent("two"))
        precondition(AppCatalog.entry(id,[one,two,one]).urls.count == 2)
        precondition(AppCatalog.entry(id,[two]).name == "Two")
        print("PASS no bundle, unresolved ID, duplicate installs, renamed app")
    }
}
