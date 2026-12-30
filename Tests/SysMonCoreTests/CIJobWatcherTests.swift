import Foundation
import Testing
@testable import SysMonCore

/// Chạy CIJobWatcher trên một thư mục runner giả có `_diag/Runner_*.log`.
struct CIJobWatcherTests {
    private func setup() throws -> (root: URL, log: URL) {
        let root = try makeTempDir()
        let diag = root.appendingPathComponent("_diag")
        try FileManager.default.createDirectory(at: diag, withIntermediateDirectories: true)
        let log = diag.appendingPathComponent("Runner_20261217-104000-utc.log")
        try "[2026-12-17 10:40:05Z INFO Terminal] WRITE LINE: 2026-12-17 10:40:05Z: Listening for Jobs\n"
            .write(to: log, atomically: true, encoding: .utf8)
        return (root, log)
    }

    private func append(_ text: String, to url: URL) throws {
        let h = try FileHandle(forWritingTo: url)
        defer { try? h.close() }
        try h.seekToEnd()
        try h.write(contentsOf: Data(text.utf8))
    }

    @Test func reportsJobsWrittenAfterFirstPoll() throws {
        let (root, log) = try setup()
        defer { try? FileManager.default.removeItem(at: root) }
        let n = RecordingNotifier()
        let w = CIJobWatcher(notifier: n, enabled: { true })
        let r = runner(root: root.path)

        w.poll([r], now: utc("2026-12-17 10:45:00Z"))
        #expect(n.sent.isEmpty)   // lần đầu: không báo lại lịch sử

        try append("""
            [2026-12-17 10:50:00Z INFO Terminal] WRITE LINE: 2026-12-17 10:50:00Z: Running job: build
            [2026-12-17 10:54:05Z INFO Terminal] WRITE LINE: 2026-12-17 10:54:05Z: Job build completed with result: Succeeded

            """, to: log)
        w.poll([r], now: utc("2026-12-17 10:54:06Z"))

        #expect(n.titles == ["▶️ CI bắt đầu: build", "✅ CI thành công: build"])
        #expect(n.sent[1].body == "actions-runner • 4m 05s")
        #expect(n.sent[1].ciJob == CIJobContext(root: root.path, start: utc("2026-12-17 10:50:00Z")))
    }

    @Test func tracksCurrentJobWithDetailsThenLastJob() throws {
        let (root, log) = try setup()
        defer { try? FileManager.default.removeItem(at: root) }
        let w = CIJobWatcher(notifier: RecordingNotifier(), enabled: { true })
        let r = runner(root: root.path, busy: true)
        try append("[2026-12-17 10:49:20Z INFO Terminal] WRITE LINE: 2026-12-17 10:49:20Z: Running job: build\n", to: log)

        // SysMon mở giữa chừng: vẫn biết job đang chạy, log Worker chưa có thì chờ
        w.poll([r], now: utc("2026-12-17 10:49:21Z"))
        #expect(w.jobStatus()[root.path]?.current?.name == "build")
        #expect(w.jobStatus()[root.path]?.current?.details == nil)

        try workerText.write(to: root.appendingPathComponent("_diag/Worker_20261217-104922-utc.log"),
                             atomically: true, encoding: .utf8)
        w.poll([r], now: utc("2026-12-17 10:49:23Z"))
        #expect(w.jobStatus()[root.path]?.current?.details
                == CIJobDetails(repository: "acme/widgets", workflow: "iOS tests", branch: "main"))

