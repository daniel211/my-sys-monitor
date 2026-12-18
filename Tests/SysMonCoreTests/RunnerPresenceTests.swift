import Foundation
import Testing
@testable import SysMonCore

struct RunnerPresenceTests {
    private let defaults = UserDefaults(suiteName: "sysmon-tests-\(UUID().uuidString)")!
    private let t0 = Date(timeIntervalSince1970: 1_000_000)

    @Test func stopAndRestartAreNotified() {
        let n = RecordingNotifier()
        let presence = RunnerPresence(notifier: n, enabled: { true }, defaults: defaults, now: t0)
        let r = runner(root: "/u/ci/actions-runner", busy: true)

        #expect(presence.evaluate([r], now: t0).isEmpty)
        // Biến mất nhưng chưa quá grace -> chưa báo
        #expect(presence.evaluate([], now: t0 + 10).isEmpty)
        #expect(n.sent.isEmpty)

        let stopped = presence.evaluate([], now: t0 + RunnerPresence.grace + 1)
        #expect(stopped.map(\.label) == ["actions-runner"])
        #expect(stopped.first?.neverSeen == false)
        #expect(n.titles == ["⛔ Runner CI đã dừng: actions-runner"])
        #expect(n.sent[0].body.contains("dừng khi đang chạy job"))

        // Không báo lặp
        _ = presence.evaluate([], now: t0 + 100)
        #expect(n.sent.count == 1)

        _ = presence.evaluate([r], now: t0 + 200)
        #expect(n.titles.last == "✅ Runner CI chạy lại: actions-runner")
    }

    @Test func knownRunnerMissingAfterLaunchUsesBootGrace() {
        let n = RecordingNotifier()
        let r = runner(root: "/u/ci/actions-runner")
        _ = RunnerPresence(notifier: n, enabled: { true }, defaults: defaults, now: t0).evaluate([r], now: t0)

        // Lần mở app sau: runner chưa lên
        let later = t0 + 86_400
        let presence = RunnerPresence(notifier: n, enabled: { true }, defaults: defaults, now: later)
        #expect(presence.evaluate([], now: later + 60).isEmpty)
        let stopped = presence.evaluate([], now: later + RunnerPresence.bootGrace)
        #expect(stopped.first?.neverSeen == true)
        #expect(n.sent.count == 1)
    }

    @Test func forgetStopsTracking() {
        let n = RecordingNotifier()
        let presence = RunnerPresence(notifier: n, enabled: { true }, defaults: defaults, now: t0)
        let r = runner(root: "/u/ci/actions-runner")
        _ = presence.evaluate([r], now: t0)
        presence.forget(RunnerPresence.id(r))
        #expect(presence.evaluate([], now: t0 + 1000).isEmpty)
    }

    @Test func idFormatIsStable() {
        // id được lưu trong UserDefaults — đổi format sẽ làm mất danh sách runner đã biết.
        #expect(RunnerPresence.id(runner(root: "/u/ci/r")) == "GitHub Actions|/u/ci/r")
    }

    @Test func disabledStillTracksButDoesNotNotify() {
        let n = RecordingNotifier()
        let presence = RunnerPresence(notifier: n, enabled: { false }, defaults: defaults, now: t0)
        _ = presence.evaluate([runner(root: "/r")], now: t0)
        #expect(presence.evaluate([], now: t0 + 100).count == 1)
        #expect(n.sent.isEmpty)
    }
}
