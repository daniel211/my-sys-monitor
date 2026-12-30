// SysMon — menu bar monitor cho macOS: CPU, RAM, Disk, Network, CI runner.
// Build: ./build.sh   •   Test: swift test
import ServiceManagement
import SwiftUI

@main
struct SysMonApp: App {
    @StateObject private var mon: Monitor
    private let floatingPanel: FloatingPanelController

    init() {
        Notifier.shared.setup()
        let monitor = Monitor()
        _mon = StateObject(wrappedValue: monitor)
        floatingPanel = FloatingPanelController(mon: monitor)
        Self.handleCommandLine(CommandLine.arguments)
    }

    /// Bật/tắt "Mở cùng macOS" từ dòng lệnh:
    ///   open -a /Applications/SysMon.app --args --enable-login-item
    private static func handleCommandLine(_ args: [String]) {
        do {
            if args.contains("--enable-login-item") { try SMAppService.mainApp.register() }
            if args.contains("--disable-login-item") { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("SysMon login item: \(error.localizedDescription)")
        }
        if args.contains("--test-notification") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                Notifier.shared.send("SysMon", "Thông báo đang hoạt động ✅")
            }
        }
        if args.contains("--enable-login-item") || args.contains("--disable-login-item") {
            NSLog("SysMon login item status: \(SMAppService.mainApp.status.rawValue)")
        }
    }

    var body: some Scene {
        MenuBarExtra {
            Panel(mon: mon)
        } label: {
            MenuLabel(mon: mon)
        }
        .menuBarExtraStyle(.window)
    }
}
