import Foundation
import Testing
@testable import SysMonCore

struct CIJobLinksTests {
    @Test func buildsJobURLFromWorkerLog() throws {
        let text = try Fixtures.text("Worker_20261217-104920-utc.log")
        #expect(CIJobLinks.webURL(fromLogText: text)?.absoluteString
                == "https://github.com/acme/widgets/actions/runs/50202556418/job/154827183514")
    }

    @Test func withoutCheckRunLinksToRun() {
        let text = #""k": "server_url", "v": "https://github.com", "k": "repository", "v": "a/b", "k": "run_id", "v": "42""#
        #expect(CIJobLinks.webURL(fromLogText: text)?.absoluteString == "https://github.com/a/b/actions/runs/42")
    }

    @Test(arguments: [
        #""k": "server_url", "v": "http://github.com", "k": "repository", "v": "a/b", "k": "run_id", "v": "1""#,
        #""k": "server_url", "v": "javascript:alert(1)", "k": "repository", "v": "a/b", "k": "run_id", "v": "1""#,
        #""k": "server_url", "v": "https://github.com", "k": "repository", "v": "a/b/../../x", "k": "run_id", "v": "1""#,
        #""k": "server_url", "v": "https://github.com", "k": "repository", "v": "a/b", "k": "run_id", "v": "1abc""#,
        #""k": "repository", "v": "a/b", "k": "run_id", "v": "1""#,
    ])
    func rejectsUntrustedValues(text: String) {
        #expect(CIJobLinks.webURL(fromLogText: text) == nil)
    }

    @Test func findsWorkerLogNearJobStart() throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        let diag = root.appendingPathComponent("_diag")
        try FileManager.default.createDirectory(at: diag, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: Fixtures.dir.appendingPathComponent("Worker_20261217-104920-utc.log"),
                                         to: diag.appendingPathComponent("Worker_20261217-104920-utc.log"))

        let links = CIJobLinks.resolve(root: root.path, jobStart: utc("2026-12-17 10:49:22Z"))
        #expect(links.log?.lastPathComponent == "Worker_20261217-104920-utc.log")
        #expect(links.web?.host == "github.com")

        // Quá 5 phút so với lúc job bắt đầu -> không ghép nhầm log của job khác
        #expect(CIJobLinks.resolve(root: root.path, jobStart: utc("2026-12-17 11:00:00Z")).log == nil)
    }
}
