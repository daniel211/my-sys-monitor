import Foundation

/// Định dạng số liệu để hiển thị trên menu bar, bảng và thông báo.
public enum Fmt {
    public static func bytes(_ b: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: b, countStyle: .memory)
    }

    public static func gb(_ b: Int64) -> String { String(format: "%.0fG", Double(b) / 1_000_000_000) }

    public static func rate(_ bps: Double) -> String {
        switch bps {
        case ..<1_000: return String(format: "%.0fB", bps)
        case ..<1_000_000: return String(format: "%.0fK", bps / 1_000)
        case ..<1_000_000_000: return String(format: "%.1fM", bps / 1_000_000)
        default: return String(format: "%.2fG", bps / 1_000_000_000)
        }
    }

    public static func pct(_ v: Double) -> String { String(format: "%.0f%%", v) }

    /// "vừa xong", "5 phút trước", "2 giờ trước", "3 ngày trước".
    public static func ago(_ sec: TimeInterval) -> String {
        switch Int(sec) {
        case ..<60: return "vừa xong"
        case ..<3600: return "\(Int(sec) / 60) phút trước"
        case ..<86_400: return "\(Int(sec) / 3600) giờ trước"
        default: return "\(Int(sec) / 86_400) ngày trước"
        }
    }

    /// "4m 05s" hoặc "1h 02m".
    public static func duration(_ sec: TimeInterval) -> String {
        let s = Int(sec.rounded())
        return s >= 3600 ? String(format: "%dh %02dm", s / 3600, (s % 3600) / 60)
                         : String(format: "%dm %02ds", s / 60, s % 60)
    }
}
