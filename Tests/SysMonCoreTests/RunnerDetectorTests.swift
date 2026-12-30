import Foundation
import Testing
@testable import SysMonCore

struct RunnerDetectorTests {
    private func p(_ pid: Int32, _ ppid: Int32, _ path: String, cpu: Double = 0, rss: Int = 0) -> ProcInfo {
        ProcInfo(pid: pid, ppid: ppid, cpu: cpu, rssKB: rss, path: path)
    }

    @Test func githubRunnerIdle() {
        let rs = RunnerDetector.runners(from: [
            p(1, 0, "/sbin/launchd"),
            p(10, 1, "/Users/ci/actions-runner/bin/Runner.Listener", cpu: 1, rss: 100),
        ], logReadable: { _ in true })
        #expect(rs.count == 1)
        #expect(rs[0].kind == .githubActions)
        #expect(rs[0].label == "actions-runner")
        #expect(rs[0].root == "/Users/ci/actions-runner")
        #expect(rs[0].busy == false)
        #expect(rs[0].resultKnown == true)
    }

    @Test func githubRunnerBusySumsWholeTree() {
        let rs = RunnerDetector.runners(from: [
            p(10, 1, "/Users/ci/runner-a/bin/Runner.Listener", cpu: 1, rss: 100),
            p(11, 10, "/Users/ci/runner-a/bin/Runner.Worker", cpu: 20, rss: 200),
            p(12, 11, "/usr/bin/xcodebuild", cpu: 300, rss: 4000),
            p(99, 1, "/usr/bin/other", cpu: 50, rss: 9999),
        ], logReadable: { _ in false })
        #expect(rs.count == 1)
        #expect(rs[0].busy)
        #expect(rs[0].cpu == 321)
        #expect(rs[0].rssKB == 4300)
        #expect(rs[0].procCount == 3)
        #expect(rs[0].resultKnown == false)
    }

    @Test func githubChildThatIsNotWorkerIsNotBusy() {
        let rs = RunnerDetector.runners(from: [
            p(10, 1, "/r/bin/Runner.Listener"),
            p(11, 10, "/usr/bin/some-helper"),
        ], logReadable: { _ in true })
        #expect(rs[0].busy == false)
    }

    @Test func gitlabBusyWhenItHasChildren() {
        let idle = RunnerDetector.runners(from: [p(20, 1, "/opt/homebrew/bin/gitlab-runner")], logReadable: { _ in true })
        #expect(idle[0].kind == .gitlab)
        #expect(idle[0].busy == false)
        #expect(idle[0].resultKnown == false)

        let busy = RunnerDetector.runners(from: [
            p(20, 1, "/opt/homebrew/bin/gitlab-runner"),
            p(21, 20, "/bin/bash"),
        ], logReadable: { _ in true })
        #expect(busy[0].busy)
    }

    @Test func sortedByLabel() {
        let rs = RunnerDetector.runners(from: [
            p(10, 1, "/u/zeta/bin/Runner.Listener"),
            p(20, 1, "/u/alpha/bin/Runner.Listener"),
        ], logReadable: { _ in true })
        #expect(rs.map(\.label) == ["alpha", "zeta"])
    }

    @Test func readsIdentityAndUserPerRunner() {
        let rs = RunnerDetector.runners(from: [
            ProcInfo(pid: 10, ppid: 1, cpu: 0, rssKB: 0, user: "ci1", path: "/Users/ci1/actions-runner/bin/Runner.Listener"),
            ProcInfo(pid: 20, ppid: 1, cpu: 0, rssKB: 0, user: "ci2", path: "/Users/ci2/actions-runner/bin/Runner.Listener"),
        ], logReadable: { _ in true }, identity: { root in
            root.contains("ci1") ? RunnerIdentity(name: "mac-1", scope: "acme/widgets",
                                                  url: URL(string: "https://github.com/acme/widgets")!) : nil
        })
        #expect(rs.map(\.title) == ["acme/widgets", "actions-runner"])
        #expect(rs.map(\.displayName) == ["acme/widgets (mac-1)", "actions-runner (user ci2)"])
    }

    @Test func detectsKinds() {
        #expect(RunnerKind.detect(processName: "Runner.Listener") == .githubActions)
        #expect(RunnerKind.detect(processName: "buildkite-agent") == .buildkite)
        #expect(RunnerKind.detect(processName: "Runner.Worker") == nil)
    }

    @Test func parsesPsOutput() {
        let procs = ProcessList.parse("""
              1     0   0.0  12345 root             /sbin/launchd
            512     1  12.5 204800 ci               /Applications/Some App.app/Contents/MacOS/Some App
            bad line
            """)
        #expect(procs.count == 2)
        #expect(procs[1] == ProcInfo(pid: 512, ppid: 1, cpu: 12.5, rssKB: 204800, user: "ci",
                                     path: "/Applications/Some App.app/Contents/MacOS/Some App"))
        #expect(procs[1].name == "Some App")
    }
}
