import Foundation

/// Vị trí file log trong `<runner>/_diag` của GitHub Actions runner.
public enum RunnerLogFiles {
    /// Log Runner_*.log mới nhất nếu đọc được; nil nếu thư mục/file bị khoá quyền hoặc không có.
    public static func readableLog(root: String) -> String? {
        guard let f = newestRunnerLog(in: root + "/_diag"),
              FileManager.default.isReadableFile(atPath: f) else { return nil }
        return f
    }

    static func newestRunnerLog(in dir: String) -> String? {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: dir) else { return nil }
        func mtime(_ p: String) -> Date {
            (try? fm.attributesOfItem(atPath: p)[.modificationDate] as? Date) ?? .distantPast
        }
        return names.filter { $0.hasPrefix("Runner_") && $0.hasSuffix(".log") }
            .map { dir + "/" + $0 }
            .max { mtime($0) < mtime($1) }
    }
}
