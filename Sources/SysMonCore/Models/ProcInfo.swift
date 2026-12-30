import Foundation

/// Một tiến trình đọc từ `ps`.
public struct ProcInfo: Identifiable, Equatable {
    public let pid: Int32
    public let ppid: Int32
    public let cpu: Double
    public let rssKB: Int
    public let user: String       // user macOS sở hữu tiến trình
    public let path: String

    public init(pid: Int32, ppid: Int32, cpu: Double, rssKB: Int, user: String = "", path: String) {
        self.pid = pid
        self.ppid = ppid
        self.cpu = cpu
        self.rssKB = rssKB
        self.user = user
        self.path = path
    }

    public var id: Int32 { pid }
    public var name: String { (path as NSString).lastPathComponent }
    public var rssBytes: Int64 { Int64(rssKB) * 1024 }
}
