import Foundation

/// Tìm CI runner trong danh sách tiến trình và cộng dồn tài nguyên của cây tiến trình.
public enum RunnerDetector {
    /// - Parameters:
    ///   - logReadable: runner GitHub Actions có đọc được log `_diag` không
    ///   - identity: đọc tài khoản/repo của runner theo thư mục gốc
    ///   (cả hai inject để test không phụ thuộc filesystem).
    public static func runners(from procs: [ProcInfo],
                               logReadable: (String) -> Bool = { RunnerLogFiles.readableLog(root: $0) != nil },
                               identity: (String) -> RunnerIdentity? = RunnerIdentity.read(root:))
        -> [RunnerInfo] {
        var children: [Int32: [ProcInfo]] = [:]
        for p in procs { children[p.ppid, default: []].append(p) }

        func descendants(_ pid: Int32) -> [ProcInfo] {
            var out: [ProcInfo] = [], stack = children[pid] ?? []
            while let p = stack.popLast() {
                out.append(p)
                stack.append(contentsOf: children[p.pid] ?? [])
            }
            return out
        }

        var runners: [RunnerInfo] = []
        for p in procs {
            guard let kind = RunnerKind.detect(processName: p.name) else { continue }
            let desc = descendants(p.pid)
            let tree = [p] + desc
            let busy = kind == .githubActions
                ? desc.contains { $0.name == "Runner.Worker" }
                : !desc.isEmpty
            let (label, root) = location(of: p)
            runners.append(RunnerInfo(id: p.pid, kind: kind, label: label, root: root, busy: busy,
                                      resultKnown: kind == .githubActions && logReadable(root),
                                      cpu: tree.reduce(0) { $0 + $1.cpu },
                                      rssKB: tree.reduce(0) { $0 + $1.rssKB },
                                      procCount: tree.count, user: p.user,
                                      identity: kind == .githubActions ? identity(root) : nil))
        }
        return runners.sorted { ($0.title, $0.root) < ($1.title, $1.root) }
    }

    /// Nhãn và thư mục gốc: /Users/ci/actions-runner/bin/Runner.Listener -> ("actions-runner", "/Users/ci/actions-runner")
    static func location(of p: ProcInfo) -> (label: String, root: String) {
        var comps = (p.path as NSString).pathComponents
        if comps.last == p.name { comps.removeLast() }
        if comps.last == "bin" { comps.removeLast() }
        return (comps.last ?? p.name, NSString.path(withComponents: comps))
    }
}
