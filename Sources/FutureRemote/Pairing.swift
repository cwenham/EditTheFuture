import CryptoKit
import Foundation

/// Pairing two devices (docs/DESIGN.md, 7): a Curve25519 key exchange, checked by a six-digit code
/// that both devices show.
///
/// 1. The borrower (the Mac) sends its identity and a commitment: the hash of its one-time public
///    key and a nonce.
/// 2. The lender (the iPhone) answers with its identity, one-time public key and nonce.
/// 3. The borrower reveals its public key and nonce; the lender checks them against the commitment.
/// 4. Both work out the code from everything sent. The lender shows it and asks whether to allow
///    the borrower; the person types it on the borrower.
/// 5. Each proves it has the same key with an HMAC, and both keep the key for TLS-PSK.
///
/// Someone recording the exchange learns nothing of the key: it comes from the key exchange, not the
/// code. Someone in the middle has to make the two devices show the same code, and the commitment
/// stops them choosing a key that does, so they have one chance in a million.
public enum Pairing {
    static let version = 1
    static let codeDigits = 6

    enum Message: Codable, Sendable, Hashable {
        case offer(device: DeviceIdentity, commitment: Data, version: Int)
        case answer(device: DeviceIdentity, publicKey: Data, nonce: Data)
        case reveal(publicKey: Data, nonce: Data)
        case confirm(mac: Data)
        case accept(mac: Data)
        case declined(String)
    }

    /// What a pairing leaves: the other device, and the key both keep.
    public struct Result: Sendable {
        public var peer: DeviceIdentity
        public var key: SymmetricKey
    }

    /// The code both devices show: six digits from the hash of everything sent.
    static func code(transcript: Data) -> String {
        let digest = Array(SHA256.hash(data: transcript + Data("etf-pair-code".utf8)))
        let number = digest.prefix(8).reduce(UInt64(0)) { ($0 << 8) | UInt64($1) } % 1_000_000
        let digits = String(number)
        return String(repeating: "0", count: codeDigits - digits.count) + digits
    }

    static func transcript(borrower: DeviceIdentity, lender: DeviceIdentity, borrowerKey: Data, lenderKey: Data,
                           borrowerNonce: Data, lenderNonce: Data) -> Data {
        var data = Data("etf-pair-v\(version)".utf8)
        for part in [Data(borrower.id.uuidString.utf8), Data(lender.id.uuidString.utf8), borrowerKey, lenderKey, borrowerNonce, lenderNonce] {
            var length = UInt32(part.count).bigEndian
            data += withUnsafeBytes(of: &length) { Data($0) }
            data += part
        }
        return data
    }

    /// The key both keep, and the one the confirmations are made with.
    static func keys(_ shared: SharedSecret, transcript: Data) -> (pairing: SymmetricKey, confirm: SymmetricKey) {
        let salt = Data(SHA256.hash(data: transcript))
        let pairing = shared.hkdfDerivedSymmetricKey(using: SHA256.self, salt: salt, sharedInfo: Data("etf-pair-key".utf8), outputByteCount: 32)
        let confirm = shared.hkdfDerivedSymmetricKey(using: SHA256.self, salt: salt, sharedInfo: Data("etf-pair-confirm".utf8), outputByteCount: 32)
        return (pairing, confirm)
    }

    static func commitment(publicKey: Data, nonce: Data) -> Data {
        Data(SHA256.hash(data: Data("etf-pair-commit".utf8) + publicKey + nonce))
    }

    static func mac(_ key: SymmetricKey, _ label: String) -> Data {
        Data(HMAC<SHA256>.authenticationCode(for: Data(label.utf8), using: key))
    }

    static func nonce() -> Data {
        Data(SymmetricKey(size: .bits256).withUnsafeBytes { Array($0) })
    }

    // MARK: Running a pairing over a channel

