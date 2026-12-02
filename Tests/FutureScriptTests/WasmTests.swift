import Foundation
import Testing
import FutureEngine
import WAT
import WasmKit
@testable import FutureScript

/// Text for a WAT data string: the bytes of `text`, with quotes and backslashes escaped.
private func watString(_ text: String) -> String {
    text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
}

/// `(i64.const place << 32 | length)` for text at `place`.
private func packed(_ place: Int, _ text: String) -> String {
    "(i64.const \((Int64(place) << 32) | Int64(text.utf8.count)))"
}

/// A plug-in with the ABI's exports around a step and describe of its own.
private func plugin(describe: String, step: String, extra: String = "", imports: String = "",
                    abi: Int = 1, memory: String = "1", emitted: String = "[]") -> String {
    """
    (module
      \(imports)
      (memory (export "memory") \(memory))
      (data (i32.const 0) "\(watString(describe))")
      (data (i32.const 2048) "\(watString(emitted))")
      (func (export "etf_abi") (result i32) (i32.const \(abi)))
      (func (export "etf_buffer") (param i32) (result i32) (i32.const 4096))
      (func (export "etf_describe") (result i64) \(packed(0, describe)))
      (func (export "etf_emitted") (result i64) \(packed(2048, emitted)))
      (func (export "etf_step") (param $b i32) (param $ns i32) (param $ni i32) (param $ne i32) (result i32)
        \(step))
      \(extra)
    )
    """
}

/// The savings script (ScriptTests) as a plug-in. Its state at the buffer is rate, deposit, balance,
/// interest. Any bonus adds 500, and the events' JSON goes to the log.
private let savingsDescription = """
    {"every": "1 month", "params": [{"name": "rate", "value": 0.06, "label": "Interest rate", "min": 0, "max": 0.15, "by": 0.001},
     {"name": "deposit", "value": 200, "as": "currency"}],
     "vars": [{"name": "balance", "value": 1000, "isInit": true, "label": "Balance", "as": "currency"}, {"name": "interest", "value": 0}],
     "emits": ["Rich"], "handlers": ["bonus"]}
    """

private let savingsStep = """
    (local $interest f64)
    (local.set $interest (f64.div (f64.mul (f64.load offset=16 (local.get $b)) (f64.load (local.get $b))) (f64.const 12)))
    (f64.store offset=24 (local.get $b) (local.get $interest))
    (f64.store offset=16 (local.get $b)
      (f64.add (f64.add (f64.load offset=16 (local.get $b)) (local.get $interest)) (f64.load offset=8 (local.get $b))))
    (if (i32.gt_u (local.get $ne) (i32.const 0))
      (then
        (call $log (i32.add (local.get $b) (i32.mul (i32.add (i32.add (local.get $ns) (local.get $ni)) (i32.const 8)) (i32.const 8)))
                   (local.get $ne))
        (f64.store offset=16 (local.get $b) (f64.add (f64.load offset=16 (local.get $b)) (f64.const 500)))))
    (if (result i32) (f64.gt (f64.load offset=16 (local.get $b)) (f64.const 3000))
      (then (i32.const 1)) (else (i32.const 0)))
    """

private let logImport = #"(import "etf" "log" (func $log (param i32 i32)))"#

