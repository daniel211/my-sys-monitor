import Foundation

/// Đoán repo của runner khi không đọc được `.runner` (runner chạy dưới user khác, thư mục bị khoá quyền):
/// tiến trình của job thường có tham số dạng `<runner>/_work/<repo>/...`.
/// Chỉ lấy tên thư mục repo, không giữ lại phần còn lại của dòng lệnh vì có thể chứa thông tin nhạy cảm.
public final class RunnerRepoGuesser {
    private var repos: [String: String] = [:]        // root -> repo của job gần nhất
    private var resolved: Set<String> = []           // root đã tìm ra repo cho job đang chạy

    public init() {}

    /// - Parameter commands: dòng lệnh của các tiến trình; chỉ gọi khi thật sự cần.
    /// - Returns: root -> tên repo (không có tên tài khoản).
    public func update(_ runners: [RunnerInfo], commands: () -> [String]) -> [String: String] {
        let unknown = runners.filter { $0.kind == .githubActions && $0.identity == nil }
        let busy = Set(unknown.filter(\.busy).map(\.root))
        resolved.formIntersection(busy)
        let pending = busy.subtracting(resolved)
        if !pending.isEmpty {
            let lines = commands()
            for root in pending {
                guard let repo = Self.repo(root: root, in: lines) else { continue }
                repos[root] = repo
                resolved.insert(root)
            }
        }
        let roots = Set(unknown.map(\.root))
        repos = repos.filter { roots.contains($0.key) }
        return repos
    }

    static func repo(root: String, in commands: [String]) -> String? {
        let prefix = root + "/_work/"
        for line in commands {
            var rest = line[...]
            while let r = rest.range(of: prefix) {
                rest = rest[r.upperBound...]
                let name = rest.prefix { $0.isASCII && ($0.isLetter || $0.isNumber || "_.-".contains($0)) }
                // _temp, _actions, _tool... là thư mục của runner, không phải repo
                if !name.isEmpty, !name.hasPrefix("_"), !name.hasPrefix("."), rest.dropFirst(name.count).first == "/" {
                    return String(name)
                }
            }
        }
        return nil
    }
}
