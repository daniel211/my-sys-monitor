import Foundation
import Testing
@testable import SysMonCore

struct RunnerLogParserTests {
    @Test func runningJobIsOnlineAndStarted() {
        let e = RunnerLogParser.parse(
            "[2026-12-17 10:49:20Z INFO Terminal] WRITE LINE: 2026-12-17 10:49:20Z: Running job: guard")
        #expect(e == RunnerLogEntry(time: utc("2026-12-17 10:49:20Z"),
                                    events: [.online, .jobStarted(job: "guard")]))
    }

    @Test(arguments: ["Succeeded", "Failed", "Canceled"])
    func jobCompleted(result: String) {
        let e = RunnerLogParser.parse(
            "[2026-12-17 10:54:05Z INFO Terminal] WRITE LINE: 2026-12-17 10:54:05Z: Job build (macos) completed with result: \(result)")
        #expect(e?.events == [.jobCompleted(job: "build (macos)", result: result)])
        #expect(e?.time == utc("2026-12-17 10:54:05Z"))
    }

    @Test func writeErrorIsOffline() {
        let e = RunnerLogParser.parse(
            "[2026-12-17 11:00:00Z ERR  Terminal] WRITE ERROR: 2026-12-17 11:00:00Z: Runner connect error: timed out.")
        #expect(e?.events == [.offline(reason: "Runner connect error: timed out.")])
    }

    @Test(arguments: ["Listening for Jobs", "Runner reconnected."])
    func onlineMarkers(body: String) {
        let e = RunnerLogParser.parse("[2026-12-17 11:03:00Z INFO Terminal] WRITE LINE: 2026-12-17 11:03:00Z: \(body)")
        #expect(e?.events == [.online])
    }

    @Test(arguments: ["BrokerMessageListener", "MessageListener"])
    func exhaustedRetryCycleIsPollFailed(component: String) {
        let e = RunnerLogParser.parse("[2026-12-23 05:18:48Z ERR  \(component)] Catch exception during get next message.")
        #expect(e == RunnerLogEntry(time: utc("2026-12-23 05:18:48Z"), events: [.pollFailed]))
    }

    @Test(arguments: ["BrokerServer", "RunnerServer", "BrokerMessageListener", "MessageListener"])
    func otherConnectionErrors(component: String) {
        let e = RunnerLogParser.parse("[2026-12-23 05:18:09Z ERR  \(component)] Catch exception during request")
        #expect(e == RunnerLogEntry(time: utc("2026-12-23 05:18:09Z"), events: [.connectionError]))
    }

    @Test func sessionCreatedIsOnline() {
        let e = RunnerLogParser.parse("[2026-12-18 11:25:22Z INFO BrokerMessageListener] Session created.")
        #expect(e == RunnerLogEntry(time: utc("2026-12-18 11:25:22Z"), events: [.online]))
    }

    @Test(arguments: [
        "[2026-12-23 05:18:09Z WARN BrokerServer] Back off 12,146 seconds before next retry. 4 attempt left.",
        "[2026-12-23 05:18:48Z INFO BrokerMessageListener] Sleeping for 25.893 seconds before retrying.",
        "[2026-12-23 05:18:09Z ERR  JobDispatcher] Catch exception during request",
        "   at GitHub.Runner.Common.RunnerService.RetryRequest[T](Func`1 func)",
        "[", "",
    ])
    func otherInternalLinesAreIgnored(line: String) {
        #expect(RunnerLogParser.parse(line) == nil)
    }

    @Test func nonTerminalLineIsIgnored() {
        #expect(RunnerLogParser.parse("[2026-12-17 10:40:00Z INFO HostContext] Well known directory 'Bin'") == nil)
    }

    @Test func otherTerminalLineHasNoEvents() {
        let e = RunnerLogParser.parse("[2026-12-17 10:40:00Z INFO Terminal] WRITE LINE: 2026-12-17 10:40:00Z: Current runner version: '2.321.0'")
        #expect(e?.events == [])
    }

    @Test func fallsBackToHeaderTimestamp() {
        let e = RunnerLogParser.parse("[2026-12-17 10:49:20Z INFO Terminal] WRITE LINE: Running job: guard")
        #expect(e?.time == utc("2026-12-17 10:49:20Z"))
        #expect(e?.events == [.online, .jobStarted(job: "guard")])
    }

    @Test func fallsBackToNowWithoutTimestamp() {
        let now = Date(timeIntervalSince1970: 1_000)
        let e = RunnerLogParser.parse("WRITE LINE: Running job: guard", now: now)
        #expect(e?.time == now)
    }

    @Test func parsesWholeFixture() throws {
        let lines = try Fixtures.text("Runner_sample.log").split(separator: "\n")
        let events = lines.compactMap { RunnerLogParser.parse(String($0)) }.flatMap(\.events)
        #expect(events == [
            .online,
            .online, .jobStarted(job: "guard"),
            .jobCompleted(job: "guard", result: "Failed"),
            .online, .jobStarted(job: "build (macos)"),
            .jobCompleted(job: "build (macos)", result: "Succeeded"),
            .offline(reason: "Runner connect error: The HTTP request timed out. Retrying until reconnected."),
            .online,
        ])
    }
}
