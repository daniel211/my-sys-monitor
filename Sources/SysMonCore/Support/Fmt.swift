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

    /// "4m 05s" hoặc "1h 02m".
    public static func duration(_ sec: TimeInterval) -> String {
        let s = Int(sec.rounded())
        return s >= 3600 ? String(format: "%dh %02dm", s / 3600, (s % 3600) / 60)
                         : String(format: "%dm %02ds", s / 60, s % 60)
    }
}
