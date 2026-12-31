#if os(macOS)
import AppKit
import SwiftUI
import Testing
import FutureTestSupport
@testable import FutureKit
@testable import FutureUI

/// How Drag the future is drawn (docs/UI.md, 5.2): the card in a short panel, and where the
/// target's label and the gap's amount go.
@MainActor
@Suite("Drag the future's views")
struct GoalViewTests {
    @Test("With five fixes, the card fits the side pane of the smallest panel")
    func cardFits() async throws {
        let store = try ScenarioStore(definition: .homeAndMoney, now: utc(2026, 12, 31))
        await store.waitUntilIdle()
        store.beginGoal(at: utc(2036, 1), value: 118_761)
        store.dragGoal(to: 150_000)
        await store.waitUntilIdle()
        store.endGoalDrag()
        let goal = try #require(store.goal)
        #expect(goal.fixes.count == 5)
        // What the panel leaves the card at its least height, 600: less the header, the footer, the
        // space around the pane, and the pane's own padding and tabs.
        let room: CGFloat = 600 - 57 - 52 - 26 - 32 - 42
        let width = SidePane.width - 32
        let card = NSHostingController(rootView: GoalCard(store: store, state: goal).frame(width: width))
        #expect(card.sizeThatFits(in: CGSize(width: width, height: 0)).height <= room)
    }

    @Test("The target's label keeps to the far side of the target from the line, off the gap's amount")
    func labelSides() {
        // Above the line, the label is above the target, and below the line it's below.
        let above = GoalLabels(targetY: 100, currentY: 200, height: 400)
        #expect(above.labelY < 100 && above.gapY == 150)
        let below = GoalLabels(targetY: 200, currentY: 150, height: 400)
        #expect(below.labelY > 200 && below.gapY == 175)
        // Before the line's value is known, it's above, with no amount.
        #expect(GoalLabels(targetY: 200, currentY: nil, height: 400) == GoalLabels(targetY: 200, currentY: 200, height: 400))
        #expect(GoalLabels(targetY: 200, currentY: nil, height: 400).gapY == nil)
    }

    @Test("Wherever the target is, its label stays on the graph and never covers the gap's amount")
    func labelsNeverTouch() {
        let height: CGFloat = 300
        for current in stride(from: CGFloat(0), through: height, by: 10) {
            for target in stride(from: CGFloat(0), through: height, by: 5) {
                let labels = GoalLabels(targetY: target, currentY: current, height: height)
                #expect(labels.labelY >= 12 && labels.labelY <= height - 10, "target \(target), line \(current)")
                if let gap = labels.gapY { #expect(abs(gap - labels.labelY) >= 24, "target \(target), line \(current)") }
            }
        }
    }
}
#endif
