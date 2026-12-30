import Foundation

/// Danh sách tiến trình qua /bin/ps (tham số cố định, không có input người dùng).
public enum ProcessList {
    public static func read() -> [ProcInfo] { parse(ps(["-axo", "pid=,ppid=,pcpu=,rss=,user=,comm="])) }

    /// Dòng lệnh đầy đủ của mọi tiến trình. Có thể chứa thông tin nhạy cảm: không hiển thị, không ghi log.
    public static func commands() -> [String] {
        ps(["-axww", "-o", "command="]).split(separator: "\n").map(String.init)
    }

    private static func ps(_ arguments: [String]) -> String {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/ps")
        task.arguments = arguments
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        do { try task.run() } catch { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    /// Parse output của `ps -axo pid=,ppid=,pcpu=,rss=,user=,comm=`. Tách riêng để test.
    static func parse(_ out: String) -> [ProcInfo] {
        var result: [ProcInfo] = []
        for line in out.split(separator: "\n") {
            let parts = line.split(separator: " ", maxSplits: 5, omittingEmptySubsequences: true)
            guard parts.count == 6, let pid = Int32(parts[0]), let ppid = Int32(parts[1]),
                  let cpu = Double(parts[2]), let rss = Int(parts[3]) else { continue }
            result.append(ProcInfo(pid: pid, ppid: ppid, cpu: cpu, rssKB: rss, user: String(parts[4]),
                                   path: String(parts[5]).trimmingCharacters(in: .whitespaces)))
        }
        return result
    }
}
