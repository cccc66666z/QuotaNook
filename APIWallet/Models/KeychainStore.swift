import Foundation
import Security

/// API Key 只写入系统 Keychain；账户元数据单独存储在本机偏好设置中。
enum KeychainStore {
    enum KeychainError: LocalizedError {
        case unexpectedStatus(OSStatus)
        case invalidData

        var errorDescription: String? {
            switch self {
            case .unexpectedStatus(let status): return AppLocalization.format("Keychain operation failed (%@)", String(status))
            case .invalidData: return AppLocalization.string("Keychain returned unreadable data")
            }
        }
    }

    /// 注入系统调用边界，便于验证 Keychain 失败时不会被吞掉。
    struct Operations {
        let add: ([String: Any]) -> OSStatus
        let update: ([String: Any], [String: Any]) -> OSStatus
        let delete: ([String: Any]) -> OSStatus
        let read: ([String: Any], UnsafeMutablePointer<CFTypeRef?>) -> OSStatus

        static let system = Operations(
            add: { SecItemAdd($0 as CFDictionary, nil) },
            update: { SecItemUpdate($0 as CFDictionary, $1 as CFDictionary) },
            delete: { SecItemDelete($0 as CFDictionary) },
            read: { SecItemCopyMatching($0 as CFDictionary, $1) }
        )
    }

    static func save(_ value: String, for key: String) throws {
        try save(value, for: key, using: .system)
    }

    static func save(_ value: String, for key: String, using operations: Operations) throws {
        let query = baseQuery(for: key)
        let attributes: [String: Any] = [
            kSecValueData as String: Data(value.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]

        let updateStatus = operations.update(query, attributes)
        if updateStatus == errSecSuccess { return }
        guard updateStatus == errSecItemNotFound else {
            throw KeychainError.unexpectedStatus(updateStatus)
        }

        var addAttributes = query
        attributes.forEach { addAttributes[$0.key] = $0.value }
        let addStatus = operations.add(addAttributes)
        guard addStatus == errSecSuccess else {
            throw KeychainError.unexpectedStatus(addStatus)
        }
    }

    static func read(for key: String) throws -> String? {
        try read(for: key, using: .system)
    }

    static func read(for key: String, using operations: Operations) throws -> String? {
        var query = baseQuery(for: key)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = operations.read(query, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw KeychainError.unexpectedStatus(status) }
        guard let data = result as? Data, let value = String(data: data, encoding: .utf8) else {
            throw KeychainError.invalidData
        }
        return value
    }

    static func delete(for key: String) throws {
        try delete(for: key, using: .system)
    }

    static func delete(for key: String, using operations: Operations) throws {
        let status = operations.delete(baseQuery(for: key))
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.unexpectedStatus(status)
        }
    }

    private static func baseQuery(for key: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Bundle.main.bundleIdentifier ?? "com.cue.apiwallet",
            kSecAttrAccount as String: key
        ]
    }
}
