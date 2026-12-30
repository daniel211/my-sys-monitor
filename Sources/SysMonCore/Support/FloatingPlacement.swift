import CoreGraphics

/// Tính vị trí cửa sổ nổi. Toạ độ theo AppKit: gốc ở góc dưới trái, trục y hướng lên.
public enum FloatingPlacement {
    /// Khoảng cách tới mép màn hình khi mở lần đầu.
    public static let margin: CGFloat = 12

    /// Vị trí lần đầu: góc trên bên phải vùng dùng được của màn hình.
    public static func defaultOrigin(size: CGSize, visible: CGRect) -> CGPoint {
        origin(topLeft: CGPoint(x: visible.maxX - size.width - margin, y: visible.maxY - margin),
               size: size, visible: visible)
    }

    /// Giữ nguyên góc trên trái khi nội dung cao lên / thấp đi, nhưng không để cửa sổ lọt ra ngoài màn hình.
    /// Cửa sổ cao hơn màn hình thì ưu tiên thấy phần trên.
    public static func origin(topLeft: CGPoint, size: CGSize, visible: CGRect) -> CGPoint {
        let x = max(min(topLeft.x, visible.maxX - size.width), visible.minX)
        let y = min(max(topLeft.y - size.height, visible.minY), visible.maxY - size.height)
        return CGPoint(x: x, y: y)
    }
}
