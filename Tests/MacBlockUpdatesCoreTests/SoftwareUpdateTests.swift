import Testing
@testable import MacBlockUpdatesCore

@Suite("SoftwareUpdateChecker")
struct SoftwareUpdateTests {
    @Test func noNewSoftwareAvailable() {
        let outcome = SoftwareUpdateChecker.parse(
            stdout: "Software Update Tool\n\nFinding available software\nNo new software available.\n",
            stderr: "",
            status: 0,
            timedOut: false
        )
        #expect(outcome == .noUpdates)
    }

    @Test func nonZeroStatusIsNetworkBlocked() {
        let outcome = SoftwareUpdateChecker.parse(
            stdout: "",
            stderr: "An error occurred while communicating with the Apple software update server: TLS error",
            status: 1,
            timedOut: false
        )
        #expect(outcome == .networkBlocked)
    }

    @Test func parsesTitleLines() {
        let stdout = """
        Software Update Tool

        Finding available software
        Software Update found the following new or updated software:
        * Label: macOS Tahoe 27.0-27.0
        \tTitle: macOS Tahoe 27.0, Version: 27.0, Size: 1234567KiB, Recommended: YES,
        \tTitle: Safari, Version: 27.1, Size: 12345KiB, Recommended: YES,
        """
        let outcome = SoftwareUpdateChecker.parse(stdout: stdout, stderr: "", status: 0, timedOut: false)
        #expect(outcome == .updates([
            "Title: macOS Tahoe 27.0, Version: 27.0, Size: 1234567KiB, Recommended: YES,",
            "Title: Safari, Version: 27.1, Size: 12345KiB, Recommended: YES,"
        ]))
    }

    @Test func emptySuccessOutputTreatedAsNoUpdates() {
        let outcome = SoftwareUpdateChecker.parse(stdout: "whatever\n", stderr: "", status: 0, timedOut: false)
        #expect(outcome == .noUpdates)
    }

    @Test func timeoutWinsOverEverything() {
        let outcome = SoftwareUpdateChecker.parse(
            stdout: "No new software available",
            stderr: "",
            status: 0,
            timedOut: true
        )
        #expect(outcome == .timeout)
    }

    @Test func noNewSoftwareInStderrAlsoRecognized() {
        let outcome = SoftwareUpdateChecker.parse(
            stdout: "",
            stderr: "No new software available.\n",
            status: 0,
            timedOut: false
        )
        #expect(outcome == .noUpdates)
    }
}
