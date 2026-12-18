import Charts
import SwiftUI

/// Biểu đồ CPU / RAM 3 phút gần nhất.
struct HistoryChart: View {
    let history: [HistoryPoint]

    /// Mép phải là điểm mới nhất, mép trái lùi đúng `historyLength - 1` điểm,
    /// nên khi chưa đủ 3 phút đường vẽ sẽ bắt đầu từ bên phải và lan dần sang trái.
    private var xDomain: ClosedRange<Int> {
        let last = history.last?.id ?? 0
        return (last - Monitor.historyLength + 1)...max(last, 1)
    }

    var body: some View {
        Chart(history) { p in
            LineMark(x: .value("t", p.id), y: .value("%", p.cpu), series: .value("k", "CPU"))
                .foregroundStyle(.blue)
            LineMark(x: .value("t", p.id), y: .value("%", p.mem), series: .value("k", "RAM"))
                .foregroundStyle(.purple)
        }
        .chartYScale(domain: 0...100)
        // Cố định trục X theo cửa sổ `historyLength` điểm gần nhất. Không đặt thì Swift Charts
        // tự kéo miền về 0, mà `id` tăng mãi nên đường bị dồn vào góc phải.
        .chartXScale(domain: xDomain)
        .chartXAxis(.hidden)
        .chartYAxis { AxisMarks(values: [0, 50, 100]) }
        .frame(height: 70)

        HStack(spacing: 12) {
            Label("CPU", systemImage: "circle.fill").foregroundStyle(.blue)
            Label("RAM", systemImage: "circle.fill").foregroundStyle(.purple)
            Spacer()
            Text("3 phút gần nhất").foregroundStyle(.secondary)
        }
        .font(.caption2)
    }
}
