import AppKit

@MainActor
enum AppCatalog {
    struct Record {
        let id: String
        let name: String
        let url: URL
    }
    struct Entry: Identifiable {
        let id: String
        let name: String
        let urls: [URL]
    }

    static func record(_ url: URL) -> Record? {
        let path = URL(fileURLWithPath: url.standardizedFileURL.resolvingSymlinksInPath().path, isDirectory: true)
        guard path.isFileURL, let bundle = Bundle(url: path),
              let id = bundle.bundleIdentifier, !id.isEmpty else { return nil }
        let name = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? FileManager.default.displayName(atPath: path.path)
        return Record(id: id, name: name, url: path)
    }

    static func entry(_ id: String, _ records: [Record]) -> Entry {
        let matches = records.filter { $0.id == id }
        let names = Set(matches.map(\.name)).sorted()
        let paths = Set(matches.map(\.url)).sorted { $0.path < $1.path }
        return Entry(id: id, name: names.isEmpty ? "Not located" : names.joined(separator: " / "), urls: paths)
    }

    static func entries(_ ids: Set<String>) -> [Entry] {
        let running = NSWorkspace.shared.runningApplications.compactMap(\.bundleURL)
        let candidates = ids.flatMap { NSWorkspace.shared.urlsForApplications(withBundleIdentifier: $0) }
        let installed = FileManager.default.urls(for: .applicationDirectory, in: [.localDomainMask,.userDomainMask])
            .flatMap { (try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil)) ?? [] }
            .filter { $0.pathExtension == "app" }
        let records = Set(running + candidates + installed).compactMap { record($0) }
        return ids.sorted().map { entry($0,records) }
    }
}
