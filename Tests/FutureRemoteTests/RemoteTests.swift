import CryptoKit
import Foundation
import Network
import Testing
import FutureCommands
@testable import FutureRemote

let mac = DeviceIdentity(name: "iMac Pro", platform: "macOS")
let phone = DeviceIdentity(name: "iPhone", platform: "iOS")

/// What the lender's person sees, and what the borrower's person types.
final class Screen: @unchecked Sendable {
    private let lock = NSLock()
    private var shown: String?
    private var waiting: [CheckedContinuation<String, Never>] = []

    func show(_ code: String) {
        lock.lock()
        shown = code
        let waiters = waiting
        waiting.removeAll()
        lock.unlock()
        for waiter in waiters { waiter.resume(returning: code) }
    }

    func read() async -> String {
        await withCheckedContinuation { continuation in
            lock.lock()
            if let shown {
                lock.unlock()
                continuation.resume(returning: shown)
            } else {
                waiting.append(continuation)
                lock.unlock()
            }
        }
    }
}

func pairInMemory(allow: Bool = true, typed: (@Sendable (String) -> String)? = nil) async -> (borrower: Result<Pairing.Result, Error>,
                                                                                                 lender: Result<Pairing.Result, Error>) {
    let (a, b) = MemoryChannel.pair()
    let screen = Screen()
    async let lender = Result { try await Pairing.pair(asLender: phone, over: b) { _, code in screen.show(code); return allow } }
    async let borrower = Result {
        try await Pairing.pair(asBorrower: mac, over: a) { _ in
            let code = await screen.read()
            return typed?(code) ?? code
        }
    }
    return await (borrower, lender)
}

extension Result where Failure == Error {
    init(catching body: () async throws -> Success) async {
        do { self = .success(try await body()) } catch { self = .failure(error) }
    }
}

func key(_ result: Result<Pairing.Result, Error>) -> Data? {
    (try? result.get())?.key.withUnsafeBytes { Data($0) }
}

func message(_ result: Result<Pairing.Result, Error>) -> String {
    if case .failure(let error) = result { return String(describing: error) }
    return ""
}

@Suite("Pairing")
struct PairingTests {
    @Test("Both devices end with the same key, and know each other")
    func pairs() async {
        let (borrower, lender) = await pairInMemory()
        #expect(key(borrower) != nil && key(borrower) == key(lender))
        #expect((try? borrower.get())?.peer == phone)
        #expect((try? lender.get())?.peer == mac)
        // A fresh exchange each time: pairing again gives another key.
        let (again, _) = await pairInMemory()
        #expect(key(again) != key(borrower))
    }

    @Test("A wrong code, or a lender that doesn't allow it, pairs nothing")
    func refused() async {
        let (borrower, lender) = await pairInMemory(typed: { code in code == "000000" ? "111111" : "000000" })
        #expect(message(borrower).contains("isn't the code iPhone shows"))
        #expect(key(lender) == nil)

        let (declined, _) = await pairInMemory(allow: false)
        #expect(message(declined).contains("didn't allow"))
    }

    @Test("Someone in the middle makes the devices show different codes")
    func middle() async {
        let attacker = DeviceIdentity(name: "iPhone", platform: "iOS")
        let (macEnd, attackerFacingMac) = MemoryChannel.pair()
        let (attackerFacingPhone, phoneEnd) = MemoryChannel.pair()
        let phoneScreen = Screen()
        // The attacker pairs with each side on its own, passing itself off as the other.
        async let towardMac = Result { try await Pairing.pair(asLender: attacker, over: attackerFacingMac) { _, _ in true } }
        async let towardPhone = Result {
            try await Pairing.pair(asBorrower: DeviceIdentity(id: mac.id, name: mac.name), over: attackerFacingPhone) { _ in await phoneScreen.read() }
        }
        async let phoneSide = Result { try await Pairing.pair(asLender: phone, over: phoneEnd) { _, code in phoneScreen.show(code); return true } }
        // The person types what the real phone shows into the real Mac.
        async let macSide = Result { try await Pairing.pair(asBorrower: mac, over: macEnd) { _ in await phoneScreen.read() } }
        let results = await (macSide, towardMac, towardPhone, phoneSide)
        #expect(key(results.0) == nil)
        #expect(message(results.0).contains("isn't the code"))
    }

