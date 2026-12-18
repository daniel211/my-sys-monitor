import Charts
import SwiftUI

/// Biểu đồ CPU / RAM 3 phút gần nhất.
struct HistoryChart: View {
    let history: [HistoryPoint]

    var body: some View {
        Chart(history) { p in
            LineMark(x: .value("t", p.id), y: .value("%", p.cpu), series: .value("k", "CPU"))
                .foregroundStyle(.blue)
            LineMark(x: .value("t", p.id), y: .value("%", p.mem), series: .value("k", "RAM"))
                .foregroundStyle(.purple)
        }
        .chartYScale(domain: 0...100)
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
