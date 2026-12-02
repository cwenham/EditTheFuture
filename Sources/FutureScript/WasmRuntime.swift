import Foundation
import FutureEngine
@_spi(Fuzzing) import WasmKit
import struct WasmParser.Import

/// A WebAssembly plug-in loaded into WasmKit (docs/DESIGN.md, 6.6).
///
/// The plug-in speaks version 1 of the app's plug-in ABI. It exports its `memory` and:
///
/// | Export | Signature | What it does |
/// |---|---|---|
/// | `etf_abi` | `() -> i32` | Returns 1. |
/// | `etf_buffer` | `(size: i32) -> i32` | Returns a place in its memory with room for `size` bytes, where the app writes each call's numbers. |
/// | `etf_describe` | `() -> i64` | Its declarations as UTF-8 JSON, the same as a script's (`ScriptDescription`): the place in the high 32 bits, the length in the low. |
/// | `etf_step` | `(buffer, state, inputs, events: i32) -> i32` | Runs one step. |
/// | `etf_start` | the same | Optional: adjusts the starting state. |
/// | `etf_emitted` | `() -> i64` | The events the last step sent, as JSON, placed as `etf_describe`'s. |
/// | `etf_error` | `() -> i64` | Optional: why the last call failed, as text. |
///
/// At the buffer, the app writes `state` numbers (f64), then `inputs` numbers, then 8 numbers of
/// time (index, fractional year, month, day, day of year, days since the start, dt, and the step's
/// random seed as the bits of an f64), then `events` bytes of JSON: the step's events as
/// `[{"kind": "deposit", "slot": null, "date": "2031-06-01", "values": {"amount": 500}}]`, with
/// values that aren't finite as null. The plug-in changes the state where it lies. `etf_step`
/// returns how many events it sent, or a negative number when it failed.
///
/// The only import a plug-in may have is `etf.log(place: i32, length: i32)`, which writes text to
/// the app's log for it. No WASI, files, clock or network: it gets everything it needs through its
/// calls, which keeps it reproducible.
final class WasmRuntime: ScriptRuntime {
    static let abiVersion: UInt32 = 1
    static let timeCount = 8

    private let store: Store
    private let instance: Instance
    private let memory: WasmKit.Memory
    private let fuel: WasmKit.Global
    private let limits: ScriptLimits
    private let buffer: Function
    private let stepFunction: Function
    private let startFunction: Function?
    private let emitted: Function
    private let errorFunction: Function?
    private let log: LogBox
    private let limiter: MemoryLimiter
    let descriptionJSON: String

