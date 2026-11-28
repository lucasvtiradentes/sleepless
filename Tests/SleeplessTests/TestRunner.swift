import Foundation

@main
enum TestRunner {
    static func main() {
        var suite = TestSuite()
        suite.testVersionParsing()

        if suite.failures > 0 {
            fputs("\(suite.failures) test failure(s)\n", stderr)
            Foundation.exit(1)
        }
    }
}

struct TestSuite {
    private(set) var failures = 0

    mutating func testVersionParsing() {
        expect(Updater.parse("v0.1.0") == [0, 1, 0])
        expect(Updater.parse("v1.12.3") == [1, 12, 3])
        expect(Updater.parse("dev") == nil)
        expect(Updater.parse("1.2.3") == nil)
        expect(Updater.parse("v+1.2.3") == nil)
        expect(Updater.parse("v1.2") == nil)
        expect(Updater.parse("") == nil)
    }

    private mutating func expect(_ condition: @autoclosure () -> Bool, file: StaticString = #file, line: UInt = #line) {
        if !condition() {
            fputs("Test failed: \(file):\(line)\n", stderr)
            failures += 1
        }
    }
}
