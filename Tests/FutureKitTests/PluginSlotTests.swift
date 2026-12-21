import Foundation
import Testing
import FutureTestSupport
import FutureDocument
import FutureEngine
import FutureScript
@testable import FutureKit

/// WebAssembly plug-ins in slots (docs/DESIGN.md, 6.6): scenario.md, the picker's templates, and
/// what a slot says when its plug-in can't be found. Running plug-ins is tested in FutureScriptTests.
@MainActor
@Suite("Plug-in slots")
struct PluginSlotTests {
    let now = utc(2026, 10, 25)

    static let example = """
        # Plug-ins [start: 2026-01-01]

        ## 1. Growth [Logistic growth, plugin: growth-\(UUID().uuidString).wasm, shows: population]

        ### Values
        - rate: 0.4

        """

    @Test("A plug-in slot names its file, has no formula, and keeps its name and values in scenario.md")
    func file() throws {
        let definition = ScenarioDefinition(file: try ScenarioFormat.parse(Self.example).file)
        let spec = try #require(definition.slots.first)
        guard case .plugin(let file) = spec.kind else { Issue.record("Not a plug-in: \(spec.kind)"); return }
        #expect(file.hasPrefix("growth-") && file.hasSuffix(".wasm"))
        #expect(spec.kind.title == "Plug-in")
        #expect(spec.formula.isEmpty)
        #expect(spec.problem == nil)

        let store = try ScenarioStore(definition: definition, now: now)
        #expect(store.slots[0].isPlugin && !store.slots[0].hasText)
        let saved = store.scenarioFile().slots[0]
        #expect(saved.plugin == file)
        #expect(saved.module == nil && saved.source.isEmpty)
        #expect(saved.values == ["rate": 0.4])
        #expect(ScenarioFormat.text(for: store.scenarioFile()).contains("## 1. Growth [Logistic growth, plugin: \(file), shows: population]\n"))
    }

    @Test("A plug-in that isn't in the library pauses its slot and says where to put it")
    func missing() async throws {
        let store = try ScenarioStore(definition: ScenarioDefinition(file: try ScenarioFormat.parse(Self.example).file), now: now)
        await store.waitUntilIdle()
        #expect(store.slots[0].isPaused)
        #expect(store.slots[0].pausedReason?.contains("no plug-in called growth-") == true)
        #expect(store.slots[0].pausedReason?.contains("wasm folder") == true)
    }

    @Test("A plug-in setting that isn't a .wasm file name is a problem in the file")
    func badName() throws {
        let text = "# T [start: 2026-01-01]\n\n## 1. Growth [plugin: ../growth.dll]\n"
        let definition = ScenarioDefinition(file: try ScenarioFormat.parse(text).file)
        #expect(definition.slots[0].problem?.contains("isn't a plug-in") == true)
    }

    @Test("The picker lists a plug-in as it describes itself, under Plug-ins")
    func template() throws {
        let description = #"{"name": "Logistic growth", "summary": "Levels off", "every": "1 month", "#
            + #""params": [{"name": "rate", "value": 0.3, "as": "percent"}], "vars": [{"name": "population", "value": 1, "isInit": true}, "#
            + #"{"name": "share", "value": 0, "as": "percent"}], "shows": "share"}"#
        let model = ScriptModel(program: try ScriptProgram(plugin: try PluginFixture.bytes(description: description), name: "my-growth.wasm"))
        let template = ModelTemplate(plugin: "my-growth.wasm", model: model)
        #expect(template.id == "plugin:my-growth.wasm")
        #expect(template.name == "Logistic growth")
        #expect(template.summary == "Levels off")
        #expect(template.category == .plugins)
        #expect(template.kind == .plugin("my-growth.wasm"))
        #expect(template.slotName == "MyGrowth")
        #expect(template.variable == "share")
        #expect(template.format == .percent)

        // Without a name, summary or shows: the file's name and the first output.
        let plain = ModelTemplate(plugin: "plain.wasm", model: ScriptModel(program: try ScriptProgram(
            plugin: try PluginFixture.bytes(description: #"{"every": "1 month", "vars": [{"name": "x", "value": 1}]}"#), name: "plain.wasm")))
        #expect(plain.name == "plain" && plain.slotName == "Plain" && plain.variable == "x")
        #expect(plain.summary == "WebAssembly plug-in plain.wasm")
    }
}

/// The smallest plug-in: a description, and a step that does nothing. Hand-assembled, as FutureKit's
/// tests don't link WAT.
enum PluginFixture {
    static func bytes(description: String) throws -> [UInt8] {
        let json = Array(description.utf8)
        func leb(_ value: Int) -> [UInt8] {
            var value = value, out: [UInt8] = []
            repeat { var byte = UInt8(value & 0x7F); value >>= 7; if value != 0 { byte |= 0x80 }; out.append(byte) } while value != 0
            return out
        }
        func section(_ id: UInt8, _ body: [UInt8]) -> [UInt8] { [id] + leb(body.count) + body }
        func name(_ text: String) -> [UInt8] { leb(text.utf8.count) + Array(text.utf8) }
        func sleb(_ value: Int64) -> [UInt8] {
            var value = value, out: [UInt8] = []
            while true {
                let byte = UInt8(value & 0x7F); value >>= 7
                let done = (value == 0 && byte & 0x40 == 0) || (value == -1 && byte & 0x40 != 0)
                out.append(done ? byte : byte | 0x80)
                if done { return out }
            }
        }
        // Types: 0 () -> i32, 1 (i32) -> i32, 2 () -> i64, 3 (i32 i32 i32 i32) -> i32
        let types = section(1, [4, 0x60, 0, 1, 0x7F, 0x60, 1, 0x7F, 1, 0x7F, 0x60, 0, 1, 0x7E, 0x60, 4, 0x7F, 0x7F, 0x7F, 0x7F, 1, 0x7F])
        // Functions: abi, buffer, describe, emitted, step
        let functions = section(3, [5, 0, 1, 2, 2, 3])
        let memory = section(5, [1, 0, 1])
        var exports: [UInt8] = [6]
        exports += name("memory") + [2, 0]
        for (index, export) in ["etf_abi", "etf_buffer", "etf_describe", "etf_emitted", "etf_step"].enumerated() {
            exports += name(export) + [0, UInt8(index)]
        }
        func body(_ code: [UInt8]) -> [UInt8] { let inner = [0] + code + [0x0B]; return leb(inner.count) + inner }
        let packed = (Int64(1024) << 32) | Int64(json.count)
        var code: [UInt8] = [5]
        code += body([0x41, 1])                         // etf_abi: 1
        code += body([0x41] + sleb(4096))               // etf_buffer: 4096
        code += body([0x42] + sleb(packed))             // etf_describe
        code += body([0x42, 0])                         // etf_emitted: nothing
        code += body([0x41, 0])                         // etf_step: 0 events
        let data = section(11, [1, 0, 0x41] + sleb(1024) + [0x0B] + leb(json.count) + json)
        var module: [UInt8] = [0x00, 0x61, 0x73, 0x6D, 1, 0, 0, 0]
        module += types
        module += functions
        module += memory
        module += section(7, exports)
        module += section(10, code)
        module += data
        return module
    }
}
