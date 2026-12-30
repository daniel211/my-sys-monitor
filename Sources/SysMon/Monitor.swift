import Foundation
import SysMonCore

struct HistoryPoint: Identifiable {
    let id: Int
    let cpu: Double
    let mem: Double
}

/// Lấy mẫu mỗi `interval` giây trên queue nền rồi publish `Snapshot` lên main thread.
/// Mọi sampler / watcher chỉ được dùng trên `queue`.
final class Monitor: ObservableObject {
    @Published var snap = Snapshot()
    @Published var history: [HistoryPoint] = []

    static let historyLength = 90                // 90 x 2s = 3 phút
    let interval: TimeInterval = 2

    private let cpu = CPUSampler()
    private let net = NetSampler()
    private let alerts: ResourceAlerts
    private let jobs: CIJobWatcher
    private let presence: RunnerPresence
    private let repoGuesser = RunnerRepoGuesser()
    private let queue = DispatchQueue(label: "sysmon.sampler", qos: .utility)
    private var timer: Timer?
    private var tick = 0

    init(notifier: NotificationSending = Notifier.shared) {
        alerts = ResourceAlerts(notifier: notifier)
        jobs = CIJobWatcher(notifier: notifier)
        presence = RunnerPresence(notifier: notifier)
        _ = cpu.sample(); _ = net.sample()
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            self?.refresh()
        }
        timer?.tolerance = 0.3
        refresh()
    }

    func forgetRunner(_ id: String) {
        snap.stoppedRunners.removeAll { $0.id == id }
        queue.async { self.presence.forget(id) }
    }

    private func refresh() {
        queue.async { [weak self] in
            guard let self else { return }
            let s = self.sample()
            DispatchQueue.main.async { self.publish(s) }
        }
    }

    /// Chạy trên `queue`.
    private func sample() -> Snapshot {
        var s = Snapshot()
        s.cpu = cpu.sample()
        s.load = SystemStats.load()
        let m = SystemStats.memory()
        s.memUsed = m.used; s.swapUsed = m.swap; s.memPressure = m.pressure
        let d = SystemStats.disk()
        s.diskFree = d.free; s.diskTotal = d.total
        (s.netIn, s.netOut) = net.sample()
        s.thermal = ProcessInfo.processInfo.thermalState
        let procs = ProcessList.read()
        s.topCPU = Array(procs.sorted { $0.cpu > $1.cpu }.prefix(5))
        s.topMem = Array(procs.sorted { $0.rssKB > $1.rssKB }.prefix(5))
        s.runners = RunnerDetector.runners(from: procs)
        alerts.evaluate(s)
        jobs.poll(s.runners)
        s.stoppedRunners = presence.evaluate(s.runners)
        s.offlineRunners = jobs.offlineRunners()
        s.runnerJobs = jobs.jobStatus()
        s.guessedRepos = repoGuesser.update(s.runners, commands: ProcessList.commands)
        return s
    }

    /// Chạy trên main thread.
    private func publish(_ s: Snapshot) {
        snap = s
        tick += 1
        history.append(HistoryPoint(id: tick, cpu: s.cpu, mem: s.memPct))
        if history.count > Self.historyLength { history.removeFirst(history.count - Self.historyLength) }
    }
}