    /// Loads a plug-in by its file name from the first library folder that has it.
    convenience init(fileName: String, libraries: [URL], limits: ScriptLimits) throws {
        guard Self.isPlainFileName(fileName) else {
            throw ScriptError("“\(fileName)” isn't a plug-in's file name. Write it like growth.wasm.")
        }
        guard let url = libraries.map({ $0.appendingPathComponent(fileName) }).first(where: {
            FileManager.default.isReadableFile(atPath: $0.path)
        }) else {
            throw ScriptError("There's no plug-in called \(fileName). Put it in the wasm folder of the app's Libraries folder.")
        }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw ScriptError("\(fileName) couldn't be read (\(error.localizedDescription)).")
        }
        try self.init(bytes: [UInt8](data), limits: limits)
    }

    init(bytes: [UInt8], limits: ScriptLimits) throws {
        self.limits = limits
        let module: Module
        do {
            let instrumented = try WasmFuel.instrument(bytes, initialFuel: Int64(clamping: limits.pluginFuel))
            module = try parseWasm(bytes: instrumented)
        } catch let failure as WasmFuel.Failure {
            throw ScriptError(failure.description)
        } catch {
            throw ScriptError("It isn't a WebAssembly module this app can read (\(error)).")
        }
        try Self.checkImports(module.imports)

        let engine = Engine(configuration: EngineConfiguration(compilationMode: .lazy))
        let store = Store(engine: engine)
        let limiter = MemoryLimiter(bytes: limits.memory)
        store.resourceLimiter = limiter
        self.limiter = limiter
        self.store = store

        let log = LogBox()
        self.log = log
        var imports = Imports()
        if module.imports.contains(where: { $0.module == "etf" && $0.name == "log" }) {
            imports.define(module: "etf", name: "log", Function(store: store, parameters: [.i32, .i32]) { caller, arguments in
                guard let memory = caller.instance?.exports[memory: "memory"],
                      case .i32(let place) = arguments[0], case .i32(let length) = arguments[1] else { return [] }
                if let text = Self.read(memory, size: limiter.current, place: place, length: min(length, 4096)) { log.append(text) }
                return []
            })
        }

        do {
            instance = try module.instantiate(store: store, imports: imports)
        } catch {
            throw ScriptError("The plug-in couldn't start (\(Self.describe(error))).")
        }
        let exports = instance.exports
        guard let memory = exports[memory: "memory"] else { throw ScriptError("The plug-in doesn't export its memory as “memory”.") }
        guard let fuel = exports[global: WasmFuel.exportName] else { throw ScriptError("The plug-in's fuel counter is missing.") }
        self.memory = memory
        self.fuel = fuel

        func function(_ name: String, _ parameters: [ValueType], _ results: [ValueType], required: Bool = true) throws -> Function? {
            guard let found = exports[function: name] else {
                if required { throw ScriptError("The plug-in doesn't export \(name), which every plug-in needs.") }
                return nil
            }
            guard found.type.parameters == parameters, found.type.results == results else {
                throw ScriptError("The plug-in's \(name) takes or returns the wrong kinds of numbers.")
            }
            return found
        }
        let abi = try function("etf_abi", [], [.i32])!
        buffer = try function("etf_buffer", [.i32], [.i32])!
        let describe = try function("etf_describe", [], [.i64])!
        stepFunction = try function("etf_step", [.i32, .i32, .i32, .i32], [.i32])!
        startFunction = try function("etf_start", [.i32, .i32, .i32, .i32], [.i32], required: false)
        emitted = try function("etf_emitted", [], [.i64])!
        errorFunction = try function("etf_error", [], [.i64], required: false)

        guard case .i32(let version) = try Self.calling(abi, [], fuel: fuel, limits: limits).first, version == Self.abiVersion else {
            throw ScriptError("The plug-in was built for another version of the app's plug-in interface. This app reads version \(Self.abiVersion).")
        }
        let packed = try Self.calling(describe, [], fuel: fuel, limits: limits)
        guard let text = Self.text(packed, in: memory, size: limiter.current) else { throw ScriptError("The plug-in's description couldn't be read.") }
        descriptionJSON = Self.markingFunctions(text, hasStart: startFunction != nil)
    }

    func start(_ state: inout [Double], inputs: [Double], time: ScriptTime) throws {
        guard let startFunction else { return }
        _ = try call(startFunction, state: &state, inputs: inputs, time: time, events: [])
    }

    func step(_ state: inout [Double], inputs: [Double], time: ScriptTime, events: [Event]) throws -> [GeneratedEvent] {
        let count = try call(stepFunction, state: &state, inputs: inputs, time: time, events: events)
        guard count > 0 else { return [] }
        let packed = try Self.calling(emitted, [], fuel: fuel, limits: limits)
        guard let json = Self.text(packed, in: memory, size: memorySize) else { throw ScriptError("The plug-in's events couldn't be read.") }
        return try ScriptEvents.decode(json)
    }

    /// Text the plug-in wrote with `etf.log`, newest last.
    var printed: String { log.text }

    // MARK: Calls

    /// Writes the numbers and events into the plug-in's buffer, runs `function`, and reads the state back.
    private func call(_ function: Function, state: inout [Double], inputs: [Double], time: ScriptTime, events: [Event]) throws -> Int {
        let eventBytes = events.isEmpty ? [] : Array(PluginEvents.json(events).utf8)
        var numbers = state + inputs + time.numbers
        numbers.append(Double(bitPattern: time.seed))
        let byteCount = numbers.count * 8 + eventBytes.count
        guard byteCount < Int(Int32.max) else { throw ScriptError("The step's numbers are too large for a plug-in.") }

        guard case .i32(let place) = try Self.calling(buffer, [.i32(UInt32(byteCount))], fuel: fuel, limits: limits).first,
              fits(place: place, count: byteCount) else {
            throw ScriptError("The plug-in's etf_buffer gave a place outside its memory.")
        }
        memory.withUnsafeMutableBufferPointer(offset: UInt(place), count: byteCount) { raw in
            for (index, number) in numbers.enumerated() {
                raw.storeBytes(of: number.bitPattern.littleEndian, toByteOffset: index * 8, as: UInt64.self)
            }
            if !eventBytes.isEmpty {
                raw.baseAddress!.advanced(by: numbers.count * 8).copyMemory(from: eventBytes, byteCount: eventBytes.count)
            }
        }

        let arguments: [Value] = [.i32(place), .i32(UInt32(state.count)), .i32(UInt32(inputs.count)), .i32(UInt32(eventBytes.count))]
        guard case .i32(let raw) = try Self.calling(function, arguments, fuel: fuel, limits: limits).first else {
            throw ScriptError("The plug-in returned something other than a number.")
        }
        let result = Int32(bitPattern: raw)
        if result < 0 { throw failure(code: result) }

        // The memory may have grown, and moved, during the call, but the place stays the same.
        guard fits(place: place, count: state.count * 8) else { throw ScriptError("The plug-in's memory shrank.") }
        memory.withUnsafeMutableBufferPointer(offset: UInt(place), count: state.count * 8) { raw in
            for index in state.indices {
                state[index] = Double(bitPattern: UInt64(littleEndian: raw.load(fromByteOffset: index * 8, as: UInt64.self)))
            }
        }
        return Int(result)
    }

    private func failure(code: Int32) -> ScriptError {
        if let errorFunction, let packed = try? Self.calling(errorFunction, [], fuel: fuel, limits: limits),
           let text = Self.text(packed, in: memory, size: memorySize), !text.isEmpty {
            return ScriptError(text)
        }
        return ScriptError("The plug-in failed (code \(code)).")
    }

    private func fits(place: UInt32, count: Int) -> Bool {
        Int(place) + count <= memorySize
    }

    /// The memory's size in bytes, as the limiter last allowed it: a plug-in has one memory, and
    /// every allocation and growth asks the limiter first. (`memory.data` would copy it all.)
    private var memorySize: Int { limiter.current }

    /// Fills the fuel, calls, and turns traps into errors that say what happened.
    private static func calling(_ function: Function, _ arguments: [Value], fuel: WasmKit.Global, limits: ScriptLimits) throws -> [Value] {
        do {
            try fuel.assign(.i64(UInt64(bitPattern: Int64(clamping: limits.pluginFuel))))
            return try function.invoke(arguments)
        } catch let error as ScriptError {
            throw error
        } catch {
            if case .i64(0) = fuel.value {
                throw ScriptError("The plug-in took too long: more than \(limits.pluginFuel.formatted()) loop turns and calls in one step.")
            }
            throw ScriptError("The plug-in stopped: \(describe(error)).")
        }
    }

    // MARK: Helpers

    private static func checkImports(_ imports: [Import]) throws {
        for item in imports {
            if item.module == "etf" && item.name == "log" {
                guard case .function = item.descriptor else { throw ScriptError("The plug-in's etf.log import must be a function.") }
                continue
            }
            if item.module.hasPrefix("wasi") {
                throw ScriptError("The plug-in was built for WASI (it asks for \(item.module).\(item.name)). "
                                  + "Plug-ins get no files, clock or network: build it for wasm32-unknown-unknown.")
            }
            throw ScriptError("The plug-in asks for \(item.module).\(item.name), which plug-ins can't have. The only import is etf.log.")
        }
    }

    /// Text at a place and length packed into an i64 (the place in the high 32 bits).
    private static func text(_ values: [Value], in memory: WasmKit.Memory, size: Int) -> String? {
        guard case .i64(let packed) = values.first else { return nil }
        return read(memory, size: size, place: UInt32(truncatingIfNeeded: packed >> 32), length: UInt32(truncatingIfNeeded: packed))
    }

    private static func read(_ memory: WasmKit.Memory, size: Int, place: UInt32, length: UInt32) -> String? {
        guard Int(place) + Int(length) <= size else { return nil }
        return memory.withUnsafeMutableBufferPointer(offset: UInt(place), count: Int(length)) { raw in
            String(decoding: raw, as: UTF8.self)
        }
    }

    /// The plug-in's exports say whether it has a start, whatever its JSON says.
    private static func markingFunctions(_ json: String, hasStart: Bool) -> String {
        guard var object = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] else { return json }
        object["hasStep"] = true
        object["hasStart"] = hasStart
        for key in ["params", "vars", "inputs", "emits", "handlers"] where object[key] == nil { object[key] = [Any]() }
        guard let data = try? JSONSerialization.data(withJSONObject: object) else { return json }
        return String(decoding: data, as: UTF8.self)
    }

    static func describe(_ error: Error) -> String {
        let text = String(describing: error)
        return text.isEmpty ? "unknown error" : text
    }

    static func isPlainFileName(_ name: String) -> Bool {
        name.hasSuffix(".wasm") && !name.hasPrefix(".") && !name.contains("/") && !name.contains("\\") && name.count > 5
    }

    /// Allows memory up to the script limit, and remembers the size it allowed. Only used while its
    /// program's lock is held.
    private final class MemoryLimiter: ResourceLimiter, @unchecked Sendable {
        let bytes: Int
        private(set) var current = 0
        init(bytes: Int) { self.bytes = bytes }
        func limitMemoryGrowth(to desired: Int) throws -> Bool {
            guard desired <= bytes else { return false }
            current = max(current, desired)
            return true
        }
        func limitTableGrowth(to desired: Int) throws -> Bool { desired <= 100_000 }
    }

    /// What the plug-in logged, kept short. Only touched while its program's lock is held.
    private final class LogBox: @unchecked Sendable {
        private(set) var text = ""
        func append(_ line: String) {
            text += line.hasSuffix("\n") ? line : line + "\n"
            if text.utf8.count > 65_536 { text = String(text.suffix(32_768)) }
        }
    }
}

/// Events as a plug-in reads them.
enum PluginEvents {
    private struct Sent: Encodable {
        var kind: String
        var slot: String?
        var date: String
        var values: [String: Double?]

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(kind, forKey: .kind)
            try container.encode(slot, forKey: .slot)
            try container.encode(date, forKey: .date)
            try container.encode(values, forKey: .values)
        }

        enum CodingKeys: String, CodingKey { case kind, slot, date, values }
    }

    static func json(_ events: [Event]) -> String {
        let sent = events.map { event in
            Sent(kind: event.kind, slot: event.originSlot, date: ScriptEvents.dateText(event.time),
                 values: event.values.mapValues { $0.isFinite ? $0 : nil })
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return (try? encoder.encode(sent)).map { String(decoding: $0, as: UTF8.self) } ?? "[]"
    }
}
