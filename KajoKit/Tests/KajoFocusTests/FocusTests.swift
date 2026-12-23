import Foundation
import KajoFocus
import Testing

/// Shaped like the lines macOS 26 writes, with the parts Kajo ignores shortened.
private func mode(_ name: String, _ symbol: String, _ color: String) -> String {
    "activeModeConfiguration: <DNDMutableModeConfiguration: 0x8a; mode: <DNDMode: 0x8b; name: \(name); modeIdentifier: com.apple.x; "
        + "symbolImageName: \(symbol); tintColorName: \(color); symbolDescriptor: (null); semanticType: 0>; dimsLockScreen: default>"
}
private let none = "activeModeConfiguration: (null); activeModeIdentifier: (null)"
private func line(_ state: String, _ previous: String) -> String {
    "Did receive state update, will handle; stateUpdate=<DNDStateUpdate: 0x1; reason: user action; "
        + "state: <DNDState: 0x2; \(state)>; previousState: <DNDState: 0x3; \(previous)>>"
}
private let personal = FocusMode(name: "Personal", symbolName: "person.fill", colorName: "systemPurpleColor")

@Suite struct FocusChangeTests {
    private let personalText = mode("Personal", "person.fill", "systemPurpleColor")

    @Test func readsTurningOnAndOff() {
        let on = FocusChange(logMessage: line(personalText, none))
        #expect(on?.current == personal && on?.previous == nil)
        let off = FocusChange(logMessage: line(none, personalText))
        #expect(off != nil && off?.current == nil && off?.previous == personal)
    }

    @Test func aLineCutShortStillGivesTheCurrentOne() {
        let whole = line(personalText, mode("Work", "case.fill", "systemTealColor"))
        let change = FocusChange(logMessage: String(whole.prefix(whole.count - 150)))
        #expect(change?.current == personal)
        #expect(change?.previous == nil || change?.previous?.name == "Work")
    }

    @Test func aNameMayContainASemicolon() {
        #expect(FocusChange(logMessage: line(mode("Deep; work", "book", "systemRedColor"), none))?.current?.name == "Deep; work")
    }

    @Test func missingDetailsFallBack() {
        let change = FocusChange(logMessage: line(mode("Mine", "(null)", "(null)"), none))
        #expect(change?.current == FocusMode(name: "Mine", symbolName: FocusMode.unknown.symbolName,
                                             colorName: FocusMode.unknown.colorName))
    }

    @Test func findsTheLastChangeAmongOtherOutput() throws {
        func json(_ message: String) throws -> String {
            String(decoding: try JSONEncoder().encode(["eventMessage": message]), as: UTF8.self)
        }
        let output = try [json(line(none, personalText)), json(line(personalText, none)), json("Something else"),
                          #"{"count":3,"finished":1}"#, ""].joined(separator: "\n")
        #expect(FocusChange.last(in: Data(output.utf8))?.current == personal)
        #expect(FocusChange.last(in: Data("not json".utf8)) == nil)
    }
}
