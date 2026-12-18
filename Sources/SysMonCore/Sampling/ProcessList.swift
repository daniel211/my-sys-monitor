import Foundation

/// Danh sách tiến trình qua /bin/ps (tham số cố định, không có input người dùng).
public enum ProcessList {
    public static func read() -> [ProcInfo] {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/ps")
        task.arguments = ["-axo", "pid=,ppid=,pcpu=,rss=,comm="]
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        do { try task.run() } catch { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        guard let out = String(data: data, encoding: .utf8) else { return [] }
        return parse(out)
    }

    /// Parse output của `ps -axo pid=,ppid=,pcpu=,rss=,comm=`. Tách riêng để test.
    static func parse(_ out: String) -> [ProcInfo] {
        var result: [ProcInfo] = []
        for line in out.split(separator: "\n") {
            let parts = line.split(separator: " ", maxSplits: 4, omittingEmptySubsequences: true)
            guard parts.count == 5, let pid = Int32(parts[0]), let ppid = Int32(parts[1]),
                  let cpu = Double(parts[2]), let rss = Int(parts[3]) else { continue }
            result.append(ProcInfo(pid: pid, ppid: ppid, cpu: cpu, rssKB: rss,
                                   path: String(parts[4]).trimmingCharacters(in: .whitespaces)))
        }
        return result
    }
}
