import Testing
@testable import ShelfDemo

@Suite("Smoke Tests")
struct SmokeTests {
    @Test func canImportModule() {
        #expect(1 + 1 == 2)
    }
}
