import Darwin

/// %CPU toàn máy, tính từ chênh lệch tick giữa hai lần gọi `sample()`.
/// Lần gọi đầu tiên luôn trả về 0.
public final class CPUSampler {
    private var prev: [UInt32] = []

    public init() {}

    public func sample() -> Double {
        var cpuCount: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO,
                                  &cpuCount, &info, &infoCount) == KERN_SUCCESS,
              let info else { return 0 }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info),
                          vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride))
        }
        let cur = (0..<Int(infoCount)).map { UInt32(bitPattern: info[$0]) }
        defer { prev = cur }
        guard prev.count == cur.count else { return 0 }

        var busy: UInt64 = 0, total: UInt64 = 0
        let stride = Int(CPU_STATE_MAX)
        for c in 0..<Int(cpuCount) {
            let b = c * stride
            let user = UInt64(cur[b + Int(CPU_STATE_USER)] &- prev[b + Int(CPU_STATE_USER)])
            let sys  = UInt64(cur[b + Int(CPU_STATE_SYSTEM)] &- prev[b + Int(CPU_STATE_SYSTEM)])
            let nice = UInt64(cur[b + Int(CPU_STATE_NICE)] &- prev[b + Int(CPU_STATE_NICE)])
            let idle = UInt64(cur[b + Int(CPU_STATE_IDLE)] &- prev[b + Int(CPU_STATE_IDLE)])
            busy += user + sys + nice
            total += user + sys + nice + idle
        }
        return total == 0 ? 0 : Double(busy) / Double(total) * 100
    }
}