private func savingsPlugin() throws -> [UInt8] {
    try wat2wasm(plugin(describe: savingsDescription, step: savingsStep, imports: logImport,
                        emitted: #"[{"kind": "Rich", "values": {"by": 1}}]"#))
}

private let tinyDescription = #"{"every": "1 month", "vars": [{"name": "level", "value": 0, "isInit": true}]}"#

private func tinyPlugin(step: String = "(i32.const 0)", extra: String = "", imports: String = "", abi: Int = 1,
                        memory: String = "1") throws -> [UInt8] {
    try wat2wasm(plugin(describe: tinyDescription, step: step, extra: extra, imports: imports, abi: abi, memory: memory))
}

private func loadError(_ bytes: [UInt8], limits: ScriptLimits = ScriptLimits()) -> String? {
    do {
        _ = try ScriptProgram(plugin: bytes, name: "test.wasm", limits: limits)
        return nil
    } catch let error as ScriptError {
        return error.message
    } catch {
        return "\(error)"
    }
}

@Suite("WebAssembly plug-ins")
struct WasmTests {
    let start = utc(2026, 1, 1)

    @Test("A plug-in compounds like the savings script, with set events and its own events")
    func savingsMatchesArithmetic() throws {
        let program = try ScriptProgram(plugin: try savingsPlugin(), name: "savings.wasm")
        let model = ScriptModel(program: program, name: "Savings")
        let scenario = Scenario(start: start)
        let id = try scenario.addSlot("Savings", model: model)
        scenario.add(Event(time: utc(2026, 3, 15), kind: "bonus", values: ["amount": 500]), to: id)
        scenario.add(Event.set(["rate": 0.03], at: utc(2026, 6, 15)), to: id)
        try scenario.validate()

        var expected = [1000.0]
        var balance = 1000.0, rate = 0.06
        for index in 1...12 {
            if index == 6 { rate = 0.03 }
            balance = balance + balance * rate / 12 + 200
            if index == 3 { balance += 500 }
            expected.append(balance)
        }
        let balances = try series(scenario, id, "balance", through: utc(2027, 1, 1))
        #expect(balances.count == expected.count)
        for (got, want) in zip(balances, expected) { #expect(abs(got - want) < 1e-9) }
        let rates = try series(scenario, id, "rate", through: utc(2027, 1, 1))
        #expect(rates[5] == 0.06 && rates[6] == 0.03)

        // Its event's JSON reached it: only the bonus, since `set` changes parameters in the app.
        let log = (program.runtimeForTests as? WasmRuntime)?.printed ?? ""
        #expect(log.contains(#""kind":"bonus""#))
        #expect(log.contains(#""amount":500"#))
        #expect(log.contains(#""date":"2026-03-15""#))
        #expect(!log.contains("rate"))
    }

    @Test("Its description becomes the slot's parameters, starting values, events and ranges")
    func description() throws {
        let model = ScriptModel(program: try ScriptProgram(plugin: try savingsPlugin(), name: "savings.wasm"), name: "Savings",
                                values: ["deposit": 300])
        #expect(model.language == .wasm)
        #expect(model.source == "savings.wasm")
        #expect(model.parameterNames == ["rate", "deposit"])
        #expect(model.startingValueNames == ["balance"])
        #expect(model.handledEventKinds == ["bonus"])
        #expect(model.descriptor.emits == ["Rich"])
        #expect(model.declaredDefaults == ["rate": 0.06, "deposit": 200, "balance": 1000])
        #expect(model.startingValues["deposit"] == 300)
        let rate = model.descriptor.variables.first { $0.name == "rate" }
        #expect(rate?.label == "Interest rate" && rate?.maximum == 0.15 && rate?.increment == 0.001)
        #expect(!model.descriptor.capabilities.contains(.stochastic))
        // Refit builds the same model with other values, from the program already loaded.
        let changed = try model.replacingValues(["rate": 0.1])
        #expect(changed.startingValues["rate"] == 0.1 && changed.startingValues["deposit"] == 300)
    }

    @Test("Events it sends come back as the slot's generated events")
    func emits() throws {
        let runtime = try WasmRuntime(bytes: try savingsPlugin(), limits: ScriptLimits())
        var state = [0.0, 0, 2000, 0]
        #expect(try runtime.step(&state, inputs: [], time: time(1), events: []).isEmpty)
        state[2] = 5000
        let sent = try runtime.step(&state, inputs: [], time: time(2), events: [])
        #expect(sent == [GeneratedEvent(kind: "Rich", values: ["by": 1])])
    }

    @Test("Huge, infinite and NaN values pass through exactly")
    func extremeValues() throws {
        let runtime = try WasmRuntime(bytes: try savingsPlugin(), limits: ScriptLimits())
        var state = [0.0, .infinity, 1e308, 0]
        _ = try runtime.step(&state, inputs: [], time: time(1), events: [])
        #expect(state[2] == .infinity)
        state = [.nan, 0, 1, 0]
        _ = try runtime.step(&state, inputs: [], time: time(1), events: [])
        #expect(state[2].isNaN && state[3].isNaN)
    }

    @Test("The step's time and seed reach it as numbers")
    func timeAndSeed() throws {
        // Copies time's year and the seed's bits into its state: time starts after the 2 state numbers.
        let step = """
            (f64.store (local.get $b) (f64.load offset=24 (local.get $b)))
            (f64.store offset=8 (local.get $b) (f64.load offset=72 (local.get $b)))
            (i32.const 0)
            """
        let description = #"{"every": "1 month", "vars": [{"name": "year", "value": 0}, {"name": "seed", "value": 0}]}"#
        let runtime = try WasmRuntime(bytes: try wat2wasm(plugin(describe: description, step: step)), limits: ScriptLimits())
        var state = [0.0, 0]
        let when = ScriptTime(numbers: [3, 2031.5, 7, 1, 182, 2000, 1], date: "2031-07-01", seed: 0xDEAD_BEEF_F00D, index: 3)
        _ = try runtime.step(&state, inputs: [], time: when, events: [])
        #expect(state[0] == 2031.5)
        #expect(state[1].bitPattern == 0xDEAD_BEEF_F00D)
    }

    @Test("An optional start adjusts the starting state")
    func startFunction() throws {
        let startExport = #"(func (export "etf_start") (param $b i32) (param i32 i32 i32) (result i32) (f64.store (local.get $b) (f64.const 42)) (i32.const 0))"#
        let model = ScriptModel(program: try ScriptProgram(plugin: try tinyPlugin(extra: startExport), name: "tiny.wasm"), name: "Tiny")
        let scenario = Scenario(start: start)
        let id = try scenario.addSlot("Tiny", model: model)
        #expect(try series(scenario, id, "level", through: utc(2026, 2, 1)).first == 42)
    }

    @Test("The example plug-in in Examples/plugins loads, grows towards its capacity and sends Crowded once")
    func example() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Examples/plugins/growth.wat")
        let program = try ScriptProgram(plugin: try wat2wasm(String(contentsOf: url, encoding: .utf8)), name: "growth.wasm")
        #expect(program.pluginInfo.name == "Logistic growth (plug-in)")
        #expect(program.pluginInfo.slotName == "Growth" && program.pluginInfo.shows == "population")
        let model = ScriptModel(program: program, name: "Growth")
        #expect(model.handledEventKinds == ["cull"])
        #expect(model.descriptor.variables.filter(\.fittable).map(\.name) == ["rate", "capacity"])

        let scenario = Scenario(start: start)
        let id = try scenario.addSlot("Growth", model: model)
        scenario.add(Event(time: utc(2030, 6, 15), kind: "cull", values: ["share": 0.1]), to: id)
        let population = try series(scenario, id, "population", through: utc(2080, 1, 1))
        #expect(population.first == 100)
        #expect(abs(population.last! - 10_000) < 50)
        #expect(zip(population, population.dropFirst()).filter { $1 < $0 }.count == 1)
        let crowded = try scenario.generatedEvents(in: id, through: utc(2080, 1, 1)).filter { $0.kind == "Crowded" }
        #expect(crowded.count == 1)
    }

    // MARK: Guard rails

    @Test("A plug-in that loops forever runs out of fuel")
    func endlessLoop() throws {
        let runtime = try WasmRuntime(bytes: try tinyPlugin(step: "(loop $l (br $l)) (i32.const 0)"), limits: ScriptLimits(pluginFuel: 100_000))
        var state = [0.0]
        #expect {
            _ = try runtime.step(&state, inputs: [], time: time(1), events: [])
        } throws: { ($0 as? ScriptError)?.message.contains("took too long") == true }
        // The fuel fills again for the next call.
        #expect(throws: ScriptError.self) { _ = try runtime.step(&state, inputs: [], time: time(2), events: []) }
    }

    @Test("Calls count too, so recursion without loops runs out")
    func endlessCalls() throws {
        // Two calls each, 2^n calls in all: too many, but never deeper than the stack allows.
        let extra = """
            (func $fan (param $n i32)
              (if (i32.gt_u (local.get $n) (i32.const 0))
                (then (call $fan (i32.sub (local.get $n) (i32.const 1))) (call $fan (i32.sub (local.get $n) (i32.const 1))))))
            """
        let runtime = try WasmRuntime(bytes: try tinyPlugin(step: "(call $fan (i32.const 60)) (i32.const 0)", extra: extra),
                                      limits: ScriptLimits(pluginFuel: 100_000))
        var state = [0.0]
        #expect {
            _ = try runtime.step(&state, inputs: [], time: time(1), events: [])
        } throws: { ($0 as? ScriptError)?.message.contains("took too long") == true }
    }

    @Test("A loop within its fuel runs to the end, the same on every machine")
    func loopWithinFuel() throws {
        // Adds 1 to level 1,000 times.
        let step = """
            (local $i i32)
            (loop $l
              (f64.store (local.get $b) (f64.add (f64.load (local.get $b)) (f64.const 1)))
              (local.set $i (i32.add (local.get $i) (i32.const 1)))
              (br_if $l (i32.lt_u (local.get $i) (i32.const 1000))))
            (i32.const 0)
            """
        var state = [0.0]
        let enough = try WasmRuntime(bytes: try tinyPlugin(step: step), limits: ScriptLimits(pluginFuel: 1_002))
        _ = try enough.step(&state, inputs: [], time: time(1), events: [])
        #expect(state == [1000])
        let tooLittle = try WasmRuntime(bytes: try tinyPlugin(step: step), limits: ScriptLimits(pluginFuel: 1_000))
        #expect(throws: ScriptError.self) { _ = try tooLittle.step(&state, inputs: [], time: time(1), events: []) }
    }

    @Test("A start function that never ends is stopped while loading")
    func endlessStartSection() throws {
        let extra = "(func $forever (loop $l (br $l))) (start $forever)"
        #expect(loadError(try tinyPlugin(extra: extra), limits: ScriptLimits(pluginFuel: 1_000))?.contains("couldn't start") == true)
    }

    @Test("Memory is capped")
    func memoryCap() throws {
        let limits = ScriptLimits(memory: 4 << 20)
        #expect(loadError(try tinyPlugin(memory: "100"), limits: limits)?.contains("couldn't start") == true)
        // Growing past the cap fails as WebAssembly says it should: memory.grow gives -1.
        let step = "(f64.store (local.get $b) (f64.convert_i32_s (memory.grow (i32.const 100)))) (i32.const 0)"
        let runtime = try WasmRuntime(bytes: try tinyPlugin(step: step), limits: limits)
        var state = [0.0]
        _ = try runtime.step(&state, inputs: [], time: time(1), events: [])
        #expect(state == [-1])
    }

    @Test("Traps and failures say what happened")
    func failures() throws {
        var state = [0.0]
        let trap = try WasmRuntime(bytes: try tinyPlugin(step: "(unreachable)"), limits: ScriptLimits())
        #expect {
            _ = try trap.step(&state, inputs: [], time: time(1), events: [])
        } throws: { ($0 as? ScriptError)?.message.hasPrefix("The plug-in stopped") == true }

        let failing = try WasmRuntime(bytes: try tinyPlugin(step: "(i32.const -3)"), limits: ScriptLimits())
        #expect(throws: ScriptError("The plug-in failed (code -3).")) {
            _ = try failing.step(&state, inputs: [], time: time(1), events: [])
        }

        let error = #"(data (i32.const 3000) "Rate can't be negative") (func (export "etf_error") (result i64) "#
            + packed(3000, "Rate can't be negative") + ")"
        let explained = try WasmRuntime(bytes: try tinyPlugin(step: "(i32.const -1)", extra: error), limits: ScriptLimits())
        #expect(throws: ScriptError("Rate can't be negative")) {
            _ = try explained.step(&state, inputs: [], time: time(1), events: [])
        }

        let outside = try wat2wasm(plugin(describe: tinyDescription, step: "(i32.const 0)").replacingOccurrences(
            of: "(i32.const 4096))", with: "(i32.const 65530))"))
        let badBuffer = try WasmRuntime(bytes: outside, limits: ScriptLimits())
        #expect {
            _ = try badBuffer.step(&state, inputs: [], time: time(1), events: [])
        } throws: { ($0 as? ScriptError)?.message.contains("outside its memory") == true }
    }

    @Test("Only etf.log may be imported: no WASI, files, clock or network")
    func imports() throws {
        let wasi = #"(import "wasi_snapshot_preview1" "fd_write" (func (param i32 i32 i32 i32) (result i32)))"#
        #expect(loadError(try tinyPlugin(imports: wasi))?.contains("built for WASI") == true)
        let other = #"(import "env" "now" (func (result f64)))"#
        #expect(loadError(try tinyPlugin(imports: other))?.contains("env.now") == true)
        #expect(loadError(try tinyPlugin(imports: logImport)) == nil)
    }

    @Test("A plug-in for another version of the interface, or missing exports, is turned away")
    func interface() throws {
        #expect(loadError(try tinyPlugin(abi: 2))?.contains("another version") == true)
        let noStep = try wat2wasm(#"(module (memory (export "memory") 1) (func (export "etf_abi") (result i32) (i32.const 1)))"#)
        #expect(loadError(noStep)?.contains("doesn't export") == true)
        #expect(loadError([0, 1, 2, 3])?.contains("isn't a WebAssembly module") == true)
        let badDescription = try wat2wasm(plugin(describe: #"{"vars": []}"#, step: "(i32.const 0)"))
        #expect(loadError(badDescription)?.contains("how often") == true)
    }

    @Test("Plug-ins load by file name from the wasm library folder, and only by a plain name")
    func libraryFiles() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("etf-wasm-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data(try savingsPlugin()).write(to: folder.appendingPathComponent("savings.wasm"))

        let runtime = try WasmRuntime(fileName: "savings.wasm", libraries: [folder], limits: ScriptLimits())
        #expect(runtime.descriptionJSON.contains("Interest rate"))
        for name in ["../savings.wasm", "sub/savings.wasm", ".wasm", "savings.lua"] {
            #expect(throws: ScriptError.self) { _ = try WasmRuntime(fileName: name, libraries: [folder], limits: ScriptLimits()) }
        }
        #expect {
            _ = try WasmRuntime(fileName: "missing.wasm", libraries: [folder], limits: ScriptLimits())
        } throws: { ($0 as? ScriptError)?.message.contains("no plug-in called missing.wasm") == true }
    }

    @Test("Many threads can share one plug-in")
    func threads() async throws {
        let program = try ScriptProgram(plugin: try savingsPlugin(), name: "savings.wasm")
        let results = await withTaskGroup(of: Double.self) { group in
            for _ in 0..<8 {
                group.addTask {
                    let scenario = Scenario(start: utc(2026, 1, 1))
                    guard let id = try? scenario.addSlot("Savings", model: ScriptModel(program: program, name: "Savings")),
                          let balances = try? series(scenario, id, "balance", through: utc(2036, 1, 1)) else { return .nan }
                    return balances.last ?? .nan
                }
            }
            return await group.reduce(into: [Double]()) { $0.append($1) }
        }
        #expect(results.count == 8)
        #expect(Set(results).count == 1 && results[0].isFinite)
    }
}

@Suite("WebAssembly fuel")
struct WasmFuelTests {
    @Test("The counter is added whether or not the module has globals and exports of its own")
    func sections() throws {
        for text in ["(module)", "(module (global $g (mut i32) (i32.const 5)) (export \"g\" (global $g)))",
                     "(module (func (export \"f\") (result i32) (i32.const 1)))"] {
            let instrumented = try WasmFuel.instrument(try wat2wasm(text), initialFuel: 7)
            let module = try parseWasm(bytes: instrumented)
            #expect(module.exports.contains { $0.name == WasmFuel.exportName })
        }
    }

    @Test("Numbers are written in LEB128")
    func leb() {
        #expect(WasmFuel.leb(0) == [0])
        #expect(WasmFuel.leb(624_485) == [0xE5, 0x8E, 0x26])
        #expect(WasmFuel.sleb(-1) == [0x7F])
        #expect(WasmFuel.sleb(-123_456) == [0xC0, 0xBB, 0x78])
        #expect(WasmFuel.sleb(63) == [0x3F] && WasmFuel.sleb(64) == [0xC0, 0x00])
    }

    @Test("A module that already uses the counter's name is turned away")
    func reservedName() throws {
        let text = "(module (global $g i64 (i64.const 0)) (export \"etf_fuel\" (global $g)))"
        #expect(throws: WasmFuel.Failure.self) { _ = try WasmFuel.instrument(try wat2wasm(text), initialFuel: 1) }
    }
}
