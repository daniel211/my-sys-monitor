import Foundation

/// Toàn bộ số liệu của một lần lấy mẫu (mỗi 2 giây).
public struct Snapshot {
    public var cpu: Double = 0
    public var load: (Double, Double, Double) = (0, 0, 0)
    public var cores = ProcessInfo.processInfo.activeProcessorCount
    public var memUsed: UInt64 = 0
    public var memTotal: UInt64 = ProcessInfo.processInfo.physicalMemory
    public var memPressure: Int32 = 1       // 1 normal, 2 warn, 4 critical
    public var swapUsed: UInt64 = 0
    public var diskFree: Int64 = 0
    public var diskTotal: Int64 = 0
    public var netIn: Double = 0            // bytes/s
    public var netOut: Double = 0
    public var thermal: ProcessInfo.ThermalState = .nominal
    public var topCPU: [ProcInfo] = []
    public var topMem: [ProcInfo] = []
    public var runners: [RunnerInfo] = []
    public var stoppedRunners: [StoppedRunner] = []
    public var offlineRunners: [String: String] = [:]   // root -> lý do mất kết nối GitHub
    public var runnerJobs: [String: RunnerJobStatus] = [:]   // root -> job đang chạy / gần nhất
    public var guessedRepos: [String: String] = [:]     // root -> repo đoán được khi không đọc được `.runner`

    public init() {}

    public var memPct: Double { memTotal == 0 ? 0 : Double(memUsed) / Double(memTotal) * 100 }
    public var diskFreePct: Double { diskTotal == 0 ? 0 : Double(diskFree) / Double(diskTotal) * 100 }
    public var ciBusy: Int { runners.filter(\.busy).count }

    /// Máy đang ở trạng thái cần chú ý (hiện ⚠︎ trên menu bar).
    public var needsAttention: Bool {
        diskFreePct < ResourceAlerts.diskWarnPct || memPressure >= 4
            || thermal == .serious || thermal == .critical
    }
}
