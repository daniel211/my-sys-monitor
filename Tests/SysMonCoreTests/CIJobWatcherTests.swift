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
