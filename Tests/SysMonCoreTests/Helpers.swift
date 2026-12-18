import Foundation
@testable import SysMonCore

/// Ghi lại thông báo thay vì gửi thật.
final class RecordingNotifier: NotificationSending {
    struct Sent: Equatable {
        let title: String
        let body: String
        let ciJob: CIJobContext?
    }
    private(set) var sent: [Sent] = []
    var titles: [String] { sent.map(\.title) }

    func send(_ title: String, _ body: String, ciJob: CIJobContext?) {
        sent.append(Sent(title: title, body: body, ciJob: ciJob))
    }

    func reset() { sent.removeAll() }
}

enum Fixtures {
    static var dir: URL { Bundle.module.url(forResource: "Fixtures", withExtension: nil)! }
    static func text(_ name: String) throws -> String {
        try String(contentsOf: dir.appendingPathComponent(name), encoding: .utf8)
    }
}

/// "2026-12-17 10:49:20Z" -> Date (UTC)
func utc(_ s: String) -> Date {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = TimeZone(identifier: "UTC")
    f.dateFormat = "yyyy-MM-dd HH:mm:ss'Z'"
    return f.date(from: s)!
}

func makeTempDir() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("sysmon-tests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

func runner(_ kind: RunnerKind = .githubActions, root: String, label: String = "actions-runner",
            pid: Int32 = 100, busy: Bool = false) -> RunnerInfo {
    RunnerInfo(id: pid, kind: kind, label: label, root: root, busy: busy,
               resultKnown: true, cpu: 0, rssKB: 0, procCount: 1)
}
