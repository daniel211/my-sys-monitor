import Foundation

/// Tìm log Worker của một job GitHub Actions và dựng link tới trang job.
public enum CIJobLinks {
    public static func resolve(root: String, jobStart: Date) -> (web: URL?, log: URL?) {
        guard let log = workerLog(diag: root + "/_diag", near: jobStart) else { return (nil, nil) }
        return (webURL(fromWorkerLog: log), log)
    }

    /// Worker_YYYYMMDD-HHMMSS-utc.log được tạo khi job bắt đầu -> chọn file gần thời điểm bắt đầu nhất.
    static func workerLog(diag: String, near start: Date, notBefore: Date = .distantPast) -> URL? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyyMMdd-HHmmss"
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: diag) else { return nil }
        let best = names.compactMap { name -> (String, TimeInterval)? in
            guard name.hasPrefix("Worker_"), name.hasSuffix("-utc.log") else { return nil }
            let stamp = String(name.dropFirst("Worker_".count).dropLast("-utc.log".count))
            guard let d = f.date(from: stamp), d >= notBefore else { return nil }
            return (name, abs(d.timeIntervalSince(start)))
        }.min { $0.1 < $1.1 }
        guard let best, best.1 < 300 else { return nil }
        return URL(fileURLWithPath: diag).appendingPathComponent(best.0)
    }

    static func field(_ key: String, in text: String) -> String? {
        // "k": "run_id",\n "v": "50202556418"   hoặc   "v": 154827183514.0
        let pattern = "\"k\":\\s*\"" + NSRegularExpression.escapedPattern(for: key) + "\",\\s*\"v\":\\s*\"?([^\",\\s}]+)"
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let r = Range(m.range(at: 1), in: text) else { return nil }
        return String(text[r])
    }

    static func webURL(fromWorkerLog url: URL) -> URL? {
        head(of: url).flatMap(webURL(fromLogText:))
    }

    /// Phần đầu của log Worker: nội dung job (repo, workflow, run id...) nằm ở đây.
    static func head(of url: URL) -> String? {
        guard let h = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? h.close() }
        return String(decoding: h.readData(ofLength: 3_000_000), as: UTF8.self)
    }

    /// Kiểm tra chặt từng phần trước khi ghép link (dữ liệu lấy từ file log).
    static func webURL(fromLogText text: String) -> URL? {
        guard let server = field("server_url", in: text),
              let base = URL(string: server), base.scheme == "https", base.host != nil,
              let repo = field("repository", in: text),
              repo.range(of: "^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$", options: .regularExpression) != nil,
              let runID = field("run_id", in: text), runID.allSatisfy(\.isNumber)
        else { return nil }

        var path = "\(server)/\(repo)/actions/runs/\(runID)"
        if let check = field("check_run_id", in: text), let n = Double(check), n > 0 {
            path += "/job/\(Int64(n))"
        }
        return URL(string: path)
    }
}
