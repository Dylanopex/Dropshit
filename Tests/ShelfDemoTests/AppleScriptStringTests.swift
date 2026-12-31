import Foundation
import Testing
@testable import ShelfDemo

@Suite("AppleScriptString Tests")
@MainActor
struct AppleScriptStringTests {
    @Test func fileNamesStayData() {
        let names = [
            "plain.txt",
            #"quote".txt"#,
            #"back\slash\"#,
            #"a\" & (do shell script "echo injected") & "b"#,
            "línea ünï 日本.txt",
        ]
        for name in names {
            var error: NSDictionary?
            let result = NSAppleScript(source: "return \(AppleScriptString.literal(name))")?
                .executeAndReturnError(&error)
            #expect(error == nil, Comment(rawValue: name))
            #expect(result?.stringValue == name)
        }
    }
}
