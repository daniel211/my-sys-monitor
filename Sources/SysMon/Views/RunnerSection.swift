import SwiftUI
import SysMonCore

/// Danh sách CI runner: đã dừng (đỏ) rồi đang chạy.
struct RunnerSection: View {
    let snap: Snapshot
    let forget: (String) -> Void

    var body: some View {
        Text("CI runners").font(.headline)
        if snap.runners.isEmpty && snap.stoppedRunners.isEmpty {
            Text("Không thấy runner nào đang chạy").font(.caption).foregroundStyle(.secondary)
        }
        ForEach(snap.stoppedRunners) { r in
            StoppedRunnerRow(runner: r) { forget(r.id) }
        }
        ForEach(snap.runners) { r in
            RunnerRow(runner: r, offline: snap.offlineRunners[r.root] != nil)
        }
    }
}

private struct StoppedRunnerRow: View {
    let runner: StoppedRunner
    let forget: () -> Void

    var body: some View {
        HStack(alignment: .top) {
            Image(systemName: "xmark.octagon.fill").foregroundStyle(.red)
            VStack(alignment: .leading, spacing: 1) {
                Text(runner.label).font(.caption.bold())
                Text(runner.neverSeen
                     ? "\(runner.kind) • không chạy từ lúc SysMon mở"
                     : "\(runner.kind) • đã dừng lúc \(runner.since.formatted(date: .omitted, time: .shortened))")
                    .font(.caption2).foregroundStyle(.red)
            }
            Spacer()
            Button("Bỏ theo dõi", action: forget)
                .font(.caption2)
                .help("Dùng khi runner này đã được gỡ có chủ đích")
        }
    }
}

private struct RunnerRow: View {
    let runner: RunnerInfo
    let offline: Bool

    var body: some View {
        let r = runner
        HStack(alignment: .top) {
            Image(systemName: r.busy ? "play.circle.fill" : "pause.circle")
                .foregroundStyle(r.busy ? .green : .secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(r.label).font(.caption.bold())
                Text("\(r.kind) • \(r.busy ? "đang chạy job" : "idle") • \(r.procCount) proc"
                     + (r.resultKnown ? "" : " • không biết kết quả job"))
                    .font(.caption2).foregroundStyle(.secondary)
                if offline {
                    Text("Mất kết nối GitHub — không nhận job")
                        .font(.caption2).foregroundStyle(.orange)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 1) {
                Text(Fmt.pct(r.cpu) + " CPU").font(.caption.monospacedDigit())
                Text(Fmt.bytes(r.rssBytes)).font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
    }
}
