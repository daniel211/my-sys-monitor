import SwiftUI
import SysMonCore

/// CPU, RAM, Disk, Network.
struct ResourceSection: View {
    let snap: Snapshot

    private var pressureText: String {
        switch snap.memPressure {
        case 4: return "critical"
        case 2: return "warning"
        default: return "normal"
        }
    }

    private var thermalText: String {
        switch snap.thermal {
        case .nominal: return "bình thường"
        case .fair: return "hơi nóng"
        case .serious: return "nóng — đang throttle"
        case .critical: return "rất nóng"
        @unknown default: return "?"
        }
    }

    var body: some View {
        let s = snap
        Bar(title: "CPU (\(s.cores) core)", value: Fmt.pct(s.cpu), pct: s.cpu, color: levelColor(s.cpu))
        Text(String(format: "Load avg: %.2f  %.2f  %.2f   •   Nhiệt: %@", s.load.0, s.load.1, s.load.2, thermalText))
            .font(.caption2).foregroundStyle(.secondary)

        Bar(title: "RAM — pressure: \(pressureText)",
            value: "\(Fmt.bytes(Int64(s.memUsed))) / \(Fmt.bytes(Int64(s.memTotal)))",
            pct: s.memPct,
            color: s.memPressure >= 4 ? .red : s.memPressure >= 2 ? .orange : .green)
        if s.swapUsed > 0 {
            Text("Swap đang dùng: \(Fmt.bytes(Int64(s.swapUsed)))").font(.caption2).foregroundStyle(.secondary)
        }

        Bar(title: "Disk / — còn trống \(Fmt.pct(s.diskFreePct))",
            value: "\(Fmt.bytes(s.diskFree)) trống / \(Fmt.bytes(s.diskTotal))",
            pct: 100 - s.diskFreePct,
            color: levelColor(100 - s.diskFreePct, warn: 80, crit: 90))

        HStack {
            Text("Network").font(.caption).foregroundStyle(.secondary)
            Spacer()
            Text("↓ \(Fmt.rate(s.netIn))/s   ↑ \(Fmt.rate(s.netOut))/s").font(.caption.monospacedDigit())
        }
    }
}
