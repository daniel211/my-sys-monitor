import Testing
@testable import SysMonCore

struct FmtTests {
    @Test(arguments: [(-3.0, "vừa xong"), (59, "vừa xong"), (300, "5 phút trước"),
                      (7200, "2 giờ trước"), (3 * 86_400, "3 ngày trước")])
    func ago(sec: Double, expected: String) {
        #expect(Fmt.ago(sec) == expected)
    }

    @Test(arguments: [(0.0, "0m 00s"), (65, "1m 05s"), (3599, "59m 59s"), (3600, "1h 00m"), (7380, "2h 03m")])
    func duration(sec: Double, expected: String) {
        #expect(Fmt.duration(sec) == expected)
    }

    @Test(arguments: [(512.0, "512B"), (1_500, "2K"), (1_250_000, "1.2M"), (3_000_000_000, "3.00G")])
    func rate(bps: Double, expected: String) {
        #expect(Fmt.rate(bps) == expected)
    }

    @Test func pctAndGb() {
        #expect(Fmt.pct(42.4) == "42%")
        #expect(Fmt.gb(120_400_000_000) == "120G")
    }

    @Test func snapshotNeedsAttention() {
        var s = Snapshot()
        s.diskTotal = 100; s.diskFree = 50
        #expect(!s.needsAttention)
        s.diskFree = 5
        #expect(s.needsAttention)
    }
}
