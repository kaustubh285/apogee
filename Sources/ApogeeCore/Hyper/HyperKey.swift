import Foundation

/// The Hyper key's logic, kept free of any event plumbing so it can be tested. Caps Lock is remapped to F18 by
/// the system (see `HIDRemap`); this decides what to do with each key event while F18 is held.
/// What tapping the Hyper key on its own does (holding it with another key is always Hyper).
public enum HyperTapAction: String, CaseIterable, Codable, Sendable {
    case capsLock, escape, nothing

    public var title: String {
        switch self {
        case .capsLock: "Toggle Caps Lock"
        case .escape: "Escape"
        case .nothing: "Nothing"
        }
    }
}

public struct HyperKeyMachine: Equatable, Sendable {
    /// What an event tap should do with the event it was just given.
    public enum Action: Equatable, Sendable {
        case pass                  // leave it alone
        case swallow               // the Hyper key itself: nothing else should see it
        case tap                   // the Hyper key was tapped on its own: swallow it and do the tap action
        case addFlags(UInt64)      // a key pressed while Hyper is held: add the modifiers to it
    }

    /// Virtual key code of F18, the key Caps Lock is remapped to.
    public static let hyperKeyCode: Int64 = 79

    // CGEventFlags raw values, written out so this file needs no CoreGraphics.
    public static let commandFlag: UInt64 = 0x0010_0000
    public static let controlFlag: UInt64 = 0x0004_0000
    public static let optionFlag: UInt64 = 0x0008_0000
    public static let shiftFlag: UInt64 = 0x0002_0000

    /// Hyper is all four modifiers; without Shift it is the three-modifier "Super" (some call it Meh).
    public var includesShift: Bool
    public private(set) var isHeld = false
    private var pressedAt: TimeInterval = 0
    private var usedAsModifier = false

    /// Released within this long, with no other key pressed, counts as a tap. Held longer is just holding.
    public static let tapWindow: TimeInterval = 0.4

    public init(includesShift: Bool = true) { self.includesShift = includesShift }

    public var flags: UInt64 {
        Self.commandFlag | Self.controlFlag | Self.optionFlag | (includesShift ? Self.shiftFlag : 0)
    }

    /// `time` is the event's time in seconds (any clock, as long as it is the same one each call).
    public mutating func handle(keyCode: Int64, isDown: Bool, time: TimeInterval = 0) -> Action {
        if keyCode == Self.hyperKeyCode {
            if isDown {
                if !isHeld { isHeld = true; pressedAt = time; usedAsModifier = false }   // auto-repeat sends more downs: still held
                return .swallow
            }
            let wasHeld = isHeld
            isHeld = false
            return wasHeld && !usedAsModifier && time - pressedAt < Self.tapWindow ? .tap : .swallow
        }
        guard isHeld else { return .pass }
        usedAsModifier = true
        return .addFlags(flags)
    }

    /// Called when the system turned the tap off: an up event may have been missed, so never stay stuck on.
    public mutating func reset() { isHeld = false }
}

/// The system key remap that turns Caps Lock into F18, done with `hidutil` (no permission needed). Other
/// remaps you already have are kept. The mapping lasts until restart, so Apogee removes it when it quits.
public enum HIDRemap {
    public static let capsLock: UInt64 = 0x7_0000_0039
    public static let f18: UInt64 = 0x7_0000_006D
    static let srcKey = "HIDKeyboardModifierMappingSrc"
    static let dstKey = "HIDKeyboardModifierMappingDst"

    public typealias Mapping = [String: UInt64]

    /// Reads what `hidutil property --get UserKeyMapping` prints: "(null)" when empty, otherwise a list of dictionaries.
    public static func parse(_ output: String) -> [Mapping] {
        guard let object = try? PropertyListSerialization.propertyList(from: Data(output.utf8), options: [], format: nil),
              let list = object as? [Any] else { return [] }
        return list.compactMap { item in
            guard let dict = item as? [String: Any] else { return nil }
            var mapping: Mapping = [:]
            for (key, value) in dict {
                // hidutil prints an old-style plist, which has no numbers: they arrive as strings.
                if let n = value as? NSNumber { mapping[key] = n.uint64Value } else if let t = value as? String, let n = UInt64(t) { mapping[key] = n }
            }
            return mapping.isEmpty ? nil : mapping
        }
    }

    public static func isHyper(_ m: Mapping) -> Bool { m[srcKey] == capsLock && m[dstKey] == f18 }

    public static func hasHyper(_ mappings: [Mapping]) -> Bool { mappings.contains(where: isHyper) }

    /// Your mappings plus Caps Lock to F18. Any other mapping of Caps Lock is replaced, since the key can only go one place.
    public static func addingHyper(to mappings: [Mapping]) -> [Mapping] {
        mappings.filter { $0[srcKey] != capsLock } + [[srcKey: capsLock, dstKey: f18]]
    }

    public static func removingHyper(from mappings: [Mapping]) -> [Mapping] {
        mappings.filter { !isHyper($0) }
    }

    /// The argument for `hidutil property --set`.
    public static func setArgument(_ mappings: [Mapping]) -> String {
        let items = mappings.map { m in
            "{\"\(srcKey)\":\(m[srcKey] ?? 0),\"\(dstKey)\":\(m[dstKey] ?? 0)}"
        }
        return "{\"UserKeyMapping\":[" + items.joined(separator: ",") + "]}"
    }
}
