import SwiftUI
import SysMonCore

/// Top 5 tiến trình theo CPU và RAM.
struct ProcessSection: View {
    let snap: Snapshot

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Top CPU").font(.caption.bold())
                ForEach(snap.topCPU) { p in ProcRow(name: p.name, value: Fmt.pct(p.cpu)) }
            }
            VStack(alignment: .leading, spacing: 3) {
                Text("Top RAM").font(.caption.bold())
                ForEach(snap.topMem) { p in ProcRow(name: p.name, value: Fmt.bytes(p.rssBytes)) }
            }
        }
    }
}
