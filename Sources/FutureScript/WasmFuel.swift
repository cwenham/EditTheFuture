import Foundation
import WasmParser

/// Adds a fuel counter to a WebAssembly module, so a plug-in that loops forever is stopped rather
/// than holding up the engine (docs/DESIGN.md, 6.6). WasmKit 0.2 can't interrupt a call, so the
/// module counts for itself.
///
/// A new mutable `i64` global, exported as `etf_fuel`, starts at the fuel for loading. At the start
/// of every function and every loop, the module takes one from it, and traps when it reaches zero.
/// The host sets it before each call and, after a trap, reads it to tell running out of fuel from
/// any other trap. Counting loop turns and calls rather than time keeps a plug-in reproducible: it
/// runs out at the same place on every machine.
///
/// The check is stack-neutral, so it's valid anywhere an instruction is, and indices of existing
/// globals, functions and exports don't change: the new global comes after all others.
enum WasmFuel {
    static let exportName = "etf_fuel"

    struct Failure: Error, CustomStringConvertible {
        var description: String
        init(_ description: String) { self.description = description }
    }

    /// The module with the counter added.
    static func instrument(_ bytes: [UInt8], initialFuel: Int64) throws -> [UInt8] {
        guard bytes.count >= 8, Array(bytes[0..<4]) == [0x00, 0x61, 0x73, 0x6D] else {
            throw Failure("It isn't a WebAssembly module.")
        }
        guard Array(bytes[4..<8]) == [0x01, 0x00, 0x00, 0x00] else {
            throw Failure("It's a WebAssembly component or a version this app can't read. Build a core module.")
        }

        // What the parser knows: how many globals come before ours, and where each function's
        // instructions start and each loop's body begins.
        var importedGlobals = 0
        var definedGlobals = 0
        var insertions: [Int] = []
        var parser = Parser(bytes: bytes)
        while let payload = try parser.parseNext() {
            switch payload {
            case .importSection(let imports):
                importedGlobals = imports.filter { if case .global = $0.descriptor { return true } else { return false } }.count
            case .globalSection(let globals):
                definedGlobals = globals.count
            case .exportSection(let exports):
                if exports.contains(where: { $0.name == exportName }) {
                    throw Failure("It already exports \"\(exportName)\", a name the app keeps for itself.")
                }
            case .codeSection(let codes):
                for code in codes {
                    var expression = ExpressionParser(code: code)
                    insertions.append(expression.offset)
                    var finder = LoopFinder()
                    while try expression.visit(visitor: &finder) {
                        if finder.sawLoop {
                            insertions.append(expression.offset)
                            finder.sawLoop = false
                        }
                    }
                }
            default:
                break
            }
        }
        let fuelIndex = UInt64(importedGlobals + definedGlobals)
        let check = checkCode(global: fuelIndex)

        // The sections, as they are in the file.
        var sections: [(id: UInt8, start: Int, end: Int)] = []
        var reader = ByteReader(bytes: bytes, offset: 8)
        while reader.offset < bytes.count {
            let id = try reader.byte()
            let size = Int(try reader.leb())
            let start = reader.offset
            guard start + size <= bytes.count else { throw Failure("A section runs past the end of the file.") }
            sections.append((id, start, start + size))
            reader.offset = start + size
        }

        var output = Array(bytes[0..<8])
        func emit(_ id: UInt8, _ contents: [UInt8]) {
            output.append(id)
            output += leb(UInt64(contents.count))
            output += contents
        }
        let global: [UInt8] = [0x7E, 0x01, 0x42] + sleb(initialFuel) + [0x0B]
        let export: [UInt8] = name(exportName) + [0x03] + leb(fuelIndex)
        var addedGlobal = false, addedExport = false

        for section in sections {
            let contents = Array(bytes[section.start..<section.end])
            // Sections that come after the global (or export) section in a module's order, if the
            // module has none of its own.
            if section.id != 0 {
                if !addedGlobal && rank(section.id) > rank(6) {
                    emit(6, leb(1) + global)
                    addedGlobal = true
                }
                if !addedExport && rank(section.id) > rank(7) {
                    emit(7, leb(1) + export)
                    addedExport = true
                }
            }
            switch section.id {
            case 6:
                emit(6, try appending(global, to: contents))
                addedGlobal = true
            case 7:
                emit(7, try appending(export, to: contents))
                addedExport = true
            case 10:
                emit(10, try instrumentedCode(contents, sectionStart: section.start, insertions: Set(insertions), check: check))
            default:
                emit(section.id, contents)
            }
        }
        if !addedGlobal { emit(6, leb(1) + global) }
        if !addedExport { emit(7, leb(1) + export) }
        return output
    }

