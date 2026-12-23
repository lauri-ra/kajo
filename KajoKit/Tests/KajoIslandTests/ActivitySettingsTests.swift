import Foundation
import KajoIsland
import Testing

private let agents = ActivityID(rawValue: "agents")
private let music = ActivityID(rawValue: "music")
private let battery = ActivityID(rawValue: "battery")

@Suite("Activity settings")
struct ActivitySettingsTests {
    @Test func anActivityNeverSeenBeforeStartsOnAndLast() {
        let saved = ActivitySettings(order: [music, agents], disabled: [music])
        let updated = saved.including([agents, battery, music])
        #expect(updated.order == [music, agents, battery])
        #expect(updated.isEnabled(battery))
        #expect(!updated.isEnabled(music))
    }

    @Test func anActivityThatStartsOffKeepsALaterChoice() {
        var settings = ActivitySettings(order: [agents]).including([agents, battery], startingOff: [battery])
        #expect(!settings.isEnabled(battery))
        settings.disabled.remove(battery)
        #expect(settings.including([agents, battery], startingOff: [battery]).isEnabled(battery))
    }

    @Test func movingClampsToTheList() {
        let all = [agents, music, battery]
        var settings = ActivitySettings(order: all)
        settings.move(battery, to: 0, among: all)
        #expect(settings.order == [battery, agents, music])
        settings.move(battery, to: 99, among: settings.order)
        #expect(settings.order == [agents, music, battery])
        settings.move(agents, to: -1, among: settings.order)
        #expect(settings.order == [agents, music, battery])
    }

    @Test func choicesForAMissingActivityAreKept() {
        var settings = ActivitySettings(order: [battery, agents, music], disabled: [battery])
        settings.move(music, to: 0, among: [agents, music])
        #expect(settings.order == [music, agents, battery])
        #expect(!settings.isEnabled(battery))
    }

    @Test func savingAndLoadingKeepsEverything() throws {
        let settings = ActivitySettings(order: [music, agents], disabled: [agents])
        let data = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(ActivitySettings.self, from: data) == settings)
    }
}
