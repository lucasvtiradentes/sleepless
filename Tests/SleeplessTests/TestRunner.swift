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
        let stable = Updater.parse("v0.1.0")
        let beta1 = Updater.parse("v0.1.0-beta.1")
        let beta2 = Updater.parse("v0.1.0-beta.2")
        expect(stable == SemVer(major: 0, minor: 1, patch: 0, beta: nil))
        expect(beta1 == SemVer(major: 0, minor: 1, patch: 0, beta: 1))
        expect(beta1! < beta2!)
        expect(beta2! < stable!)
        expect(!(stable! < beta1!))
        expect(Updater.parse("v1.12.3") == SemVer(major: 1, minor: 12, patch: 3, beta: nil))
        expect(Updater.parse("dev") == nil)
        expect(Updater.parse("1.2.3") == nil)
        expect(Updater.parse("v+1.2.3") == nil)
        expect(Updater.parse("v1.2") == nil)
        expect(Updater.parse("v1.2.3-alpha.1") == nil)
        expect(Updater.parse("") == nil)
    }

    private mutating func expect(_ condition: @autoclosure () -> Bool, file: StaticString = #file, line: UInt = #line) {
        if !condition() {
            fputs("Test failed: \(file):\(line)\n", stderr)
            failures += 1
        }
    }
}
