import Foundation

/// Job thuộc repo / workflow / nhánh nào, đọc từ log Worker.
public struct CIJobDetails: Equatable {
    public let repository: String
    public let workflow: String
    public let branch: String

    static func read(root: String, jobStart: Date) -> CIJobDetails? {
        // Log Worker được tạo ngay sau khi job bắt đầu; file cũ hơn là của job trước.
        guard let log = CIJobLinks.workerLog(diag: root + "/_diag", near: jobStart, notBefore: jobStart - 5),
              let text = CIJobLinks.head(of: log) else { return nil }
        return parse(text)
    }

    /// nil nếu log chưa ghi đủ (job vừa bắt đầu).
    static func parse(_ text: String) -> CIJobDetails? {
        guard let repo = string("repository", in: text), let ref = string("ref_name", in: text) else { return nil }
        let head = string("head_ref", in: text) ?? ""    // chỉ có giá trị khi job chạy cho pull request
        return CIJobDetails(repository: repo, workflow: string("workflow", in: text) ?? "",
                            branch: head.isEmpty ? ref : head)
    }

    /// Khác `CIJobLinks.field`: giữ được chuỗi rỗng và chuỗi có dấu cách.
    private static func string(_ key: String, in text: String) -> String? {
        let pattern = "\"k\":\\s*\"" + NSRegularExpression.escapedPattern(for: key)
            + "\",\\s*\"v\":\\s*(\"(?:[^\"\\\\]|\\\\.)*\")"
        guard let r = text.range(of: pattern, options: .regularExpression),
              let q = text[r].range(of: "\"v\":") else { return nil }
        let literal = text[r][q.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
        return try? JSONDecoder().decode(String.self, from: Data(literal.utf8))
    }
}

/// Job đang chạy và job gần nhất của một runner GitHub Actions.
public struct RunnerJobStatus: Equatable {
    static let maxDetailTries = 15                   // 15 lần poll x 2s; quá thì thôi không đọc log Worker nữa

    public struct Running: Equatable {
        public let name: String
        public let start: Date
        public internal(set) var details: CIJobDetails?
        var tries = 0
    }

    public struct Finished: Equatable {
        public let name: String
        public let result: String
        public let end: Date
    }

    public internal(set) var current: Running?
    public internal(set) var last: Finished?

    init(current: Running? = nil, last: Finished? = nil) {
        self.current = current
        self.last = last
    }

    mutating func started(_ name: String, at time: Date) {
        current = Running(name: name, start: time)
    }

    mutating func completed(_ name: String, result: String, at time: Date) {
        current = nil
        last = Finished(name: name, result: result, end: time)
    }

    mutating func loadDetails(root: String) {
        guard var c = current, c.details == nil, c.tries < Self.maxDetailTries else { return }
        c.tries += 1
        c.details = CIJobDetails.read(root: root, jobStart: c.start)
        current = c
    }
}
