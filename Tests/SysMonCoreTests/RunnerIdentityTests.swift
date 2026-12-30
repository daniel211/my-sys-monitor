import Foundation
import Testing
@testable import SysMonCore

struct RunnerIdentityTests {
    private func json(_ url: String, name: String = "mac-1") -> Data {
        Data([0xEF, 0xBB, 0xBF]) + Data(#"{"agentId": 21, "agentName": "\#(name)", "gitHubUrl": "\#(url)"}"#.utf8)
    }

    @Test func parsesRepoRunnerWithBOM() {
        let i = RunnerIdentity.parse(json("https://github.com/acme/widgets"))
        #expect(i?.scope == "acme/widgets")
        #expect(i?.name == "mac-1")
        #expect(i?.isShared == false)
    }

    @Test(arguments: [("https://github.com/acme", "acme"), ("https://github.com/enterprises/big", "enterprises/big")])
    func sharedRunners(url: String, scope: String) {
        let i = RunnerIdentity.parse(json(url))
        #expect(i?.scope == scope)
        #expect(i?.isShared == true)
    }

    @Test(arguments: ["javascript:alert(1)", "http://github.com/a/b", "https://github.com/a/b/c", "https://github.com/", ""])
    func rejectsBadURL(url: String) {
        #expect(RunnerIdentity.parse(json(url)) == nil)
    }

    @Test func missingFileIsNil() {
        #expect(RunnerIdentity.read(root: "/khong/co") == nil)
    }
}

struct CIJobDetailsTests {
    @Test func pullRequestUsesHeadBranch() {
        let text = #""k": "repository", "v": "a/b", "k": "workflow", "v": "CI \"nhanh\"", "k": "head_ref", "v": "fix/x", "k": "ref_name", "v": "12/merge""#
        #expect(CIJobDetails.parse(text) == CIJobDetails(repository: "a/b", workflow: "CI \"nhanh\"", branch: "fix/x"))
    }

    @Test func incompleteLogIsNil() {
        #expect(CIJobDetails.parse(#""k": "repository", "v": "a/b", "k": "workf"#) == nil)
    }
}

struct RunnerRepoGuesserTests {
    private let root = "/Users/ci/actions-runner"

    @Test func findsRepoFolderInCommandLine() {
        #expect(RunnerRepoGuesser.repo(root: root, in: [
            "/bin/bash /Users/ci/actions-runner/_work/_temp/abc.sh",
            "/bin/sh /Users/other/actions-runner/_work/nham/nham/x.sh",
            "xcodebuild -derivedDataPath \(root)/_work/_temp/dd -project \(root)/_work/widgets/widgets/App.xcodeproj",
        ]) == "widgets")
        #expect(RunnerRepoGuesser.repo(root: root, in: ["ls \(root)/_work/_tool/x"]) == nil)
    }

    @Test func asksForCommandsOnlyWhileUnresolvedAndRemembersRepo() {
        let g = RunnerRepoGuesser()
        var calls = 0
        func poll(busy: Bool, _ lines: [String]) -> [String: String] {
            g.update([runner(root: root, busy: busy)]) { calls += 1; return lines }
        }
        #expect(poll(busy: false, []) == [:])
        #expect(calls == 0)
        #expect(poll(busy: true, []) == [:])
        #expect(poll(busy: true, ["x \(root)/_work/widgets/widgets/a"]) == [root: "widgets"])
        #expect(poll(busy: true, []) == [root: "widgets"])
        #expect(calls == 2)
        #expect(poll(busy: false, []) == [root: "widgets"])   // nhớ repo của job gần nhất
        #expect(calls == 2)
    }
}

struct RunnerRowTextTests {
    private let now = utc("2026-12-17 11:00:00Z")

    private func info(scope: String?, busy: Bool, resultKnown: Bool = true) -> RunnerInfo {
        RunnerInfo(id: 1, kind: .githubActions, label: "actions-runner", root: "/r", busy: busy,
                   resultKnown: resultKnown, cpu: 0, rssKB: 0, procCount: 1, user: "ci",
                   identity: scope.map { RunnerIdentity(name: "mac-1", scope: $0, url: URL(string: "https://github.com/\($0)")!) })
    }

    private func running() -> RunnerJobStatus {
        RunnerJobStatus(current: .init(name: "build", start: now - 65,
                                       details: CIJobDetails(repository: "acme/widgets", workflow: "CI", branch: "main")))
    }

    @Test func repoRunnerBusy() {
        let t = RunnerRowText(info(scope: "acme/widgets", busy: true), status: running(), guessedRepo: nil, now: now)
        #expect(t.title == "acme/widgets")
        #expect(t.detail == "GitHub Actions • mac-1 • user ci")
        #expect(t.activity == "Đang chạy: build • 1m 05s")
        #expect(t.context == "CI • main")
        #expect(t.note == nil)
        #expect(t.tooltip == "https://github.com/acme/widgets\n/r")
    }

    @Test func orgRunnerShowsRepoOfCurrentJob() {
        let t = RunnerRowText(info(scope: "acme", busy: true), status: running(), guessedRepo: nil, now: now)
        #expect(t.title == "acme (dùng chung)")
        #expect(t.context == "acme/widgets • CI • main")
    }

    @Test func idleShowsLastJob() {
        let status = RunnerJobStatus(last: .init(name: "build", result: "Failed", end: now - 7200))
        let t = RunnerRowText(info(scope: "acme/widgets", busy: false), status: status, guessedRepo: nil, now: now)
        #expect(t.activity == "Rảnh • gần nhất: build (lỗi, 2 giờ trước)")
        #expect(t.context == nil)
    }

    @Test func unreadableRunnerFallsBackToFolderUserAndGuessedRepo() {
        let t = RunnerRowText(info(scope: nil, busy: true, resultKnown: false), status: nil, guessedRepo: "widgets", now: now)
        #expect(t.title == "actions-runner")
        #expect(t.detail == "GitHub Actions • user ci")
        #expect(t.activity == "Đang chạy job")
        #expect(t.context == "repo widgets")
        #expect(t.note != nil)
    }
}
