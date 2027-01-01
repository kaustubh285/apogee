import Foundation
import Testing
@testable import ApogeeCore

@Suite("Hyper key")
struct HyperKeyTests {
    private let all = HyperKeyMachine.commandFlag | HyperKeyMachine.controlFlag | HyperKeyMachine.optionFlag | HyperKeyMachine.shiftFlag
    private let aKey: Int64 = 0

    @Test func keysPassUntilHyperIsHeld() {
        var m = HyperKeyMachine()
        #expect(m.handle(keyCode: aKey, isDown: true) == .pass)
        #expect(m.handle(keyCode: aKey, isDown: false) == .pass)
        #expect(!m.isHeld)
    }

    @Test func holdingHyperAddsAllFourModifiers() {
        var m = HyperKeyMachine()
        #expect(m.handle(keyCode: 79, isDown: true) == .swallow)
        #expect(m.isHeld)
        #expect(m.handle(keyCode: aKey, isDown: true) == .addFlags(all))
        #expect(m.handle(keyCode: aKey, isDown: false) == .addFlags(all))   // the release carries them too, so the app sees a clean pair
        #expect(m.handle(keyCode: 79, isDown: false) == .swallow)
        #expect(!m.isHeld)
        #expect(m.handle(keyCode: aKey, isDown: true) == .pass)
    }

    @Test func superLeavesShiftOut() {
        var m = HyperKeyMachine(includesShift: false)
        _ = m.handle(keyCode: 79, isDown: true)
        #expect(m.handle(keyCode: aKey, isDown: true) == .addFlags(all & ~HyperKeyMachine.shiftFlag))
        m.includesShift = true   // changed live from Settings
        #expect(m.handle(keyCode: aKey, isDown: true) == .addFlags(all))
    }

    @Test func aQuickTapOnItsOwnIsATap() {
        var m = HyperKeyMachine()
        #expect(m.handle(keyCode: 79, isDown: true, time: 10.0) == .swallow)
        #expect(m.handle(keyCode: 79, isDown: false, time: 10.15) == .tap)
        #expect(!m.isHeld)
    }

    @Test func holdingLongerThanTheWindowIsNotATap() {
        var m = HyperKeyMachine()
        _ = m.handle(keyCode: 79, isDown: true, time: 10.0)
        #expect(m.handle(keyCode: 79, isDown: false, time: 10.6) == .swallow)
    }

    @Test func usingItWithAnotherKeyIsNeverATap() {
        var m = HyperKeyMachine()
        _ = m.handle(keyCode: 79, isDown: true, time: 10.0)
        #expect(m.handle(keyCode: aKey, isDown: true, time: 10.05) == .addFlags(all))
        #expect(m.handle(keyCode: aKey, isDown: false, time: 10.08) == .addFlags(all))
        #expect(m.handle(keyCode: 79, isDown: false, time: 10.1) == .swallow)   // quick, but it was used as Hyper
        // and the next press starts fresh
        _ = m.handle(keyCode: 79, isDown: true, time: 11.0)
        #expect(m.handle(keyCode: 79, isDown: false, time: 11.1) == .tap)
    }

    @Test func autoRepeatDoesNotRestartTheTapClock() {
        var m = HyperKeyMachine()
        _ = m.handle(keyCode: 79, isDown: true, time: 10.0)
        _ = m.handle(keyCode: 79, isDown: true, time: 10.3)   // auto-repeat
        #expect(m.handle(keyCode: 79, isDown: false, time: 10.45) == .swallow)   // 0.45 s since the first press
    }

    @Test func aStrayReleaseIsNotATap() {
        var m = HyperKeyMachine()
        #expect(m.handle(keyCode: 79, isDown: false, time: 5) == .swallow)
    }

    @Test func tapActionsHaveTitlesAndRoundTrip() throws {
        #expect(HyperTapAction.allCases.map(\.title) == ["Toggle Caps Lock", "Escape", "Nothing"])
        #expect(Settings().hyperTap == .capsLock)
        var s = Settings(); s.hyperTap = .escape
        #expect(try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(s)).hyperTap == .escape)
        #expect(try JSONDecoder().decode(Settings.self, from: Data(#"{"hyperTap":"banana"}"#.utf8)).hyperTap == .capsLock)
    }

