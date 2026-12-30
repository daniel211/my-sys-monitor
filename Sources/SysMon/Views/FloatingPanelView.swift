import SwiftUI

/// Nội dung cửa sổ nổi: tài nguyên và CI runner. Bản gọn của `Panel`, không có top tiến trình và cài đặt.
struct FloatingPanelView: View {
    @ObservedObject var mon: Monitor

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HistoryChart(history: mon.history)
            ResourceSection(snap: mon.snap)
            Divider()
            RunnerSection(snap: mon.snap, forget: mon.forgetRunner)
        }
        .padding(12)
        .frame(width: 340)
        .fixedSize(horizontal: false, vertical: true)
    }
}
