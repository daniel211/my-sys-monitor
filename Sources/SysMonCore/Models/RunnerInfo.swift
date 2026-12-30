import Foundation

/// Loại CI runner. `rawValue` là tên hiển thị và cũng là một phần id lưu trong
/// UserDefaults (`RunnerPresence`) — đừng đổi chuỗi này nếu không có migration.
public enum RunnerKind: String, CaseIterable, CustomStringConvertible {
    case githubActions = "GitHub Actions"
    case gitlab = "GitLab Runner"
    case buildkite = "Buildkite"
    case jenkins = "Jenkins"

    public var description: String { rawValue }

    /// Nhận diện runner theo tên tiến trình (tên file thực thi).
    public static func detect(processName: String) -> RunnerKind? {
        switch processName {
        case "Runner.Listener": return .githubActions
        case "gitlab-runner": return .gitlab
        case "buildkite-agent": return .buildkite
        case "agent.jar", "jenkins-agent": return .jenkins
        default: return nil
        }
    }
}

/// Một runner đang chạy, kèm tài nguyên của cả cây tiến trình.
public struct RunnerInfo: Identifiable, Equatable {
    public let id: Int32          // pid của listener / agent
    public let kind: RunnerKind
    public let label: String      // tên thư mục runner
    public let root: String       // thư mục gốc của runner (chứa _diag)
    public let busy: Bool         // đang chạy job
    public let resultKnown: Bool  // đọc được log -> biết tên job + thành công/lỗi
    public let cpu: Double        // tổng %CPU của cây tiến trình
    public let rssKB: Int         // tổng RAM của cây tiến trình
    public let procCount: Int
    public let user: String       // user macOS chạy runner
    public let identity: RunnerIdentity?   // nil nếu không đọc được `.runner`

    public init(id: Int32, kind: RunnerKind, label: String, root: String, busy: Bool,
                resultKnown: Bool, cpu: Double, rssKB: Int, procCount: Int,
                user: String = "", identity: RunnerIdentity? = nil) {
        self.id = id
        self.kind = kind
        self.label = label
        self.root = root
        self.busy = busy
        self.resultKnown = resultKnown
        self.cpu = cpu
        self.rssKB = rssKB
        self.procCount = procCount
        self.user = user
        self.identity = identity
    }

    /// Tài khoản/repo mà runner phục vụ; không biết thì dùng tên thư mục.
    public var title: String { identity?.scope ?? label }

    /// Tên đầy đủ dùng trong thông báo, đủ để phân biệt nhiều runner trên cùng máy.
    public var displayName: String {
        if let identity { return identity.name.isEmpty ? identity.scope : "\(identity.scope) (\(identity.name))" }
        return user.isEmpty ? label : "\(label) (user \(user))"
    }

    public var rssBytes: Int64 { Int64(rssKB) * 1024 }
}

/// Runner từng thấy nhưng hiện không chạy.
public struct StoppedRunner: Identifiable, Equatable {
    public let id: String         // kind|root
    public let kind: String
    public let label: String
    public let since: Date        // lần cuối còn thấy (hoặc lúc SysMon mở nếu chưa thấy lần nào)
    public let neverSeen: Bool    // không chạy từ lúc SysMon khởi động

    /// Thư mục gốc của runner.
    public var root: String { id.split(separator: "|", maxSplits: 1).last.map(String.init) ?? id }
}