    @Test func autoRepeatKeepsItHeldAndHidden() {
        var m = HyperKeyMachine()
        for _ in 0..<5 { #expect(m.handle(keyCode: 79, isDown: true) == .swallow) }
        #expect(m.isHeld)
    }

    @Test func resetNeverLeavesItStuckOn() {
        var m = HyperKeyMachine()
        _ = m.handle(keyCode: 79, isDown: true)
        m.reset()
        #expect(m.handle(keyCode: aKey, isDown: true) == .pass)
    }

    @Test func flagValuesMatchCoreGraphics() {
        #expect(HyperKeyMachine.commandFlag == 0x100000)
        #expect(HyperKeyMachine.controlFlag == 0x40000)
        #expect(HyperKeyMachine.optionFlag == 0x80000)
        #expect(HyperKeyMachine.shiftFlag == 0x20000)
    }
}

@Suite("Caps Lock remap")
struct HIDRemapTests {
    private let capsToF18: HIDRemap.Mapping = ["HIDKeyboardModifierMappingSrc": 0x700000039, "HIDKeyboardModifierMappingDst": 0x70000006D]
    private let other: HIDRemap.Mapping = ["HIDKeyboardModifierMappingSrc": 0x7000000E7, "HIDKeyboardModifierMappingDst": 0x7000000E6]

    @Test func readsHidutilOutput() {
        #expect(HIDRemap.parse("(null)\n").isEmpty)
        #expect(HIDRemap.parse("").isEmpty)
        let text = """
        (
                {
                HIDKeyboardModifierMappingDst = 30064771181;
                HIDKeyboardModifierMappingSrc = 30064771129;
            }
        )
        """
        let list = HIDRemap.parse(text)
        #expect(list.count == 1)
        #expect(HIDRemap.isHyper(list[0]))
        #expect(HIDRemap.capsLock == 30064771129)
        #expect(HIDRemap.f18 == 30064771181)
    }

    @Test func addingKeepsYourOtherRemaps() {
        let added = HIDRemap.addingHyper(to: [other])
        #expect(added.count == 2)
        #expect(added.contains(other))
        #expect(HIDRemap.hasHyper(added))
        #expect(HIDRemap.addingHyper(to: added).count == 2)   // not duplicated
    }

    @Test func removingTakesOnlyOurs() {
        let removed = HIDRemap.removingHyper(from: [other, capsToF18])
        #expect(removed == [other])
        #expect(!HIDRemap.hasHyper(removed))
    }

    @Test func aDifferentCapsLockMappingIsReplaced() {
        let escape: HIDRemap.Mapping = ["HIDKeyboardModifierMappingSrc": 0x700000039, "HIDKeyboardModifierMappingDst": 0x700000029]
        let added = HIDRemap.addingHyper(to: [escape])
        #expect(added.count == 1)
        #expect(HIDRemap.hasHyper(added))
        // And removing ours does not bring a mapping back that we replaced; Apogee only removes what it added.
        #expect(HIDRemap.removingHyper(from: added).isEmpty)
    }

    @Test func buildsTheSetArgument() throws {
        let arg = HIDRemap.setArgument([capsToF18])
        #expect(arg == #"{"UserKeyMapping":[{"HIDKeyboardModifierMappingSrc":30064771129,"HIDKeyboardModifierMappingDst":30064771181}]}"#)
        #expect(HIDRemap.setArgument([]) == #"{"UserKeyMapping":[]}"#)
        _ = try JSONSerialization.jsonObject(with: Data(arg.utf8))
    }

    @Test func hyperDefaultsOffAndRoundTrips() throws {
        #expect(Settings().hyperKey == false)
        #expect(Settings().hyperIncludesShift == true)
        var s = Settings(); s.hyperKey = true; s.hyperIncludesShift = false
        let back = try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(s))
        #expect(back.hyperKey && !back.hyperIncludesShift)
        #expect(try JSONDecoder().decode(Settings.self, from: Data("{}".utf8)).hyperKey == false)   // old settings files
    }
}