        try append("[2026-12-17 10:54:05Z INFO Terminal] WRITE LINE: 2026-12-17 10:54:05Z: Job build completed with result: Failed\n", to: log)
        w.poll([r], now: utc("2026-12-17 10:54:06Z"))
        #expect(w.jobStatus()[root.path]?.current == nil)
        #expect(w.jobStatus()[root.path]?.last?.result == "Failed")
    }

    @Test func ignoresWorkerLogOfPreviousJob() throws {
        let (root, _) = try setup()
        defer { try? FileManager.default.removeItem(at: root) }
        try workerText.write(to: root.appendingPathComponent("_diag/Worker_20261217-104922-utc.log"),
                             atomically: true, encoding: .utf8)
        #expect(CIJobDetails.read(root: root.path, jobStart: utc("2026-12-17 10:49:20Z")) != nil)
        #expect(CIJobDetails.read(root: root.path, jobStart: utc("2026-12-17 10:49:50Z")) == nil)
    }

    @Test func findsLastJobInOlderLogAfterRunnerRestart() throws {
        let (root, log) = try setup()
        defer { try? FileManager.default.removeItem(at: root) }
        let old = root.appendingPathComponent("_diag/Runner_20261216-100000-utc.log")
        try """
            [2026-12-16 10:00:00Z INFO Terminal] WRITE LINE: 2026-12-16 10:00:00Z: Job lint completed with result: Failed
            [2026-12-16 11:00:00Z INFO Terminal] WRITE LINE: 2026-12-16 11:00:00Z: Job build completed with result: Succeeded

            """.write(to: old, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -3600)], ofItemAtPath: old.path)
        #expect(RunnerLogFiles.newestRunnerLog(in: root.path + "/_diag").map { ($0 as NSString).lastPathComponent }
                == log.lastPathComponent)

        let n = RecordingNotifier()
        let w = CIJobWatcher(notifier: n, enabled: { true })
        w.poll([runner(root: root.path)], now: utc("2026-12-17 10:45:00Z"))
        #expect(w.jobStatus()[root.path]?.last
                == RunnerJobStatus.Finished(name: "build", result: "Succeeded", end: utc("2026-12-16 11:00:00Z")))
        #expect(n.sent.isEmpty)
    }

    private var workerText: String {
        """
        "k": "repository", "v": "acme/widgets"
        "k": "workflow", "v": "iOS tests"
        "k": "head_ref", "v": ""
        "k": "ref_name", "v": "main"
        """
    }

    @Test func partialLineWaitsForNewline() throws {
        let (root, log) = try setup()
        defer { try? FileManager.default.removeItem(at: root) }
        let n = RecordingNotifier()
        let w = CIJobWatcher(notifier: n, enabled: { true })
        let r = runner(root: root.path)
        w.poll([r])

        try append("[2026-12-17 10:50:00Z INFO Terminal] WRITE LINE: 2026-12-17 10:50:00Z: Running jo", to: log)
        w.poll([r])
        #expect(n.sent.isEmpty)

        try append("b: lint\n", to: log)
        w.poll([r])
        #expect(n.titles == ["▶️ CI bắt đầu: lint"])
    }

    @Test func offlineAfterGraceThenReconnect() throws {
        let (root, log) = try setup()
        defer { try? FileManager.default.removeItem(at: root) }
        let n = RecordingNotifier()
        let w = CIJobWatcher(notifier: n, enabled: { true })
        let r = runner(root: root.path)
        w.poll([r], now: utc("2026-12-17 10:59:00Z"))

        try append("[2026-12-17 11:00:00Z ERR  Terminal] WRITE ERROR: 2026-12-17 11:00:00Z: Runner connect error: timed out\n", to: log)
        w.poll([r], now: utc("2026-12-17 11:00:30Z"))
        #expect(n.sent.isEmpty)                     // chưa quá offlineGrace
        #expect(w.offlineRunners().isEmpty)

        w.poll([r], now: utc("2026-12-17 11:01:01Z"))
        #expect(n.titles == ["📡 Runner mất kết nối GitHub: actions-runner"])
        #expect(w.offlineRunners() == [root.path: "Runner connect error: timed out"])

        try append("[2026-12-17 11:03:00Z INFO Terminal] WRITE LINE: 2026-12-17 11:03:00Z: Runner reconnected.\n", to: log)
        w.poll([r], now: utc("2026-12-17 11:03:01Z"))
        #expect(n.titles.last == "✅ Runner kết nối lại GitHub: actions-runner")
        #expect(n.sent.last?.body == "Đã nhận job trở lại sau 3m 00s")
        #expect(w.offlineRunners().isEmpty)
    }

    @Test func runnerAlreadyOfflineAtLaunchIsDetectedSilently() throws {
        let (root, log) = try setup()
        defer { try? FileManager.default.removeItem(at: root) }
        try append("[2026-12-17 11:00:00Z ERR  Terminal] WRITE ERROR: 2026-12-17 11:00:00Z: Registration was not found\n", to: log)
        let n = RecordingNotifier()
        let w = CIJobWatcher(notifier: n, enabled: { true })
        w.poll([runner(root: root.path)], now: utc("2026-12-17 12:00:00Z"))
        #expect(n.titles == ["📡 Runner mất kết nối GitHub: actions-runner"])
    }

    // MARK: Kết nối lại mà runner không ghi dòng nào

    private let lost = "📡 Runner mất kết nối GitHub: actions-runner"
    private let back = "✅ Runner kết nối lại GitHub: actions-runner"

    private func err(_ time: String, _ component: String, _ text: String = "Catch exception during request") -> String {
        "[\(time) ERR  \(component)] \(text)\n"
    }

    private func terminalError(_ time: String, _ body: String) -> String {
        "[\(time) ERR  Terminal] WRITE ERROR: \(time): \(body)\n"
    }

    private func pollFailed(_ time: String) -> String {
        err(time, "BrokerMessageListener", "Catch exception during get next message.")
    }

    /// Chuỗi log thật ngày 2026-12-23 (đã lược bỏ session ID): broker trả HTTP 500 năm lần,
    /// runner tự hồi phục nhưng không ghi "Runner reconnected".
    private var brokerHTTP500: String {
        let http500 = "Failed to get job message. Request to https://broker.actions.githubusercontent.com/message failed with status: InternalServerError."
        let retries = ["05:18:09Z", "05:18:22Z", "05:18:35Z", "05:18:41Z"].map { t in
            err("2026-12-23 \(t)", "BrokerServer")
                + err("2026-12-23 \(t)", "BrokerServer", "System.Exception: \(http500)")
                + "   at GitHub.Runner.Common.RunnerService.RetryRequest[T](Func`1 func)\n"
                + "[2026-12-23 \(t) WARN BrokerServer] Back off 12,146 seconds before next retry.\n"
        }.joined()
        return retries
            + pollFailed("2026-12-23 05:18:48Z")
            + err("2026-12-23 05:18:48Z", "BrokerMessageListener", "System.Exception: \(http500)")
            + "[2026-12-23 05:18:48Z INFO BrokerMessageListener] Retriable exception: \(http500)\n"
            + terminalError("2026-12-23 05:18:48Z", "Runner connect error: \(http500)")
            + "[2026-12-23 05:18:48Z INFO BrokerMessageListener] Sleeping for 25.893 seconds before retrying.\n"
            + "[2026-12-23 05:19:14Z INFO BrokerMessageListener] No message retrieved within last 30 minutes.\n"
            + "[2026-12-23 05:19:16Z INFO GitHubActionsService] AAD Correlation ID for this token request: Unknown\n"
    }

    @Test func silentRecoveryAfterBrokerErrorsClearsOffline() throws {
        let (root, log) = try setup()
        defer { try? FileManager.default.removeItem(at: root) }
        let n = RecordingNotifier()
        let w = CIJobWatcher(notifier: n, enabled: { true })
        let r = runner(root: root.path)
        w.poll([r], now: utc("2026-12-23 05:18:00Z"))

        try append(brokerHTTP500, to: log)
        w.poll([r], now: utc("2026-12-23 05:19:50Z"))
        #expect(n.titles == [lost])
        #expect(w.offlineRunners()[root.path]?.hasPrefix("Runner connect error: ") == true)

        w.poll([r], now: utc("2026-12-23 05:23:47Z"))
        #expect(n.titles == [lost])                 // chưa đủ 5 phút yên lặng

        w.poll([r], now: utc("2026-12-23 05:23:48Z"))   // file log không dài thêm
        #expect(n.titles == [lost, back])
        #expect(n.sent.last?.body == "Đã nhận job trở lại")   // chỉ có một mốc lỗi: không ghi "sau 0s"
        #expect(w.offlineRunners().isEmpty)
    }

    @Test func recoveryBeforeAlertIsSilent() throws {
        let (root, log) = try setup()
        defer { try? FileManager.default.removeItem(at: root) }
        let n = RecordingNotifier()
        let w = CIJobWatcher(notifier: n, enabled: { true })
        let r = runner(root: root.path)
        w.poll([r], now: utc("2026-12-23 05:18:00Z"))
        try append(brokerHTTP500, to: log)
        w.poll([r], now: utc("2026-12-23 05:19:00Z"))
        w.poll([r], now: utc("2026-12-23 05:30:00Z"))   // vd: máy ngủ giữa hai lần poll
        #expect(n.sent.isEmpty)
        #expect(w.offlineRunners().isEmpty)
    }

    @Test(arguments: ["BrokerServer", "BrokerMessageListener", "MessageListener", "RunnerServer"])
    func furtherErrorsKeepRunnerOffline(component: String) throws {
        let (root, log) = try setup()
        defer { try? FileManager.default.removeItem(at: root) }
        let n = RecordingNotifier()
        let w = CIJobWatcher(notifier: n, enabled: { true })
        let r = runner(root: root.path)
        w.poll([r], now: utc("2026-12-17 10:59:00Z"))

        try append(terminalError("2026-12-17 11:00:00Z", "Runner connect error: timed out"), to: log)
        w.poll([r], now: utc("2026-12-17 11:01:00Z"))
        try append(err("2026-12-17 11:04:00Z", component), to: log)
        w.poll([r], now: utc("2026-12-17 11:08:59Z"))
        #expect(n.titles == [lost])
        #expect(w.offlineRunners() == [root.path: "Runner connect error: timed out"])

        w.poll([r], now: utc("2026-12-17 11:09:00Z"))
        #expect(n.titles == [lost, back])
        #expect(n.sent.last?.body == "Đã nhận job trở lại sau 4m 00s")   // tính tới lỗi cuối cùng
    }

    @Test func stillFailingRunnerGoesOfflineAgainAfterInferredRecovery() throws {
        let (root, log) = try setup()
        defer { try? FileManager.default.removeItem(at: root) }
        let n = RecordingNotifier()
        let w = CIJobWatcher(notifier: n, enabled: { true })
        let r = runner(root: root.path)
        w.poll([r], now: utc("2026-12-17 10:59:00Z"))
        try append(terminalError("2026-12-17 11:00:00Z", "Runner connect error: timed out"), to: log)
        w.poll([r], now: utc("2026-12-17 11:01:00Z"))
        w.poll([r], now: utc("2026-12-17 11:05:00Z"))
        #expect(n.titles == [lost, back])

        // Runner không in lại WRITE ERROR trong cùng một đợt lỗi
        try append(pollFailed("2026-12-17 11:06:00Z"), to: log)
        w.poll([r], now: utc("2026-12-17 11:06:30Z"))
        #expect(n.titles == [lost, back])           // vẫn chờ offlineGrace
        w.poll([r], now: utc("2026-12-17 11:07:00Z"))
        #expect(n.titles == [lost, back, lost])
        #expect(w.offlineRunners()[root.path]?.isEmpty == false)
    }

    @Test func loneBrokerServerErrorWhileOnlineIsIgnored() throws {
        let (root, log) = try setup()
        defer { try? FileManager.default.removeItem(at: root) }
        let n = RecordingNotifier()
        let w = CIJobWatcher(notifier: n, enabled: { true })
        let r = runner(root: root.path)
        w.poll([r], now: utc("2026-12-17 10:59:00Z"))
        try append(err("2026-12-17 11:00:00Z", "BrokerServer"), to: log)
        w.poll([r], now: utc("2026-12-17 11:00:01Z"))
        w.poll([r], now: utc("2026-12-17 11:02:00Z"))
        #expect(n.sent.isEmpty)
        #expect(w.offlineRunners().isEmpty)
    }

    /// Log thật ngày 2026-12-18: session hết hạn (máy ngủ dậy), runner tạo lại session sau 3 giây.
    @Test func expiredSessionRecreatedIsNotOffline() throws {
        let (root, log) = try setup()
        defer { try? FileManager.default.removeItem(at: root) }
        let n = RecordingNotifier()
        let w = CIJobWatcher(notifier: n, enabled: { true })
        let r = runner(root: root.path)
        w.poll([r], now: utc("2026-12-18 11:25:00Z"))
        try append(pollFailed("2026-12-18 11:25:19Z")
            + err("2026-12-18 11:25:19Z", "BrokerMessageListener", "TaskAgentSessionExpiredException: Runner session is invalid")
            + "[2026-12-18 11:25:22Z INFO BrokerMessageListener] Session created.\n", to: log)
        w.poll([r], now: utc("2026-12-18 11:26:30Z"))
        #expect(n.sent.isEmpty)
        #expect(w.offlineRunners().isEmpty)
    }

    @Test func nonRetryableErrorStaysOfflineUntilOnlineLine() throws {
        let (root, log) = try setup()
        defer { try? FileManager.default.removeItem(at: root) }
        let n = RecordingNotifier()
        let w = CIJobWatcher(notifier: n, enabled: { true })
        let r = runner(root: root.path)
        w.poll([r], now: utc("2026-12-17 10:59:00Z"))
        try append(terminalError("2026-12-17 11:00:00Z", "Runner connect error: timed out")
            + terminalError("2026-12-17 11:00:30Z", "Registration was not found")
            + pollFailed("2026-12-17 11:01:00Z")
            + terminalError("2026-12-17 11:01:00Z", "Runner connect error: timed out"), to: log)
        w.poll([r], now: utc("2026-12-17 11:01:30Z"))
        w.poll([r], now: utc("2026-12-17 13:00:00Z"))
        #expect(n.titles == [lost])
        #expect(w.offlineRunners() == [root.path: "Registration was not found"])

        try append("[2026-12-17 13:01:00Z INFO Terminal] WRITE LINE: 2026-12-17 13:01:00Z: Listening for Jobs\n", to: log)
        w.poll([r], now: utc("2026-12-17 13:01:01Z"))
        #expect(n.titles == [lost, back])
    }

    @Test func recoveredErrorAtLaunchIsIgnored() throws {
        let (root, log) = try setup()
        defer { try? FileManager.default.removeItem(at: root) }
        // Lỗi cũ đã qua, sau đó chỉ có một lần thử lại lẻ tẻ: không được nối thành một đợt mất kết nối
        try append(brokerHTTP500 + err("2026-12-23 09:59:00Z", "BrokerServer"), to: log)
        let n = RecordingNotifier()
        let w = CIJobWatcher(notifier: n, enabled: { true })
        w.poll([runner(root: root.path)], now: utc("2026-12-23 10:00:00Z"))
        #expect(n.sent.isEmpty)
        #expect(w.offlineRunners().isEmpty)
    }

    @Test func ongoingErrorAtLaunchIsReported() throws {
        let (root, log) = try setup()
        defer { try? FileManager.default.removeItem(at: root) }
        try append(brokerHTTP500 + pollFailed("2026-12-23 05:20:30Z") + pollFailed("2026-12-23 05:22:30Z"), to: log)
        let n = RecordingNotifier()
        let w = CIJobWatcher(notifier: n, enabled: { true })
        w.poll([runner(root: root.path)], now: utc("2026-12-23 05:24:00Z"))
        #expect(n.titles == [lost])
        #expect(w.offlineRunners()[root.path]?.hasPrefix("Runner connect error: ") == true)
    }

    @Test func genericRunnerReportsStartAndEnd() {
        let n = RecordingNotifier()
        let w = CIJobWatcher(notifier: n, enabled: { true })
        let t = Date(timeIntervalSince1970: 0)
        w.poll([runner(.gitlab, root: "/r", label: "gl", busy: false)], now: t)
        w.poll([runner(.gitlab, root: "/r", label: "gl", busy: true)], now: t + 10)
        w.poll([runner(.gitlab, root: "/r", label: "gl", busy: false)], now: t + 75)
        #expect(n.titles == ["▶️ CI bắt đầu", "⏹ CI kết thúc"])
        #expect(n.sent[1].body.hasPrefix("GitLab Runner • gl • 1m 05s"))
    }

    @Test func unreadableGitHubLogFallsBackToProcessWatching() {
        let n = RecordingNotifier()
        let w = CIJobWatcher(notifier: n, enabled: { true })
        w.poll([runner(root: "/nonexistent", busy: false)])
        w.poll([runner(root: "/nonexistent", busy: true)])
        #expect(n.titles == ["▶️ CI bắt đầu"])
    }
}
