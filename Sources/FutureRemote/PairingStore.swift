import CryptoKit
import Foundation
import Security

/// A device this one is paired with (docs/DESIGN.md, 7).
public struct PairedDevice: Codable, Sendable, Hashable, Identifiable {
    /// What the other device is to this one.
    public enum Role: String, Codable, Sendable {
        /// It lends to this device: this one connects to it.
        case lender
        /// It borrows from this device: it connects here, and may use what `lends` grants.
        case borrower
    }

    public var peer: DeviceIdentity
    public var role: Role
    /// For a borrower: what this device lends it. Each is allowed on its own.
    public var lends: Set<Capability>
    public var pairedAt: Date

    public var id: UUID { peer.id }

    public init(peer: DeviceIdentity, role: Role, lends: Set<Capability> = [], pairedAt: Date = Date()) {
        self.peer = peer
        self.role = role
        self.lends = lends
        self.pairedAt = pairedAt
    }
}

/// Where pairings and their keys are kept: the Keychain in the apps, memory in tests. Keys never go
/// in a scenario or a settings file.
public protocol PairingStore: Sendable {
    /// This device's own identity, made the first time it's asked for.
    func identity(named name: String) throws -> DeviceIdentity
    func devices() throws -> [PairedDevice]
    func key(for device: UUID) throws -> SymmetricKey?
    func save(_ device: PairedDevice, key: SymmetricKey) throws
    /// Changes what's lent, keeping the key.
    func update(_ device: PairedDevice) throws
    /// Revokes a pairing: the key goes, and the device can't connect again without pairing.
    func remove(_ device: UUID) throws
}

extension PairingStore {
    public func device(_ id: UUID) throws -> PairedDevice? {
        try devices().first { $0.id == id }
    }
}

public final class MemoryPairingStore: PairingStore, @unchecked Sendable {
    private let lock = NSLock()
    private var me: DeviceIdentity?
    private var entries: [UUID: (device: PairedDevice, key: SymmetricKey)] = [:]

    public init(identity: DeviceIdentity? = nil) {
        me = identity
    }

    public func identity(named name: String) throws -> DeviceIdentity {
        lock.lock()
        defer { lock.unlock() }
        if let me { return me }
        let made = DeviceIdentity(name: name)
        me = made
        return made
    }

    public func devices() throws -> [PairedDevice] {
        lock.lock()
        defer { lock.unlock() }
        return entries.values.map(\.device).sorted { $0.pairedAt < $1.pairedAt }
    }

    public func key(for device: UUID) throws -> SymmetricKey? {
        lock.lock()
        defer { lock.unlock() }
        return entries[device]?.key
    }

    public func save(_ device: PairedDevice, key: SymmetricKey) throws {
        lock.lock()
        defer { lock.unlock() }
        entries[device.id] = (device, key)
    }

    public func update(_ device: PairedDevice) throws {
        lock.lock()
        defer { lock.unlock() }
        guard let key = entries[device.id]?.key else { throw RemoteError.notPaired }
        entries[device.id] = (device, key)
    }

    public func remove(_ device: UUID) throws {
        lock.lock()
        defer { lock.unlock() }
        entries[device] = nil
    }
}

/// Pairings in the Keychain: one generic password for each, its key as the secret and the device as
/// JSON in the item's attributes, and one for this device's identity.
public final class KeychainPairingStore: PairingStore {
    public let service: String
    private static let identityAccount = "this-device"

    public init(service: String = "com.editthefuture.pairing") {
        self.service = service
    }

    public func identity(named name: String) throws -> DeviceIdentity {
        if let data = try read(Self.identityAccount, returning: kSecReturnData),
           let found = try? JSONDecoder().decode(DeviceIdentity.self, from: data) {
            return found
        }
        let made = DeviceIdentity(name: name)
        try write(Self.identityAccount, secret: JSONEncoder().encode(made), attributes: nil, label: "Edit The Future: this device")
        return made
    }

    public func devices() throws -> [PairedDevice] {
        var query = base()
        query[kSecReturnAttributes as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitAll
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return [] }
        guard status == errSecSuccess, let items = result as? [[String: Any]] else { throw PairingKeychainError(status) }
        return items.compactMap { item in
            guard (item[kSecAttrAccount as String] as? String) != Self.identityAccount,
                  let data = item[kSecAttrGeneric as String] as? Data else { return nil }
            return try? JSONDecoder().decode(PairedDevice.self, from: data)
        }.sorted { $0.pairedAt < $1.pairedAt }
    }

    public func key(for device: UUID) throws -> SymmetricKey? {
        try read(device.uuidString, returning: kSecReturnData).map(SymmetricKey.init(data:))
    }

    public func save(_ device: PairedDevice, key: SymmetricKey) throws {
        try write(device.id.uuidString, secret: key.withUnsafeBytes { Data($0) }, attributes: JSONEncoder().encode(device),
                  label: "Edit The Future: paired with \(device.peer.name)")
    }

    public func update(_ device: PairedDevice) throws {
        let status = SecItemUpdate(query(device.id.uuidString) as CFDictionary,
                                   [kSecAttrGeneric as String: try JSONEncoder().encode(device)] as CFDictionary)
        if status == errSecItemNotFound { throw RemoteError.notPaired }
        guard status == errSecSuccess else { throw PairingKeychainError(status) }
    }

    public func remove(_ device: UUID) throws {
        let status = SecItemDelete(query(device.uuidString) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw PairingKeychainError(status) }
    }

    // MARK: Helpers

    private func base() -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
    }

    private func query(_ account: String) -> [String: Any] {
        var query = base()
        query[kSecAttrAccount as String] = account
        return query
    }

    private func read(_ account: String, returning: CFString) throws -> Data? {
        var query = query(account)
        query[returning as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw PairingKeychainError(status) }
        return result as? Data
    }

    private func write(_ account: String, secret: Data, attributes: Data?, label: String) throws {
        var update: [String: Any] = [kSecValueData as String: secret, kSecAttrLabel as String: label]
        if let attributes { update[kSecAttrGeneric as String] = attributes }
        let status = SecItemUpdate(query(account) as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound {
            var add = query(account)
            add.merge(update) { $1 }
            // Kept on this device only: a pairing is between two devices, not an iCloud account.
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            let added = SecItemAdd(add as CFDictionary, nil)
            guard added == errSecSuccess else { throw PairingKeychainError(added) }
        } else if status != errSecSuccess {
            throw PairingKeychainError(status)
        }
    }
}

public struct PairingKeychainError: Error, CustomStringConvertible {
    public let status: OSStatus
    init(_ status: OSStatus) { self.status = status }
    public var description: String {
        "The Keychain said: " + (SecCopyErrorMessageString(status, nil) as String? ?? "error \(status)")
    }
}