    /// The borrower's side. `code` is asked once the lender has answered, with the lender's identity,
    /// and returns what the person typed, or nil if they cancelled.
    public static func pair(asBorrower me: DeviceIdentity, over channel: any RemoteChannel,
                            code: @Sendable (DeviceIdentity) async -> String?) async throws -> Result {
        let privateKey = Curve25519.KeyAgreement.PrivateKey()
        let publicKey = privateKey.publicKey.rawRepresentation
        let myNonce = nonce()
        try await RemoteCoding.send(Message.offer(device: me, commitment: commitment(publicKey: publicKey, nonce: myNonce), version: version),
                                    on: channel)

        guard case .answer(let lender, let lenderKey, let lenderNonce) = try await receive(on: channel) else {
            throw RemoteError.pairingFailed("The other device didn't answer as a pairing should.")
        }
        try await RemoteCoding.send(Message.reveal(publicKey: publicKey, nonce: myNonce), on: channel)

        let transcript = transcript(borrower: me, lender: lender, borrowerKey: publicKey, lenderKey: lenderKey,
                                    borrowerNonce: myNonce, lenderNonce: lenderNonce)
        let shared: SharedSecret
        do {
            shared = try privateKey.sharedSecretFromKeyAgreement(with: Curve25519.KeyAgreement.PublicKey(rawRepresentation: lenderKey))
        } catch {
            throw RemoteError.pairingFailed("The other device's key isn't a key.")
        }
        let keys = keys(shared, transcript: transcript)

        guard let typed = await code(lender) else {
            try? await RemoteCoding.send(Message.declined("Pairing was cancelled on \(me.name)."), on: channel)
            throw RemoteError.pairingFailed("Pairing was cancelled.")
        }
        guard typed.filter(\.isNumber) == Self.code(transcript: transcript) else {
            try? await RemoteCoding.send(Message.declined("The code typed on \(me.name) didn't match."), on: channel)
            throw RemoteError.pairingFailed("That isn't the code \(lender.name) shows. Start again to get a new one.")
        }
        try await RemoteCoding.send(Message.confirm(mac: mac(keys.confirm, "borrower")), on: channel)

        guard case .accept(let theirs) = try await receive(on: channel) else {
            throw RemoteError.pairingFailed("\(lender.name) didn't allow the pairing.")
        }
        guard theirs == mac(keys.confirm, "lender") else {
            throw RemoteError.pairingFailed("\(lender.name) doesn't have the same key. Start again.")
        }
        return Result(peer: lender, key: keys.pairing)
    }

    /// The lender's side. `allow` is asked with the borrower's identity and the code to show, and
    /// returns whether the person allowed the pairing.
    public static func pair(asLender me: DeviceIdentity, over channel: any RemoteChannel,
                            allow: @Sendable (DeviceIdentity, String) async -> Bool) async throws -> Result {
        guard case .offer(let borrower, let promised, let theirVersion) = try await receive(on: channel) else {
            throw RemoteError.pairingFailed("The other device didn't start as a pairing should.")
        }
        guard theirVersion == version else {
            try? await RemoteCoding.send(Message.declined("These devices have different versions of Edit The Future. Update both."), on: channel)
            throw RemoteError.pairingFailed("\(borrower.name) has a different version of Edit The Future. Update both.")
        }
        let privateKey = Curve25519.KeyAgreement.PrivateKey()
        let publicKey = privateKey.publicKey.rawRepresentation
        let myNonce = nonce()
        try await RemoteCoding.send(Message.answer(device: me, publicKey: publicKey, nonce: myNonce), on: channel)

        guard case .reveal(let borrowerKey, let borrowerNonce) = try await receive(on: channel) else {
            throw RemoteError.pairingFailed("The other device didn't go on as a pairing should.")
        }
        guard commitment(publicKey: borrowerKey, nonce: borrowerNonce) == promised else {
            throw RemoteError.pairingFailed("\(borrower.name) changed its key part-way through. Someone may be interfering; start again.")
        }
        let transcript = transcript(borrower: borrower, lender: me, borrowerKey: borrowerKey, lenderKey: publicKey,
                                    borrowerNonce: borrowerNonce, lenderNonce: myNonce)
        let shared: SharedSecret
        do {
            shared = try privateKey.sharedSecretFromKeyAgreement(with: Curve25519.KeyAgreement.PublicKey(rawRepresentation: borrowerKey))
        } catch {
            throw RemoteError.pairingFailed("The other device's key isn't a key.")
        }
        let keys = keys(shared, transcript: transcript)

        // Asked while the borrower's person types the code, so both happen together.
        async let allowed = allow(borrower, code(transcript: transcript))
        let confirmation = try await receive(on: channel)
        guard await allowed else {
            try? await RemoteCoding.send(Message.declined("\(me.name) didn't allow the pairing."), on: channel)
            throw RemoteError.pairingFailed("Pairing wasn't allowed.")
        }
        switch confirmation {
        case .confirm(let theirs) where theirs == mac(keys.confirm, "borrower"):
            try await RemoteCoding.send(Message.accept(mac: mac(keys.confirm, "lender")), on: channel)
            return Result(peer: borrower, key: keys.pairing)
        case .declined(let why):
            throw RemoteError.pairingFailed(why)
        default:
            throw RemoteError.pairingFailed("\(borrower.name) doesn't have the same key. Start again.")
        }
    }

    private static func receive(on channel: any RemoteChannel) async throws -> Message {
        let message = try await RemoteCoding.receive(Message.self, on: channel)
        if case .declined(let why) = message { throw RemoteError.pairingFailed(why) }
        return message
    }
}