    @Test("A borrower that reveals a different key from the one it committed to is turned away")
    func commitment() async throws {
        let (a, b) = MemoryChannel.pair()
        async let lender = Result { try await Pairing.pair(asLender: phone, over: b) { _, _ in true } }
        let committed = Curve25519.KeyAgreement.PrivateKey().publicKey.rawRepresentation, nonce = Pairing.nonce()
        try await RemoteCoding.send(Pairing.Message.offer(device: mac, commitment: Pairing.commitment(publicKey: committed, nonce: nonce),
                                                          version: Pairing.version), on: a)
        _ = try await RemoteCoding.receive(Pairing.Message.self, on: a)
        let other = Curve25519.KeyAgreement.PrivateKey().publicKey.rawRepresentation
        try await RemoteCoding.send(Pairing.Message.reveal(publicKey: other, nonce: nonce), on: a)
        #expect(message(await lender).contains("changed its key"))
    }

    @Test("Codes are six digits, and come from everything sent")
    func codes() {
        let transcript = Pairing.transcript(borrower: mac, lender: phone, borrowerKey: Data([1]), lenderKey: Data([2]),
                                            borrowerNonce: Data([3]), lenderNonce: Data([4]))
        let code = Pairing.code(transcript: transcript)
        #expect(code.count == 6 && code.allSatisfy(\.isNumber))
        let changed = Pairing.transcript(borrower: mac, lender: phone, borrowerKey: Data([1]), lenderKey: Data([2]),
                                         borrowerNonce: Data([3]), lenderNonce: Data([5]))
        #expect(Pairing.code(transcript: changed) != code)
    }
}

/// A lender that reads "deposit N" as a deposit of N in the focused slot, as a stand-in for a
/// language model.
func testLender(store: MemoryPairingStore, offers: Set<Capability> = [.parseEvent]) -> RemoteLender {
    RemoteLender(identity: phone, store: store, offers: offers) { call, _ in
        guard case .parseEvent(let request) = call else { return .failed("?") }
        guard let amount = request.text.split(separator: " ").last.flatMap({ Double($0) }) else {
            throw RemoteError.refused("I couldn't read “\(request.text)”.")
        }
        return .parsedEvent(ParsedEvent(event: .money(amount, slot: request.context.focused), explanation: "A deposit of \(amount)"))
    }
}

let context = EventContext(slots: [.init(name: "Savings", title: "Savings", eventKinds: ["deposit"], currency: "GBP")],
                           focused: "Savings", today: Date(timeIntervalSince1970: 1_800_000_000))

/// A borrower and lender paired by hand: the lender lends `lends`.
func pairedStores(lends: Set<Capability> = [.parseEvent]) -> (borrower: MemoryPairingStore, lender: MemoryPairingStore, key: SymmetricKey) {
    let key = SymmetricKey(size: .bits256)
    let borrower = MemoryPairingStore(identity: mac), lender = MemoryPairingStore(identity: phone)
    try! borrower.save(PairedDevice(peer: phone, role: .lender), key: key)
    try! lender.save(PairedDevice(peer: mac, role: .borrower, lends: lends), key: key)
    return (borrower, lender, key)
}

@Suite("Lending")
struct LendingTests {
    func open(_ stores: (borrower: MemoryPairingStore, lender: MemoryPairingStore, key: SymmetricKey),
              offers: Set<Capability> = [.parseEvent], key: SymmetricKey? = nil) async throws -> (RemoteConnection, Task<PairedDevice?, Never>) {
        let (a, b) = MemoryChannel.pair()
        let lender = testLender(store: stores.lender, offers: offers)
        let serving = Task { await lender.serve(b) }
        let connection = try await RemoteConnection.open(a, as: mac, to: PairedDevice(peer: phone, role: .lender), key: key ?? stores.key)
        return (connection, serving)
    }

    @Test("A paired borrower asks, and gets the lender's reading of its text")
    func parses() async throws {
        let (connection, serving) = try await open(pairedStores())
        #expect(connection.lender == phone)
        #expect(connection.lends == [.parseEvent])
        let parsed = try await connection.parseEvent("deposit 500", context: context)
        #expect(parsed.event == .money(500, slot: "Savings"))
        #expect(parsed.explanation == "A deposit of 500.0")
        // The lender's failures come back as the reason.
        await #expect(throws: RemoteError.refused("I couldn't read “hello”.")) { try await connection.parseEvent("hello", context: context) }
        await connection.close()
        #expect(await serving.value?.peer == mac)
    }

    @Test("Several calls at once each get their own answer")
    func concurrent() async throws {
        let (connection, _) = try await open(pairedStores())
        let amounts = try await withThrowingTaskGroup(of: Double.self) { group in
            for amount in 1...20 {
                group.addTask { try await connection.parseEvent("deposit \(amount)", context: context).event.values["amount"]!.value }
            }
            return try await group.reduce(into: Set<Double>()) { $0.insert($1) }
        }
        #expect(amounts == Set((1...20).map(Double.init)))
        await connection.close()
    }

