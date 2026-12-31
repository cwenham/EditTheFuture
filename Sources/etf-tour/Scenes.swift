#if os(macOS)
import Foundation
import FutureEngine
import FutureKit

/// What the README shows. Each scene's frames go in a folder of their own: one for a still, more for a GIF.
@MainActor
enum Scenes {
    static let now = utc(2026, 12, 31)
    /// Small enough to read at the width GitHub shows a README.
    static let clip = CGSize(width: 1100, height: 640)
    /// Tall enough for every fix in "Ways to get there".
    static let tallClip = CGSize(width: 1240, height: 860)
    static let still = CGSize(width: 1400, height: 820)

    static let all: [(name: String, film: @MainActor (URL) throws -> Void)] = [
        ("pandemic", pandemic), ("worm", worm), ("drag-the-future", dragTheFuture), ("ways-to-get-there", waysToGetThere),
        ("panel", panel), ("event", event), ("formula", formula), ("overlay", overlay), ("drift", drift),
    ]

    // MARK: Moving the cursor

    static func pandemic(into folder: URL) throws {
        let stage = try Stage(.pandemic, now: now, size: clip, folder: folder)
        defer { stage.close() }
        stage.store.sidePane = .slot
        stage.show(from: utc(2027, 1, 1), to: utc(2029, 1, 1))
        try sweep(stage, over: 11)
    }

    static func worm(into folder: URL) throws {
        let released = ScenarioDefinition.wormReleased
        let stage = try Stage(.worm, now: now, size: clip, folder: folder)
        defer { stage.close() }
        stage.store.sidePane = .slot
        stage.show(from: released.addingTimeInterval(-3_600), to: released.addingTimeInterval(15 * 3_600))
        try sweep(stage, over: 9)
    }

    /// Moves the pointer across the graph, a little above its line, with the cursor under it.
    private static func sweep(_ stage: Stage, over seconds: Double) throws {
        let plot = stage.plot
        func point(at share: Double) {
            stage.store.setCursor(fraction: share)
            stage.pointer = .init(place: CGPoint(x: plot.minX + plot.width * share, y: plot.minY + plot.height * 0.72))
        }
        point(at: 0.03)
        stage.settle(1.2)
        let count = Int(seconds * Double(Stage.rate))
        for index in 0...count {
            point(at: 0.03 + 0.94 * Double(index) / Double(count))
            try stage.shoot()
        }
        try stage.play(1)
    }

    // MARK: Drag the future

    private static let target = utc(2036, 1)

    /// The panel before a target is set, with the pointer resting on the graph.
    private static func moneyStage(_ folder: URL) throws -> Stage {
        let stage = try Stage(.money, now: now, size: tallClip, folder: folder)
        stage.show(from: utc(2024, 1), to: utc(2041, 1))
        stage.store.setCursor(target)
        stage.settle(1.2)
        return stage
    }

    /// Where a value on the savings line is at the target's date.
    private static func place(_ value: Double, on stage: Stage, in range: ClosedRange<Double>) -> CGPoint {
        let plot = stage.plot
        let across = target.timeIntervalSince(stage.store.frame.start) / stage.store.frame.span
        let up = (value - range.lowerBound) / (range.upperBound - range.lowerBound)
        return CGPoint(x: plot.minX + plot.width * across, y: plot.maxY - plot.height * up)
    }

