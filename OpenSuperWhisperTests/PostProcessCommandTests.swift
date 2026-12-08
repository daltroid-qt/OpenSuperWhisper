import XCTest
@testable import OpenSuperWhisper

final class PostProcessCommandTests: XCTestCase {
    func testStdoutReplacesTranscript() {
        XCTAssertEqual(PostProcessCommand.run("tr a-z A-Z", input: "hello world", timeout: 10), "HELLO WORLD")
    }

    func testTranscriptArrivesOnStdinUnchanged() {
        let text = "Line one.\nQuote \"two\" and 'three' — ünïcode $HOME `x`"
        XCTAssertEqual(PostProcessCommand.run("cat", input: text, timeout: 10), text)
    }

    func testEmptyStdoutWithExitZeroMeansPasteNothing() {
        XCTAssertEqual(PostProcessCommand.run("cat >/dev/null", input: "thank you", timeout: 10), "")
    }

    func testNonZeroExitFails() {
        XCTAssertNil(PostProcessCommand.run("echo partial; exit 3", input: "x", timeout: 10))
    }

    func testMissingCommandFails() {
        XCTAssertNil(PostProcessCommand.run("/no/such/command", input: "x", timeout: 10))
    }

    func testTimeoutFails() {
        let start = Date()
        XCTAssertNil(PostProcessCommand.run("sleep 30", input: "x", timeout: 1))
        XCTAssertLessThan(Date().timeIntervalSince(start), 10)
    }

    func testLargeOutputDoesNotStall() {
        let out = PostProcessCommand.run("head -c 300000 /dev/zero | tr '\\0' a", input: "", timeout: 20)
        XCTAssertEqual(out?.count, 300_000)
    }

    func testCommandThatIgnoresStdinStillWorks() {
        let big = String(repeating: "word ", count: 100_000)
        XCTAssertEqual(PostProcessCommand.run("echo ok", input: big, timeout: 10), "ok\n")
    }

    func testTildeExpands() {
        XCTAssertEqual(PostProcessCommand.run("cd ~ && pwd", input: "", timeout: 10),
                       NSHomeDirectory() + "\n")
    }
}
