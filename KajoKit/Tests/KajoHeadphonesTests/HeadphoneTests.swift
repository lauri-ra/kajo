import Foundation
import KajoHeadphones
import Testing

private let max = Headphones(audioID: "AA-BB:output", name: "My Max", audioModel: "201f 4c")
private func at(_ seconds: TimeInterval) -> Date { Date(timeIntervalSinceReferenceDate: seconds) }

@Suite struct HeadphonesTests {
    private func source(_ name: String, _ model: Int, _ percent: Int, category: String = "Headset") -> [String: Any] {
        ["Accessory Category": category, "Name": name, "Product ID": model, "Current Capacity": percent, "Max Capacity": 100]
    }

    @Test func readsTheAudioSystemsDescription() {
        #expect(max == Headphones(id: "AA-BB", name: "My Max", appleModel: 0x201F))
        #expect(max.symbolName == "airpods.max")
        let other = Headphones(audioID: "CC:output", name: "Other", audioModel: "201f 9e")
        #expect(other.appleModel == nil && other.symbolName == "headphones")
        #expect(Headphones(audioID: "", name: "", audioModel: "").appleModel == nil)
    }

    @Test func findsTheChargeByNameThenByModel() {
        let others = [source("Mouse", 803, 5, category: "Mouse"), source("Their Max", 0x201F, 40)]
        #expect(max.charge(in: others + [source("My Max", 0x201F, 90)]) == 90)
        #expect(max.charge(in: others) == 40)
        #expect(max.charge(in: [source("My Max", 0x201F, 5, category: "Audio Battery Case")]) == nil)
        #expect(Headphones(id: "CC", name: "Other", appleModel: nil).charge(in: others) == nil)
    }

    @Test func theLowerEarbudCounts() {
        var pair = source("Pro", 0x2024, 80)
        pair["Combined Parts"] = [source("Pro", 0x2024, 80), source("Pro", 0x2024, 35)]
        #expect(Headphones(id: "DD", name: "Pro", appleModel: 0x2024).charge(in: [pair]) == 35)
    }
}

@Suite struct HeadphoneWatchTests {
    private struct Rig {
        var watch = HeadphoneWatch()
        mutating func see(_ connected: Set<Headphones>, _ charge: Int?, at time: TimeInterval) -> [HeadphoneEvent] {
            watch.receive(connected, now: at(time)) { _ in charge }
        }
    }

    @Test func headphonesConnectedAtLaunchAreSilent() {
        var rig = Rig()
        #expect(rig.see([max], 15, at: 0) == [])
        #expect(rig.see([max], 14, at: 1) == [])
        #expect(rig.see([max], 10, at: 2) == [.low(max, charge: 10)])
    }

    @Test func connectingIsReportedOnceWithTheCharge() {
        var rig = Rig()
        _ = rig.see([], nil, at: 0)
        #expect(rig.see([max], 90, at: 1) == [.connected(max, charge: 90)])
        #expect(rig.see([max], 89, at: 2) == [])
        #expect(rig.watch.nextDeadline == nil)
    }

    @Test func waitsAMomentForTheCharge() {
        var rig = Rig()
        _ = rig.see([], nil, at: 0)
        #expect(rig.see([max], nil, at: 1) == [])
        #expect(rig.watch.nextDeadline == at(3))
        #expect(rig.see([max], 80, at: 2) == [.connected(max, charge: 80)])

        var silent = Rig()
        _ = silent.see([], nil, at: 0)
        _ = silent.see([max], nil, at: 1)
        #expect(silent.see([max], nil, at: 3) == [.connected(max, charge: nil)])
    }

    @Test func aBriefDropIsNotAConnection() {
        var rig = Rig()
        _ = rig.see([max], 50, at: 0)
        _ = rig.see([], nil, at: 10)
        #expect(rig.see([max], 50, at: 12) == [])
        _ = rig.see([], nil, at: 20)
        #expect(rig.see([max], 50, at: 40) == [.connected(max, charge: 50)])
    }

    @Test func leavingBeforeTheChargeArrivesReportsNothing() {
        var rig = Rig()
        _ = rig.see([], nil, at: 0)
        _ = rig.see([max], nil, at: 1)
        #expect(rig.see([], nil, at: 2) == [])
        #expect(rig.watch.nextDeadline == nil)
    }

    @Test func eachLowLevelIsReportedOnceAndConnectingCountsAsOne() {
        var rig = Rig()
        _ = rig.see([], nil, at: 0)
        #expect(rig.see([max], 21, at: 1) == [.connected(max, charge: 21)])
        #expect(rig.see([max], 20, at: 2) == [.low(max, charge: 20)])
        #expect(rig.see([max], 21, at: 3) == [])
        #expect(rig.see([max], 20, at: 4) == [])
        _ = rig.see([], nil, at: 5)
        #expect(rig.see([max], 15, at: 60) == [.connected(max, charge: 15)])
        #expect(rig.see([max], 14, at: 61) == [])
        #expect(rig.see([max], 9, at: 62) == [.low(max, charge: 9)])
    }
}
