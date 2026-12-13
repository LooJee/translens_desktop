import Foundation
import Security

enum KeychainError: LocalizedError {
    case unexpectedStatus(OSStatus)

    var errorDescription: String? {
        switch self {
        case .unexpectedStatus(let status):
            if let message = SecCopyErrorMessageString(status, nil) as String? {
                return "Keychain 错误 (\(status)): \(message)"
            }
            return "Keychain 错误 (\(status))"
        }
    }
}

actor KeychainStore {
    private let service: String
    private var cache: [String: String] = [:]
    private var loadedProfiles: Set<String> = []

    init(service: String = "com.loojee.translens.apikeys") {
        self.service = service
    }

    func getKey(for profileId: String) -> String {
        if loadedProfiles.contains(profileId) {
            return cache[profileId] ?? ""
        }
        let value = readFromKeychain(account: profileId) ?? ""
        cache[profileId] = value
        loadedProfiles.insert(profileId)
        return value
    }

    func hasKey(for profileId: String) -> Bool {
        !getKey(for: profileId).isEmpty
    }

    func setKey(_ key: String, for profileId: String) throws {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            deleteKey(for: profileId)
            return
        }

        let data = Data(trimmed.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: profileId,
        ]

        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
        ]

        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecItemNotFound {
            var addQuery = query
            addQuery[kSecValueData as String] = data
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            guard addStatus == errSecSuccess else {
                throw KeychainError.unexpectedStatus(addStatus)
            }
        } else if updateStatus != errSecSuccess {
            throw KeychainError.unexpectedStatus(updateStatus)
        }

        cache[profileId] = trimmed
        loadedProfiles.insert(profileId)
    }

    func deleteKey(for profileId: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: profileId,
        ]
        SecItemDelete(query as CFDictionary)
        cache[profileId] = ""
        loadedProfiles.insert(profileId)
    }

    private func readFromKeychain(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
