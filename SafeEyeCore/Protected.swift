import Foundation
import CryptoKit
import Security

struct Fingerprint: Codable, Hashable, Sendable {
    let count: Int
    let digest: Data
}

struct Protected: Sendable {
    enum Failure: Error { case invalid, unavailable }
    private let key: SymmetricKey
    private(set) var entries: [Fingerprint]

    init(key: SymmetricKey, entries: [Fingerprint] = []) {
        self.key = key
        self.entries = entries
    }

    private func sign(_ bytes: Data) -> Data {
        Data(HMAC<SHA256>.authenticationCode(for: bytes, using: key))
    }

    mutating func add(_ value: String) throws {
        let data = Data(value.utf8)
        guard (4...512).contains(data.count), entries.count < 32 else { throw Failure.invalid }
        let item = Fingerprint(count: data.count, digest: sign(data))
        if !entries.contains(item) { entries.append(item) }
    }

    mutating func remove(_ index: Int) { entries.remove(at: index) }

    // Test every possible byte offset, including punctuation and embedded values.
    // Budget exhaustion always requires a user decision.
    func match(_ input: String) -> Verdict {
        guard !entries.isEmpty else { return .allow }
        let data = Data(input.utf8)
        var budget = 100_000
        for (size, group) in Dictionary(grouping: entries, by: \.count) where size <= data.count {
            let targets = Set(group.map(\.digest))
            for start in 0...(data.count - size) {
                guard budget > 0 else { return .review }
                budget -= 1
                if targets.contains(sign(data[start..<(start + size)])) { return .block }
            }
        }
        return .allow
    }

    // Store both the random key and fingerprints in one device-local Keychain item.
    private struct Record: Codable { let key: Data; let entries: [Fingerprint] }
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "pl.safeeye.local",
         kSecAttrAccount as String: "protected.v1",
         kSecAttrSynchronizable as String: false]
    }

    static func load() throws -> Protected {
        var request = query
        request[kSecReturnData as String] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &item)
        if status == errSecItemNotFound {
            guard !UserDefaults.standard.bool(forKey: "hasProtected") else { throw Failure.unavailable }
            return Protected(key: SymmetricKey(size: .bits256))
        }
        guard status == errSecSuccess, let data = item as? Data,
              let record = try? JSONDecoder().decode(Record.self, from: data),
              record.key.count == 32, record.entries.count <= 32,
              record.entries.allSatisfy({ (4...512).contains($0.count) && $0.digest.count == 32 })
        else { throw Failure.unavailable }
        return Protected(key: SymmetricKey(data: record.key), entries: record.entries)
    }

    func save() throws {
        let record = Record(key: key.withUnsafeBytes { Data($0) }, entries: entries)
        let fields: [String: Any] = [kSecValueData as String: try JSONEncoder().encode(record),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        var status = SecItemUpdate(Self.query as CFDictionary, fields as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(Self.query.merging(fields) { $1 } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Failure.unavailable }
        UserDefaults.standard.set(!entries.isEmpty, forKey: "hasProtected")
    }
}
