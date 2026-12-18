import SwiftUI
import SysMonCore

/// Chữ hiện trên menu bar, VD: `▶CI1 C23% M71% D120G ↓1.2M ↑30K`
struct MenuLabel: View {
    @ObservedObject var mon: Monitor
    @AppStorage(PrefKey.showCPU) var showCPU = true
    @AppStorage(PrefKey.showMem) var showMem = true
    @AppStorage(PrefKey.showDisk) var showDisk = true
    @AppStorage(PrefKey.showNet) var showNet = true
    @AppStorage(PrefKey.showCI) var showCI = true

    var text: String {
        let s = mon.snap
        var parts: [String] = []
        if showCI, !s.stoppedRunners.isEmpty { parts.append("⛔CI") }
        else if showCI, !s.offlineRunners.isEmpty { parts.append("📡CI") }
        else if showCI, !s.runners.isEmpty { parts.append(s.ciBusy > 0 ? "▶CI\(s.ciBusy)" : "CI") }
        if showCPU { parts.append("C" + Fmt.pct(s.cpu)) }
        if showMem { parts.append("M" + Fmt.pct(s.memPct)) }
        if showDisk { parts.append("D" + Fmt.gb(s.diskFree)) }
        if showNet { parts.append("↓" + Fmt.rate(s.netIn) + " ↑" + Fmt.rate(s.netOut)) }
        if parts.isEmpty { parts.append("SysMon") }
        return (s.needsAttention ? "⚠︎ " : "") + parts.joined(separator: " ")
    }

    var body: some View {
        Text(text).monospacedDigit()
    }
}
