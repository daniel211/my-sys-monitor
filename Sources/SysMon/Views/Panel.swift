import SwiftUI

/// Bảng chi tiết khi bấm vào SysMon trên menu bar.
struct Panel: View {
    @ObservedObject var mon: Monitor

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HistoryChart(history: mon.history)
            ResourceSection(snap: mon.snap)
            Divider()
            RunnerSection(snap: mon.snap, forget: mon.forgetRunner)
            Divider()
            ProcessSection(snap: mon.snap)
            Divider()
            SettingsSection()
        }
        .padding(14)
        .frame(width: 380)
    }
}
