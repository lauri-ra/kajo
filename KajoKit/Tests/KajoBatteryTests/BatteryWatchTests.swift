import KajoBattery
import Testing

@Suite struct BatteryWatchTests {
    private func onBattery(_ percent: Int) -> BatteryReading {
        BatteryReading(percent: percent, isPluggedIn: false, isCharging: false)
    }

    private func pluggedIn(_ percent: Int, isCharging: Bool = true) -> BatteryReading {
        BatteryReading(percent: percent, isPluggedIn: true, isCharging: isCharging)
    }

    private func events(_ readings: [BatteryReading?]) -> [BatteryEvent?] {
        var watch = BatteryWatch()
        return readings.map { watch.receive($0) }
    }

    @Test(arguments: [100, 50, 20, 5]) func theFirstReadingIsSilent(percent: Int) {
        #expect(events([onBattery(percent)]) == [nil])
        #expect(events([pluggedIn(percent)]) == [nil])
    }

    @Test func eachCableChangeIsReportedOnce() {
        #expect(events([onBattery(50), pluggedIn(50), pluggedIn(51), onBattery(51), onBattery(50)])
            == [nil, .pluggedIn, nil, .unplugged, nil])
    }

    @Test func macOSPausingTheChargeIsNotReported() {
        #expect(events([pluggedIn(80), pluggedIn(80, isCharging: false), pluggedIn(80)]) == [nil, nil, nil])
    }

    @Test func eachLowLevelIsReportedOnce() {
        #expect(events([22, 21, 20, 19, 11, 10, 9].map(onBattery)) == [nil, nil, .low, nil, nil, .low, nil])
    }

    @Test func aWobblingPercentageDoesNotRepeatTheWarning() {
        #expect(events([21, 20, 21, 20].map(onBattery)) == [nil, .low, nil, nil])
    }

    /// As after sleep.
    @Test func skippingPastBothLevelsWarnsOnce() {
        #expect(events([30, 8, 7].map(onBattery)) == [nil, .low, nil])
    }

    @Test func launchingWhileLowStillWarnsAtTheNextLevel() {
        #expect(events([15, 14, 10].map(onBattery)) == [nil, nil, .low])
    }

    @Test func unpluggingWhileLowWarnsInsteadOfReportingTheCable() {
        #expect(events([onBattery(15), pluggedIn(15), onBattery(15), onBattery(14)])
            == [nil, .pluggedIn, .low, nil])
    }

    @Test func aMacWithoutABatteryReportsNothing() {
        #expect(events([nil, nil]) == [nil, nil])
        #expect(events([onBattery(50), nil, pluggedIn(50)]) == [nil, nil, nil])
    }
}