    /// Grabs the line and drags it through `values`, as the grab handle does, and lets go at the last.
    private static func drag(_ stage: Stage, through values: [(value: Double, seconds: Double)], filmed: Bool) throws {
        let store = stage.store
        guard let line = store.cursorState().focusValue else { throw TourError("Savings has no value at the target.") }
        let range = store.timelineState().focus.yDomain
        if filmed {
            let grip = place(line, on: stage, in: range)
            stage.pointer = .init(place: CGPoint(x: grip.x, y: grip.y - 90))
            try stage.play(0.5)
            try stage.movePointer(to: grip, over: 0.7)
            stage.pointer?.hand = .open
            try stage.play(0.5)
            stage.pointer?.hand = .closed
        }
        store.beginGoal(at: target, value: line)
        var from = line
        for (value, seconds) in values {
            func move(_ t: Double) {
                let at = from + (value - from) * t
                store.dragGoal(to: at)
                if filmed { stage.pointer?.place = place(at, on: stage, in: range) }
            }
            if filmed {
                try stage.play(seconds, move)
                try stage.play(0.6)
            } else {
                move(1)
            }
            from = value
        }
        store.endGoalDrag()
        stage.pointer = nil
    }

    static func dragTheFuture(into folder: URL) throws {
        let stage = try moneyStage(folder)
        defer { stage.close() }
        try drag(stage, through: [(180_000, 2), (70_000, 2.6), (150_000, 2)], filmed: true)
        try stage.play(2.5)
    }

    static func waysToGetThere(into folder: URL) throws {
        let stage = try moneyStage(folder)
        defer { stage.close() }
        let store = stage.store
        try drag(stage, through: [(150_000, 0)], filmed: false)
        stage.settle(1.5)
        try stage.play(1.6)
        for index in 1..<min(4, store.goal?.fixes.count ?? 0) {
            store.selectGoalFix(index)
            try stage.play(1.4)
        }
        store.selectGoalFix(0)
        try stage.play(1.2)
        store.applyGoalFix()
        try stage.play(3)
    }

    // MARK: Stills

    static func panel(into folder: URL) throws {
        let stage = try Stage(.homeAndMoney, now: now, size: still, folder: folder)
        defer { stage.close() }
        stage.store.setCursor(utc(2037, 6))
        stage.settle(1.2)
        try stage.shoot()
    }

    static func event(into folder: URL) throws {
        let stage = try Stage(.homeAndMoney, now: now, size: still, folder: folder)
        defer { stage.close() }
        stage.store.beginEvent(at: utc(2030, 1))
        stage.store.eventDraft.amountText = "500"
        stage.store.eventDraft.repeats = .monthly
        stage.store.setCursor(utc(2037, 6))
        stage.settle(1.5)
        try stage.shoot()
    }

    static func formula(into folder: URL) throws {
        let stage = try Stage(.homeAndMoney, now: now, size: still, folder: folder)
        defer { stage.close() }
        guard let bill = stage.store.slots.firstIndex(where: { $0.name == "EnergyBill" }) else { throw TourError("No energy bill.") }
        stage.store.focus(index: bill)
        stage.store.showFormulaEditor(forSlotAt: bill)
        stage.store.setCursor(utc(2033, 2))
        stage.settle(1.5)
        try stage.shoot()
    }

    static func overlay(into folder: URL) throws {
        let stage = try Stage(.homeAndMoney, now: now, size: still, folder: folder)
        defer { stage.close() }
        for index in stage.store.slots.indices where ["IndexFund", "Mortgage"].contains(stage.store.slots[index].name) {
            stage.store.select(index: index, click: .toggle)
        }
        stage.store.setCursor(utc(2037, 6))
        stage.settle(1.5)
        try stage.shoot()
    }

    static func drift(into folder: URL) throws {
        let stage = try Stage(.drifting(now: now), now: now, size: still, folder: folder)
        defer { stage.close() }
        stage.show(from: utc(2022, 1), to: utc(2030, 1))
        let limit = Date().addingTimeInterval(20)
        while stage.store.drifts.isEmpty, Date() < limit { stage.settle(0.1) }
        guard let slot = stage.store.drifts.keys.first else { throw TourError("The readings didn't drift.") }
        stage.store.openDriftRefit(slot: slot)
        stage.store.setRefitChoice("monthly", ticked: true)
        stage.store.setCursor(utc(2029, 3))
        stage.settle(4)
        try stage.shoot()
    }
}
#endif
