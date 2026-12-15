import CoreGraphics
import Foundation
struct ModifierChord {
    enum Action { case none, screen, toggle, shift }
    private var pending = Action.none
    private var start = 0.0
    private var held = false
    private var blocked = false

    mutating func cancel() {
        pending = .none
        blocked = held
    }

    mutating func update(_ flags: CGEventFlags, shiftEvent: Bool = false, now: Double = ProcessInfo.processInfo.systemUptime) -> Action {
        let pair: CGEventFlags = [.maskCommand, .maskAlternate]
        let triple = pair.union(.maskControl)
        let keys = flags.intersection(triple)
        let shifting = flags.contains(.maskShift)
        held = !keys.isEmpty || shifting
        defer { if !held { blocked = false } }
        if flags.contains(.maskSecondaryFn) || (shifting && !keys.isEmpty) {
            cancel()
            return .none
        }
        if blocked { return .none }
        if pending == .shift {
            cancel()
            return shiftEvent && !held && now - start < 0.45 ? .shift : .none
        }
        if shifting {
            if shiftEvent { pending = .shift; start = now }
            else { cancel() }
            return .none
        }
        if shiftEvent { cancel(); return .none }
        if keys == triple {
            pending = .toggle
            return .none
        }
        if pending == .toggle { cancel(); return .toggle }
        if keys == pair {
            if pending != .screen { pending = .screen; start = now }
        } else if pending == .screen {
            cancel()
            if now - start < 1.2 { return .screen }
        }
        return .none
    }
}

let keys:[CGEventFlags] = [.maskControl,.maskCommand,.maskAlternate]
let orders = [[0,1,2],[0,2,1],[1,0,2],[1,2,0],[2,0,1],[2,1,0]]
for press in orders {
    for release in orders {
        for cancel in [true,false] {
            var flags = CGEventFlags(), chord = ModifierChord()
            var results = [ModifierChord.Action]()
            for i in press { flags.insert(keys[i]); results.append(chord.update(flags)) }
            if cancel { chord.cancel() }
            for i in release { flags.remove(keys[i]); results.append(chord.update(flags)) }
            precondition(results.filter{$0 != .none} == (cancel ? [] : [.toggle]))
            precondition(chord.update([.maskCommand,.maskAlternate]) == .none)
            precondition(chord.update([]) == .screen)
        }
    }
}
print("36 release/press combinations and cancellation passed")

var tapsTest = ModifierChord()
for _ in 0..<4 {
    precondition(tapsTest.update(.maskShift, shiftEvent:true, now:0) == .none)
    precondition(tapsTest.update([], shiftEvent:true, now:0.1) == .shift)
}
for flag in keys + [.maskSecondaryFn] {
    _ = tapsTest.update(.maskShift, shiftEvent:true)
    precondition(tapsTest.update([flag,.maskShift]) == .none)
    precondition(tapsTest.update(flag,shiftEvent:true) == .none)
    precondition(tapsTest.update([]) == .none)
}
_ = tapsTest.update(.maskShift,shiftEvent:true,now:0)
precondition(tapsTest.update([],shiftEvent:true,now:1) == .none)
_ = tapsTest.update(.maskShift,shiftEvent:true)
tapsTest.cancel()
precondition(tapsTest.update([],shiftEvent:true) == .none)
print("Shift taps, combinations, hold and typing passed")
