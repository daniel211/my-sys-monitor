import Foundation

/// Nội dung chữ của một dòng runner trong bảng.
public struct RunnerRowText: Equatable {
    public let title: String         // tài khoản/repo mà runner phục vụ
    public let detail: String        // loại runner, tên runner, user macOS
    public let activity: String      // job đang chạy hoặc job gần nhất
    public let context: String?      // repo / workflow / nhánh của job đang chạy
    public let note: String?         // vì sao thiếu thông tin
    public let tooltip: String

    /// - Parameter guessedRepo: tên repo đoán từ tiến trình, khi không đọc được `.runner`.
    public init(_ r: RunnerInfo, status: RunnerJobStatus?, guessedRepo: String?, now: Date) {
        let shared = r.identity?.isShared == true
        title = shared ? "\(r.title) (dùng chung)" : r.title
        detail = [r.kind.rawValue, r.identity?.name ?? "", r.user.isEmpty ? "" : "user \(r.user)"]
            .filter { !$0.isEmpty }.joined(separator: " • ")

        var context: [String] = []
        if r.busy, let job = status?.current {
            activity = "Đang chạy: \(job.name) • \(Fmt.duration(max(0, now.timeIntervalSince(job.start))))"
            if let d = job.details {
                context = [d.repository == r.identity?.scope ? "" : d.repository, d.workflow, d.branch]
            }
        } else if r.busy {
            activity = "Đang chạy job"
        } else if let last = status?.last {
            activity = "Rảnh • gần nhất: \(last.name) (\(Self.result(last.result)), \(Fmt.ago(now.timeIntervalSince(last.end))))"
        } else {
            activity = "Rảnh"
        }
        if let guessedRepo, r.identity == nil {
            context = [r.busy ? "repo \(guessedRepo)" : "repo gần nhất: \(guessedRepo)"]
        }
        context.removeAll(where: \.isEmpty)
        self.context = context.isEmpty ? nil : context.joined(separator: " • ")

        if r.kind != .githubActions { note = nil }
        else if r.identity == nil { note = r.resultKnown ? "Không đọc được .runner nên chưa rõ tài khoản"
                                                     : "Không đọc được .runner và log nên chưa rõ tài khoản, kết quả job" }
        else if !r.resultKnown { note = "Không đọc được log nên không biết kết quả job" }
        else { note = nil }
        tooltip = [r.identity?.url.absoluteString, r.root].compactMap { $0 }.joined(separator: "\n")
    }

    static func result(_ raw: String) -> String {
        switch raw {
        case "Succeeded": return "thành công"
        case "Failed": return "lỗi"
        case "Canceled", "Cancelled": return "bị huỷ"
        default: return raw
        }
    }
}
