import Foundation

/// Vị trí file log trong `<runner>/_diag` của GitHub Actions runner.
public enum RunnerLogFiles {
    /// Log Runner_*.log mới nhất nếu đọc được; nil nếu thư mục/file bị khoá quyền hoặc không có.
    public static func readableLog(root: String) -> String? {
        guard let f = newestRunnerLog(in: root + "/_diag"),
              FileManager.default.isReadableFile(atPath: f) else { return nil }
        return f
    }

    static let maxOldLogs = 5                        // tìm job gần nhất trong tối đa từng này file log cũ
    static let oldLogTailBytes: UInt64 = 512_000

    /// Job kết thúc gần nhất trong các file log cũ (runner khởi động lại thì log hiện tại chưa có job nào).
    static func lastJobInOldLogs(root: String) -> RunnerJobStatus.Finished? {
        for file in runnerLogs(in: root + "/_diag").dropFirst().prefix(maxOldLogs) {
            guard let h = FileHandle(forReadingAtPath: file) else { continue }
            defer { try? h.close() }
            let size = (try? h.seekToEnd()) ?? 0
            try? h.seek(toOffset: size > oldLogTailBytes ? size - oldLogTailBytes : 0)
            let text = String(decoding: h.readData(ofLength: Int(oldLogTailBytes)), as: UTF8.self)
            for line in text.split(separator: "\n").reversed() where line.contains(" completed with result: ") {
                guard let entry = RunnerLogParser.parse(String(line), now: .distantPast) else { continue }
                for case .jobCompleted(let job, let result) in entry.events {
                    return RunnerJobStatus.Finished(name: job, result: result, end: entry.time)
                }
            }
        }
        return nil
    }

    static func newestRunnerLog(in dir: String) -> String? { runnerLogs(in: dir).first }

    /// Mọi file Runner_*.log, mới nhất trước.
    private static func runnerLogs(in dir: String) -> [String] {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: dir) else { return [] }
        func mtime(_ p: String) -> Date {
            (try? fm.attributesOfItem(atPath: p)[.modificationDate] as? Date) ?? .distantPast
        }
        return names.filter { $0.hasPrefix("Runner_") && $0.hasSuffix(".log") }
            .map { (path: dir + "/" + $0, time: mtime(dir + "/" + $0)) }
            .sorted { $0.time > $1.time }
            .map(\.path)
    }
}
