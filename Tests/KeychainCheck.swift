import Foundation
import Security
import CryptoKit

@main
struct KeychainCheck {
    // Only built by scripts/keychain.sh with a unique, isolated item name.
    static func main() {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: isolatedService, kSecAttrAccount as String: "protected.v1"]
        guard isolatedService.hasPrefix("pl.safeeye.test."),
              SecItemCopyMatching(query as CFDictionary, nil) == errSecItemNotFound else {
            print("Cannot open isolated test namespace")
            exit(1)
        }
        var passed = false
        do {
            var vault = try Protected.load()
            let synthetic = "test-only-" + UUID().uuidString
            try vault.add(synthetic)
            try vault.save()
            let restored = try Protected.load()
            passed = restored.match("prefix" + synthetic + "suffix") == .block && restored.entries == vault.entries
            vault.remove(0)
            try vault.save()
            let cleared = try Protected.load()
            passed = passed && cleared.entries.isEmpty
        } catch { passed = false }
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            print("Test item cleanup failed")
            exit(1)
        }
        guard passed else { print("Keychain test failed"); exit(1) }
        print("PASS · isolated Keychain create, reload, embedded match, update and cleanup")
    }
}
