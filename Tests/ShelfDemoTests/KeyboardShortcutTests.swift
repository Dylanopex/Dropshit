import AppKit
import Foundation
import Testing
@testable import ShelfDemo

@Suite("KeyboardShortcut Tests")
struct KeyboardShortcutTests {
    @Test func relevantModifiersIgnoreCapsLockAndNumericPad() {
        let flags: NSEvent.ModifierFlags = [.command, .capsLock, .numericPad]
        #expect(KeyboardShortcutMatcher.relevantModifiers(flags) == .command)
    }

    @Test func relevantModifiersPreserveShiftOptionControl() {
        let flags: NSEvent.ModifierFlags = [.command, .shift, .capsLock]
        #expect(KeyboardShortcutMatcher.relevantModifiers(flags) == [.command, .shift])
        #expect(KeyboardShortcutMatcher.relevantModifiers(flags) != .command)
    }

    @Test func capsLockAloneIsEmpty() {
        let flags: NSEvent.ModifierFlags = [.capsLock]
        #expect(KeyboardShortcutMatcher.relevantModifiers(flags).isEmpty)
    }
}