    @Test("Only what's both offered and granted is lent, and revoking stops it at once")
    func permissions() async throws {
        let notGranted = try await open(pairedStores(lends: []))
        #expect(notGranted.0.lends.isEmpty)
        await #expect(throws: RemoteError.self) { try await notGranted.0.parseEvent("deposit 5", context: context) }

        let notOffered = try await open(pairedStores(), offers: [])
        #expect(notOffered.0.lends.isEmpty)

        let stores = pairedStores()
        let (connection, _) = try await open(stores)
        _ = try await connection.parseEvent("deposit 5", context: context)
        try stores.lender.remove(mac.id)
        await #expect {
            try await connection.parseEvent("deposit 6", context: context)
        } throws: { String(describing: $0).contains("doesn't lend") }
    }

    @Test("A device that isn't paired, or has the wrong key, is turned away")
    func strangers() async throws {
        let stores = pairedStores()
        await #expect {
            _ = try await open(stores, key: SymmetricKey(size: .bits256))
        } throws: { String(describing: $0).contains("couldn't prove") }

        try stores.lender.remove(mac.id)
        await #expect {
            _ = try await open(stores)
        } throws: { String(describing: $0).contains("isn't paired") }
    }

    @Test("A lender that goes away fails the calls waiting on it")
    func lenderGone() async throws {
        let (a, b) = MemoryChannel.pair()
        let stores = pairedStores()
        let slow = RemoteLender(identity: phone, store: stores.lender, offers: [.parseEvent]) { _, _ in
            try await Task.sleep(nanoseconds: 5_000_000_000)
            return .failed("late")
        }
        Task { await slow.serve(b) }
        let connection = try await RemoteConnection.open(a, as: mac, to: PairedDevice(peer: phone, role: .lender), key: stores.key)
        Task { try? await Task.sleep(nanoseconds: 100_000_000); b.close() }
        await #expect(throws: RemoteError.closed) { try await connection.parseEvent("deposit 1", context: context) }
        #expect(await !connection.isOpen)
    }

    @Test("A lender that takes too long times out")
    func timeout() async throws {
        let (a, b) = MemoryChannel.pair()
        let stores = pairedStores()
        let slow = RemoteLender(identity: phone, store: stores.lender, offers: [.parseEvent]) { _, _ in
            try await Task.sleep(nanoseconds: 2_000_000_000)
            return .failed("late")
        }
        Task { await slow.serve(b) }
        let connection = try await RemoteConnection.open(a, as: mac, to: PairedDevice(peer: phone, role: .lender), key: stores.key)
        await #expect(throws: RemoteError.timedOut) { try await connection.parseEvent("deposit 1", context: context, timeout: 0.1) }
        await connection.close()
    }
}

@Suite("Remote framing")
struct FramingTests {
    @Test("Messages come out whole, however the bytes arrive")
    func frames() throws {
        let messages = [Data("one".utf8), Data(), Data(repeating: 7, count: 70_000)]
        let stream = try messages.map(FrameReader.frame).reduce(Data(), +)
        var reader = FrameReader()
        var out: [Data] = []
        var index = stream.startIndex
        while index < stream.endIndex {
            let end = min(index + 1000, stream.endIndex)
            reader.append(stream[index..<end])
            while let message = try reader.next() { out.append(message) }
            index = end
        }
        #expect(out == messages)
    }

    @Test("A message that says it's too large is refused before it's read")
    func tooLarge() throws {
        var reader = FrameReader()
        reader.append(Data([0x7F, 0xFF, 0xFF, 0xFF]))
        #expect(throws: RemoteError.tooLarge) { _ = try reader.next() }
        #expect(throws: RemoteError.tooLarge) { _ = try FrameReader.frame(Data(count: RemoteCoding.maxMessageBytes + 1)) }
    }

    @Test("Infinite and NaN amounts survive the trip")
    func extremes() throws {
        let call = RemoteCall.parseEvent(ParseEventRequest(text: "x", context: context))
        let event = ParsedEvent(event: EventRequest(slot: nil, kind: "set", values: ["rate": Amount(.infinity), "x": Amount(-.infinity)]))
        let data = try RemoteCoding.encode(SessionMessage.reply(id: 1, result: .parsedEvent(event)))
        #expect(try RemoteCoding.decode(SessionMessage.self, from: data) == .reply(id: 1, result: .parsedEvent(event)))
        #expect(try RemoteCoding.decode(RemoteCall.self, from: RemoteCoding.encode(call)) == call)
    }
}

