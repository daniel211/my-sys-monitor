import Foundation
import Testing
@testable import SysMonCore

struct ResourceAlertsTests {
    private let t0 = Date(timeIntervalSince1970: 1_000_000)

    private func snap(diskFree: Int64 = 500_000_000_000, cpu: Double = 10, pressure: Int32 = 1,
                      thermal: ProcessInfo.ThermalState = .nominal) -> Snapshot {
        var s = Snapshot()
        s.diskTotal = 1_000_000_000_000
        s.diskFree = diskFree
        s.cpu = cpu
        s.memPressure = pressure
        s.thermal = thermal
        return s
    }

    @Test func diskLowNotifiesOnceUntilCooldown() {
        let n = RecordingNotifier()
        let a = ResourceAlerts(notifier: n, enabled: { true })
        let low = snap(diskFree: 10_000_000_000)
        a.evaluate(low, now: t0)
        a.evaluate(low, now: t0 + 60)
        #expect(n.titles == ["💾 Ổ đĩa sắp đầy"])
        a.evaluate(low, now: t0 + ResourceAlerts.diskCooldown + 1)
        #expect(n.sent.count == 2)
    }

    @Test func diskRecoversThenAlertsAgain() {
        let n = RecordingNotifier()
        let a = ResourceAlerts(notifier: n, enabled: { true })
        a.evaluate(snap(diskFree: 10_000_000_000), now: t0)
        a.evaluate(snap(), now: t0 + 10)               // dọn đĩa xong
        a.evaluate(snap(diskFree: 10_000_000_000), now: t0 + 20)
        #expect(n.sent.count == 2)
    }

    @Test func cpuNeedsFullWindowAboveThreshold() {
        let n = RecordingNotifier()
        let a = ResourceAlerts(notifier: n, enabled: { true })
        for i in 0..<(ResourceAlerts.cpuWindow - 1) { a.evaluate(snap(cpu: 99), now: t0 + Double(i) * 2) }
        #expect(n.sent.isEmpty)
        a.evaluate(snap(cpu: 99), now: t0 + 60)
        #expect(n.titles == ["🔥 CPU quá tải"])
    }

    @Test func memoryCriticalImmediateWarningAfterDuration() {
        let n = RecordingNotifier()
        let a = ResourceAlerts(notifier: n, enabled: { true })
        a.evaluate(snap(pressure: 2), now: t0)
        a.evaluate(snap(pressure: 2), now: t0 + 30)
        #expect(n.sent.isEmpty)
        a.evaluate(snap(pressure: 2), now: t0 + ResourceAlerts.memWarnDuration)
        #expect(n.titles == ["🧠 RAM đang căng (warning)"])

        let n2 = RecordingNotifier()
        ResourceAlerts(notifier: n2, enabled: { true }).evaluate(snap(pressure: 4), now: t0)
        #expect(n2.titles == ["🧠 RAM quá tải (critical)"])
    }

    @Test func thermal() {
        let n = RecordingNotifier()
        let a = ResourceAlerts(notifier: n, enabled: { true })
        a.evaluate(snap(thermal: .serious), now: t0)
        a.evaluate(snap(thermal: .serious), now: t0 + 2)
        #expect(n.titles == ["🌡️ Máy đang nóng — giảm hiệu năng"])
    }

    @Test func disabledSendsNothing() {
        let n = RecordingNotifier()
        let a = ResourceAlerts(notifier: n, enabled: { false })
        a.evaluate(snap(diskFree: 1, pressure: 4, thermal: .critical), now: t0)
        #expect(n.sent.isEmpty)
    }
}
