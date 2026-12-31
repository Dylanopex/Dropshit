import Foundation
import Testing
@testable import ShelfDemo

@Suite("UpdateController Tests", .serialized)
@MainActor
final class UpdateControllerTests {
    private let key = "SUEnableAutomaticChecks"

    init() {
        UserDefaults.standard.removeObject(forKey: key)
    }

    deinit {
        UserDefaults.standard.removeObject(forKey: key)
    }

    @Test func defaultIsEnabledWhenNoValueSet() {
        UserDefaults.standard.removeObject(forKey: key)
        #expect(UpdateController.automaticallyChecksForUpdates)
    }

    @Test func setterWritesUserDefaults() {
        UpdateController.automaticallyChecksForUpdates = false
        #expect(UserDefaults.standard.object(forKey: key) as? Bool == false)
        UpdateController.automaticallyChecksForUpdates = true
        #expect(UserDefaults.standard.object(forKey: key) as? Bool == true)
    }

    @Test func getterReflectsUserDefaults() {
        UserDefaults.standard.set(false, forKey: key)
        #expect(!UpdateController.automaticallyChecksForUpdates)
        UserDefaults.standard.set(true, forKey: key)
        #expect(UpdateController.automaticallyChecksForUpdates)
    }
}
