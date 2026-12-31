#if os(macOS)
import Foundation
import FutureDocument
import FutureEngine
import FutureKit
import FutureSimulation

func utc(_ year: Int, _ month: Int = 1, _ day: Int = 1, hour: Int = 0) -> Date {
    DateText.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
}

/// Made-up scenarios for the pictures.
extension ScenarioDefinition {
    /// A pandemic that starts in Britain in January 2027. Two lockdowns bring it down, it comes back
    /// when each ends, and vaccinations shrink the last wave. Two formulas read it.
    static var pandemic: ScenarioDefinition {
        var world = SlotSpec(name: "Pandemic", model: "World epidemic", kind: .module(ModuleReference(id: "world-epidemic", version: 1)),
                             formula: "", variable: "infectious", color: "#FF7A93", format: .number, values: ["firstCases": 0],
                             events: [
                                Event(time: utc(2027, 1, 10), kind: "imported", values: ["amount": 500]),
                                Event.set(["r0": 0.7], at: utc(2027, 6, 18)),
                                Event.set(["r0": 1.9], at: utc(2027, 8, 20)),
                                Event.set(["r0": 0.7], at: utc(2027, 11, 12)),
                                Event(time: utc(2027, 12, 20), kind: "vaccinate", values: ["amount": 1_500_000_000]),
                                Event.set(["r0": 2], at: utc(2028, 1, 20)),
                             ])
        world.backdrop = BackdropBinding(id: "world-map", field: "infectious")
        return ScenarioDefinition(name: "Pandemic", start: utc(2026), slots: [
            world,
            SlotSpec(name: "Countries", formula: """
                step 1 day
                reached[t] = Pandemic.reached label "Countries reached"
                """, variable: "reached", format: .number),
            SlotSpec(name: "HospitalBeds", formula: """
                step 1 day
                param share = 2% range 0%..20% by 0.5% label "Cases needing a bed"
                beds[t] = Pandemic.infectious * share label "Beds needed"
                """, variable: "beds", format: .number),
        ])
    }

    static let wormReleased = utc(2027, 3, 15, hour: 9)

    /// A worm like Code Red, slowed by its own traffic, then cleaned up and patched. A formula reads its scans.
    static var worm: ScenarioDefinition {
        var worm = SlotSpec(name: "Worm", model: "Internet worm", kind: .module(ModuleReference(id: "worm", version: 1)),
                            formula: "", variable: "infected", color: "#FF9F43", format: .number,
                            values: ["infected": 0, "scanRate": 10, "congestion": 0.6, "cleanup": 0.22, "patching": 0.45],
                            events: [Event(time: wormReleased, kind: "infect", values: ["amount": 25])])
        worm.backdrop = BackdropBinding(id: "parts", field: "groups")
        return ScenarioDefinition(name: "Internet worm", start: utc(2027, 3, 15), slots: [
            worm,
            SlotSpec(name: "ScanTraffic", formula: """
                step 1 minute
                param size = 404 range 40..1500 by 1 label "Bytes in a scan"
                traffic[t] = Worm.scans * size * 8 / 1000000 label "Megabits a second"
                """, variable: "traffic", format: .number),
        ])
    }

    /// "Home & money" with only its money, so the graph has more of a small window.
    static var money: ScenarioDefinition {
        var definition = homeAndMoney
        definition.slots.removeAll { !["Savings", "IndexFund", "Mortgage"].contains($0.name) }
        definition.events.removeAll { $0.slot == "EnergyBill" }
        return definition
    }

    /// Savings with made-up statements that pull ahead of the projection in their last year.
    static func drifting(now: Date) -> ScenarioDefinition {
        var definition = homeAndMoney
        guard let index = definition.slots.firstIndex(where: { $0.name == "Savings" }) else { return definition }
        var balance = 18_000.0
        var statements: [Reading] = []
        var month = definition.start
        var count = 0
        while month <= now {
            statements.append(Reading(time: month, variable: "balance", value: balance.rounded()))
            count += 1
            month = DateText.calendar.date(byAdding: .month, value: 1, to: month)!
            let extra = month > now.addingTimeInterval(-300 * 86_400) ? 650.0 : 0
            balance = balance * (1 + 0.045 / 12) + 400 + 120 * sin(Double(count) * 2.1) + extra
        }
        definition.slots[index].readings = SlotReadings(sources: [.inline(csv: "")], parts: [ReadingSet(statements)])
        return definition
    }
}
#endif
