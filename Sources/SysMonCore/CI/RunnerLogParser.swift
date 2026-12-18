import Foundation

/// Sự kiện rút ra từ một dòng log `_diag/Runner_*.log`.
public enum RunnerLogEvent: Equatable {
    case online                                  // runner đang kết nối được GitHub
    case offline(reason: String)                 // runner ghi lỗi (mất kết nối, bị xoá registration...)
    case jobStarted(job: String)
    case jobCompleted(job: String, result: String)
}

public struct RunnerLogEntry: Equatable {
    public let time: Date
    public let events: [RunnerLogEvent]
}

/// Parse một dòng log của GitHub Actions runner. Hàm thuần, không giữ trạng thái.
///
/// Dòng mẫu:
/// ```
/// [2026-12-17 10:49:20Z INFO Terminal] WRITE LINE: 2026-12-17 10:49:20Z: Running job: guard
/// [2026-12-17 10:49:35Z INFO Terminal] WRITE LINE: 2026-12-17 10:49:35Z: Job guard completed with result: Failed
/// [2026-12-17 11:00:00Z ERR  Terminal] WRITE ERROR: 2026-12-17 11:00:00Z: Runner connect error: ...
/// ```
public enum RunnerLogParser {
    private static let ts: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss'Z'"
        return f
    }()

    /// - Parameter now: thời gian dùng khi dòng log không có timestamp.
    /// - Returns: nil nếu dòng không phải output Terminal của runner.
    public static func parse(_ line: String, now: Date = Date()) -> RunnerLogEntry? {
        let isError: Bool
        let w: Range<String.Index>
        if let x = line.range(of: "WRITE LINE: ") { w = x; isError = false }
        else if let x = line.range(of: "WRITE ERROR: ") { w = x; isError = true }
        else { return nil }
        let msg = line[w.upperBound...]

        // Thời gian: ưu tiên "2026-12-17 10:49:20Z: ..." trong nội dung, không có thì lấy đầu dòng "[2026-12-17 10:49:20Z ..."
        var time = line.count > 21 ? (ts.date(from: String(line.dropFirst().prefix(20))) ?? now) : now
        var body = String(msg).trimmingCharacters(in: .whitespacesAndNewlines)
        if let sep = msg.range(of: "Z: "), msg.distance(from: msg.startIndex, to: sep.lowerBound) == 19,
           let t = ts.date(from: String(msg[..<sep.lowerBound]) + "Z") {
            time = t
            body = String(msg[sep.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        if isError {
            // VD: "Runner connect error: ... Retrying until reconnected." / registration bị xoá / hết quyền
            return RunnerLogEntry(time: time, events: [.offline(reason: body)])
        }

        var events: [RunnerLogEvent] = []
        if body.contains("Listening for Jobs") || body.contains("Runner reconnected") || body.hasPrefix("Running job: ") {
            events.append(.online)
        }
        if body.hasPrefix("Running job: ") {
            events.append(.jobStarted(job: String(body.dropFirst("Running job: ".count))))
        } else if body.hasPrefix("Job "), let res = body.range(of: " completed with result: ") {
            let job = String(body[body.index(body.startIndex, offsetBy: 4)..<res.lowerBound])
            events.append(.jobCompleted(job: job, result: String(body[res.upperBound...])))
        }
        return RunnerLogEntry(time: time, events: events)
    }
}
