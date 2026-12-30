import SwiftUI

func levelColor(_ pct: Double, warn: Double = 70, crit: Double = 90) -> Color {
    pct >= crit ? .red : pct >= warn ? .orange : .green
}

/// Tiêu đề + giá trị + thanh phần trăm.
struct Bar: View {
    let title: String
    let value: String
    let pct: Double
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text(value).font(.caption.monospacedDigit())
            }
            ProgressView(value: min(max(pct, 0), 100), total: 100)
                .progressViewStyle(LevelBarStyle(color: color))
        }
    }
}

/// Thanh phần trăm tự vẽ: thanh mặc định của macOS bị tô xám khi cửa sổ không có focus,
/// làm mất màu mức tải trên cửa sổ nổi.
private struct LevelBarStyle: ProgressViewStyle {
    let color: Color

    func makeBody(configuration: Configuration) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule().fill(color)
                    .frame(width: geo.size.width * (configuration.fractionCompleted ?? 0))
            }
        }
        .frame(height: 6)
    }
}

/// Một dòng tên tiến trình + giá trị.
struct ProcRow: View {
    let name: String
    let value: String

    var body: some View {
        HStack {
            Text(name).lineLimit(1).truncationMode(.middle)
            Spacer()
            Text(value).monospacedDigit().foregroundStyle(.secondary)
        }
        .font(.caption)
    }
}
