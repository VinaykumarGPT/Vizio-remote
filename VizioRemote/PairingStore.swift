import Foundation
import Security

struct PairingStore {
    private var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Bundle.main.bundleIdentifier ?? "local.vizioremote",
            kSecAttrAccount as String: "smartcast-tv",
        ]
    }

    func load() throws -> TVPairing? {
        var result: CFTypeRef?
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data,
              let pairing = try? JSONDecoder().decode(TVPairing.self, from: data) else {
            throw SmartCastError.storage
        }
        return pairing
    }

    func save(_ pairing: TVPairing) throws {
        let data = try JSONEncoder().encode(pairing)
        let attributes: [String: Any] = [kSecValueData as String: data]
        let result = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if result == errSecSuccess { return }
        guard result == errSecItemNotFound else { throw SmartCastError.storage }
        var entry = query.merging(attributes) { _, value in value }
        entry[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        guard SecItemAdd(entry as CFDictionary, nil) == errSecSuccess else { throw SmartCastError.storage }
    }
}
