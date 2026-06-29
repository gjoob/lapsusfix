import Foundation

// Minimal in-process test runner: no XCTest, no SPM. c.

struct TestCase {
    let name: String
    let run: () throws -> Void
}

enum TestFailure: Error, CustomStringConvertible {
    case assertion(String)
    var description: String {
        switch self {
        case .assertion(let s): return s
        }
    }
}

func expect(_ condition: Bool, _ message: String = "", file: String = #file, line: Int = #line) throws {
    if !condition {
        throw TestFailure.assertion("\(file):\(line) expectation failed \(message)")
    }
}

func expectEqual<T: Equatable>(_ actual: T, _ expected: T, file: String = #file, line: Int = #line) throws {
    if actual != expected {
        throw TestFailure.assertion("\(file):\(line) expected \(expected), got \(actual)")
    }
}

// Tests are registered here. Each domain file exposes a `let xxxTests: [TestCase]` array. c.
let sanityTests: [TestCase] = [
    TestCase(name: "sanity_one_plus_one") {
        try expectEqual(1 + 1, 2)
    },
]

let allTests: [TestCase] =
    sanityTests
    + alphabetDetectTests
    + hotkeyMatcherTests
    + layoutMapTests
    + layoutStorageTests
    + conversionCoreTests

@main
struct TestRunnerEntry {
    static func main() {
        var passed = 0
        var failed = 0
        for t in allTests {
            do {
                try t.run()
                passed += 1
                print("PASS \(t.name)")
            } catch {
                failed += 1
                print("FAIL \(t.name): \(error)")
            }
        }
        print("---")
        print("passed=\(passed) failed=\(failed)")
        exit(failed == 0 ? 0 : 1)
    }
}
