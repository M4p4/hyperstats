import Foundation

// A tiny test harness: the project builds with plain `swiftc` (no Xcode, no SwiftPM),
// so the tests do too. Run them with Scripts/test.sh.

@MainActor
enum Expect {
    static var checks = 0
    static var failures: [String] = []
    static var current = ""

    static func suite(_ name: String, _ body: () -> Void) {
        current = name
        let before = failures.count
        body()
        print("\(failures.count == before ? "✓" : "✗") \(name)")
    }

    static func equal<V: Equatable>(_ got: V, _ want: V, file: StaticString = #fileID, line: UInt = #line) {
        checks += 1
        if got != want { fail("expected \(want), got \(got)", file, line) }
    }

    static func close(_ got: Double?, _ want: Double, tolerance: Double = 1e-9, file: StaticString = #fileID, line: UInt = #line) {
        checks += 1
        guard let got, abs(got - want) <= tolerance else { return fail("expected \(want), got \(String(describing: got))", file, line) }
    }

    static func yes(_ condition: Bool, _ message: String = "condition was false", file: StaticString = #fileID, line: UInt = #line) {
        checks += 1
        if !condition { fail(message, file, line) }
    }

    private static func fail(_ message: String, _ file: StaticString, _ line: UInt) {
        let text = "\(file):\(line): [\(current)] \(message)"
        failures.append(text)
        print("  ✗ \(text)")
    }
}

@main
enum TestMain {
    @MainActor
    static func main() async {
        formatTests()
        modelTests()
        menuBarTests()
        storeTests()
        await updaterTests()
        print("\n\(Expect.checks) checks, \(Expect.failures.count) failed")
        exit(Expect.failures.isEmpty ? 0 : 1)
    }
}
