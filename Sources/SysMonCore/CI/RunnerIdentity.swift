import Foundation

/// Runner đăng ký cho tài khoản / repo nào, đọc từ `<runner>/.runner` (file này không chứa khoá).
public struct RunnerIdentity: Equatable {
    public let name: String      // tên runner trên GitHub (agentName)
    public let scope: String     // "owner/repo", "org" hoặc "enterprises/ten"
    public let url: URL

    static let maxFileBytes = 64_000

    /// Runner dùng chung cho cả tổ chức chứ không riêng một repo.
    public var isShared: Bool { !scope.contains("/") || scope.hasPrefix("enterprises/") }

    /// nil nếu file bị khoá quyền, không có hoặc sai định dạng.
    public static func read(root: String) -> RunnerIdentity? {
        guard let h = FileHandle(forReadingAtPath: root + "/.runner") else { return nil }
        defer { try? h.close() }
        return parse(h.readData(ofLength: maxFileBytes))
    }

    static func parse(_ data: Data) -> RunnerIdentity? {
        let bom = Data([0xEF, 0xBB, 0xBF])           // runner ghi file kèm BOM
        let json = data.starts(with: bom) ? data.dropFirst(bom.count) : data
        guard let obj = try? JSONSerialization.jsonObject(with: Data(json)) as? [String: Any],
              let raw = obj["gitHubUrl"] as? String,
              let url = URL(string: raw), url.scheme == "https", url.host != nil else { return nil }
        let scope = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard scope.range(of: "^[A-Za-z0-9_.-]+(/[A-Za-z0-9_.-]+)?$", options: .regularExpression) != nil
        else { return nil }
        return RunnerIdentity(name: obj["agentName"] as? String ?? "", scope: scope, url: url)
    }
}