    // MARK: Pieces

    /// `fuel -= 1; if fuel == 0 { unreachable }`.
    private static func checkCode(global: UInt64) -> [UInt8] {
        let index = leb(global)
        var code: [UInt8] = [0x23]          // global.get
        code += index
        code += [0x42, 0x01, 0x7D, 0x24]    // i64.const 1, i64.sub, global.set
        code += index
        code.append(0x23)                   // global.get
        code += index
        code += [0x50, 0x04, 0x40, 0x00, 0x0B] // i64.eqz, if, unreachable, end
        return code
    }

    /// A vector section with one more entry on the end.
    private static func appending(_ entry: [UInt8], to contents: [UInt8]) throws -> [UInt8] {
        var reader = ByteReader(bytes: contents, offset: 0)
        let count = try reader.leb()
        return leb(count + 1) + Array(contents[reader.offset...]) + entry
    }

    /// The code section with the check spliced in at each offset (counted from the start of the file).
    private static func instrumentedCode(_ contents: [UInt8], sectionStart: Int, insertions: Set<Int>, check: [UInt8]) throws -> [UInt8] {
        var reader = ByteReader(bytes: contents, offset: 0)
        let count = try reader.leb()
        var output = leb(count)
        for _ in 0..<count {
            let size = Int(try reader.leb())
            let start = reader.offset, end = start + size
            guard end <= contents.count else { throw Failure("A function runs past the end of the code.") }
            var body: [UInt8] = []
            body.reserveCapacity(size + check.count * 4)
            for position in start..<end {
                if insertions.contains(sectionStart + position) { body += check }
                body.append(contents[position])
            }
            output += leb(UInt64(body.count)) + body
            reader.offset = end
        }
        return output
    }

    /// Where a section goes in a module's order (custom sections, 0, can go anywhere).
    private static func rank(_ id: UInt8) -> Int {
        // type, import, function, table, memory, tag, global, export, start, element, data count, code, data
        let order: [UInt8] = [1, 2, 3, 4, 5, 13, 6, 7, 8, 9, 12, 10, 11]
        return order.firstIndex(of: id) ?? order.count
    }

    static func name(_ text: String) -> [UInt8] {
        let utf8 = Array(text.utf8)
        return leb(UInt64(utf8.count)) + utf8
    }

    static func leb(_ value: UInt64) -> [UInt8] {
        var value = value, bytes: [UInt8] = []
        repeat {
            var byte = UInt8(value & 0x7F)
            value >>= 7
            if value != 0 { byte |= 0x80 }
            bytes.append(byte)
        } while value != 0
        return bytes
    }

    static func sleb(_ value: Int64) -> [UInt8] {
        var value = value, bytes: [UInt8] = []
        while true {
            let byte = UInt8(value & 0x7F)
            value >>= 7
            let done = (value == 0 && byte & 0x40 == 0) || (value == -1 && byte & 0x40 != 0)
            bytes.append(done ? byte : byte | 0x80)
            if done { return bytes }
        }
    }

    private struct ByteReader {
        let bytes: [UInt8]
        var offset: Int

        mutating func byte() throws -> UInt8 {
            guard offset < bytes.count else { throw Failure("The module ends too soon.") }
            defer { offset += 1 }
            return bytes[offset]
        }

        mutating func leb() throws -> UInt64 {
            var result: UInt64 = 0, shift: UInt64 = 0
            while true {
                let byte = try self.byte()
                guard shift < 64 else { throw Failure("A number in the module is too long.") }
                result |= UInt64(byte & 0x7F) << shift
                if byte & 0x80 == 0 { return result }
                shift += 7
            }
        }
    }

    /// Notes each `loop`, so the check goes at the start of its body.
    private struct LoopFinder: InstructionVisitor {
        var binaryOffset = 0
        var sawLoop = false
        mutating func visitLoop(blockType: BlockType) throws { sawLoop = true }
    }
}
