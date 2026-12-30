import ServiceManagement
import SwiftUI
import SysMonCore

/// Tuỳ chọn hiển thị, thông báo, mở cùng macOS, thoát.
struct SettingsSection: View {
    @AppStorage(PrefKey.showCPU) var showCPU = true
    @AppStorage(PrefKey.showMem) var showMem = true
    @AppStorage(PrefKey.showDisk) var showDisk = true
    @AppStorage(PrefKey.showNet) var showNet = true
    @AppStorage(PrefKey.showCI) var showCI = true
    @AppStorage(PrefKey.notifyResource) var notifyResource = true
    @AppStorage(PrefKey.notifyCI) var notifyCI = true
    @AppStorage(PrefKey.showFloatingPanel) var showFloatingPanel = false
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Text("Hiện trên menu bar").font(.caption).foregroundStyle(.secondary)
        HStack {
            Toggle("CI", isOn: $showCI)
            Toggle("CPU", isOn: $showCPU)
            Toggle("RAM", isOn: $showMem)
            Toggle("Disk", isOn: $showDisk)
            Toggle("Net", isOn: $showNet)
        }
        .toggleStyle(.checkbox).font(.caption)

        Toggle("Cửa sổ nổi luôn hiển thị", isOn: $showFloatingPanel)
            .toggleStyle(.checkbox).font(.caption)
            .help("Mở một cửa sổ nhỏ luôn nằm trên các app khác, không cần bấm vào menu bar")

        Text("Thông báo").font(.caption).foregroundStyle(.secondary)
        HStack {
            Toggle("Disk / CPU / RAM / Nhiệt", isOn: $notifyResource)
            Toggle("CI", isOn: $notifyCI)
            Spacer()
            Button("Gửi thử") {
                Notifier.shared.send("SysMon", "Thông báo đang hoạt động ✅")
            }
        }
        .toggleStyle(.checkbox).font(.caption)

        HStack {
            Toggle("Mở cùng macOS", isOn: $launchAtLogin)
                .toggleStyle(.checkbox).font(.caption)
                .onChange(of: launchAtLogin) { _, on in setLaunchAtLogin(on) }
            Spacer()
            Button("Activity Monitor") {
                NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
            }
            Button("Thoát") { NSApp.terminate(nil) }
        }
        .font(.caption)
        if let loginError {
            Text(loginError).font(.caption2).foregroundStyle(.red)
        }
    }

    private func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = error.localizedDescription
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}
