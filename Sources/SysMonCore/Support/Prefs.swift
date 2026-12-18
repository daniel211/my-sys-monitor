import Foundation

/// Key UserDefaults dùng chung cho `@AppStorage` (UI) và `Prefs` (logic).
/// Đổi tên key sẽ làm mất lựa chọn cũ của người dùng.
public enum PrefKey {
    public static let showCPU = "showCPU"
    public static let showMem = "showMem"
    public static let showDisk = "showDisk"
    public static let showNet = "showNet"
    public static let showCI = "showCI"
    public static let notifyResource = "notifyResource"
    public static let notifyCI = "notifyCI"
}

/// Đọc tuỳ chọn từ code không phải View. Mặc định đều bật.
public enum Prefs {
    private static func bool(_ k: String) -> Bool { UserDefaults.standard.object(forKey: k) as? Bool ?? true }
    public static var notifyResource: Bool { bool(PrefKey.notifyResource) }
    public static var notifyCI: Bool { bool(PrefKey.notifyCI) }
}