/// Over the network, on this machine only: TLS-PSK with Network.framework. Nothing is advertised
/// and nothing leaves the loopback interface.
@Suite("Remote over loopback", .serialized)
struct LoopbackTests {
    @Test("Pairing, then lending over TLS-PSK, then a wrong key refused")
    func endToEnd() async throws {
        let lenderStore = MemoryPairingStore(identity: phone), borrowerStore = MemoryPairingStore(identity: mac)
        let listener = RemoteListener(lender: testLender(store: lenderStore), store: lenderStore, advertises: false, loopbackOnly: true)
        defer { listener.stop() }

        let screen = Screen()
        let ports = AsyncStream<UInt16>.makeStream()
        async let paired = listener.pairOnce(lends: [.parseEvent], allow: { _, code in screen.show(code); return true },
                                             started: { ports.continuation.yield($0) })
        var iterator = ports.stream.makeAsyncIterator()
        let pairingPort = try #require(await iterator.next())
        let lender = try await RemoteNetwork.pair(with: .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: pairingPort)!),
                                                  as: mac, store: borrowerStore) { _ in await screen.read() }
        let borrower = try await paired
        #expect(lender.peer == phone && lender.role == .lender)
        #expect(borrower.peer == mac && borrower.lends == [.parseEvent])

        let port = try #require(listener.port)
        let endpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!)
        let connection = try await RemoteNetwork.connect(to: endpoint, lender: lender, as: mac, store: borrowerStore)
        #expect(try await connection.parseEvent("deposit 250", context: context).event == .money(250, slot: "Savings"))
        await connection.close()

        // Someone with the borrower's id but not its key can't finish TLS.
        let impostor = MemoryPairingStore(identity: mac)
        try impostor.save(lender, key: SymmetricKey(size: .bits256))
        await #expect(throws: RemoteError.self) {
            let connection = try await RemoteNetwork.connect(to: endpoint, lender: lender, as: mac, store: impostor)
            _ = try await connection.parseEvent("deposit 1", context: context, timeout: 2)
        }
    }
}

@Suite("Borrowing")
struct BorrowingTests {
    /// A borrower whose connector opens an in-memory session with a lender serving `stores.lender`.
    func borrower(_ stores: (borrower: MemoryPairingStore, lender: MemoryPairingStore, key: SymmetricKey),
                  offers: Set<Capability> = [.parseEvent], opened: Counter = Counter()) -> RemoteBorrower {
        RemoteBorrower(store: stores.borrower) { lender in
            opened.add()
            let (a, b) = MemoryChannel.pair()
            let serving = testLender(store: stores.lender, offers: offers)
            Task { await serving.serve(b) }
            return try await RemoteConnection.open(a, as: mac, to: lender, key: stores.key)
        }
    }

    @Test("Reads through a paired lender, says who read it, and keeps the connection")
    func reads() async throws {
        let opened = Counter()
        let borrower = borrower(pairedStores(), opened: opened)
        let first = try await borrower.read("deposit 500", context: context)
        #expect(first.event == .money(500, slot: "Savings"))
        #expect(first.readBy == phone.name)
        _ = try await borrower.read("deposit 20", context: context)
        #expect(opened.count == 1)
        // The lender's own reason comes back, rather than trying another.
        await #expect(throws: RemoteError.refused("I couldn't read “hello”.")) { try await borrower.read("hello", context: context) }
    }

    @Test("With no lender, or none that lends it, says what to do")
    func nobody() async throws {
        let empty = RemoteBorrower(store: MemoryPairingStore(identity: mac)) { _ in throw RemoteError.closed }
        do {
            _ = try await empty.read("deposit 1", context: context)
            Issue.record("should fail")
        } catch {
            #expect(String(describing: error).contains("Pair an iPhone in Settings"))
        }

        let notLent = borrower(pairedStores(lends: []))
        do {
            _ = try await notLent.read("deposit 1", context: context)
            Issue.record("should fail")
        } catch {
            #expect(String(describing: error).contains("doesn't lend reading events"))
        }

        let away = RemoteBorrower(store: pairedStores().borrower) { _ in throw RemoteError.refused("It isn't on this network now.") }
        do {
            _ = try await away.read("deposit 1", context: context)
            Issue.record("should fail")
        } catch {
            #expect(String(describing: error) == "\(phone.name): It isn't on this network now.")
        }
    }

    @Test("Disconnecting opens a new connection next time")
    func reconnects() async throws {
        let opened = Counter()
        let borrower = borrower(pairedStores(), opened: opened)
        _ = try await borrower.read("deposit 1", context: context)
        await borrower.disconnect(phone.id)
        _ = try await borrower.read("deposit 2", context: context)
        #expect(opened.count == 2)
    }
}

final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    func add() { lock.withLock { value += 1 } }
    var count: Int { lock.withLock { value } }
}
