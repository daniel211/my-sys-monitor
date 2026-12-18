import Darwin
import Foundation

/// Tốc độ mạng (bytes/s), tính từ chênh lệch bộ đếm giữa hai lần gọi `sample()`.
public final class NetSampler {
    private var prev: [String: (UInt32, UInt32)] = [:]
    private var prevTime: Date?

    public init() {}

    /// Trả về (in, out) bytes/s, chỉ tính các interface vật lý en* để tránh đếm trùng VPN/bridge.
    public func sample() -> (Double, Double) {
        var ifap: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifap) == 0 else { return (0, 0) }
        defer { freeifaddrs(ifap) }

        var cur: [String: (UInt32, UInt32)] = [:]
        var p = ifap
        while let ifa = p?.pointee {
            defer { p = ifa.ifa_next }
            guard let addr = ifa.ifa_addr, addr.pointee.sa_family == UInt8(AF_LINK),
                  let data = ifa.ifa_data else { continue }
            let name = String(cString: ifa.ifa_name)
            guard name.hasPrefix("en") else { continue }
            let d = data.assumingMemoryBound(to: if_data.self).pointee
            cur[name] = (d.ifi_ibytes, d.ifi_obytes)
        }

        let now = Date()
        defer { prev = cur; prevTime = now }
        guard let prevTime, now.timeIntervalSince(prevTime) > 0 else { return (0, 0) }
        var dIn: UInt64 = 0, dOut: UInt64 = 0
        for (name, v) in cur {
            guard let o = prev[name] else { continue }
            dIn += UInt64(v.0 &- o.0)      // &- xử lý tràn bộ đếm 32-bit
            dOut += UInt64(v.1 &- o.1)
        }
        let dt = now.timeIntervalSince(prevTime)
        return (Double(dIn) / dt, Double(dOut) / dt)
    }
}
