# Đóng góp cho SysMon

## Chuẩn bị

- macOS 14 trở lên, Xcode 16 trở lên (hoặc Command Line Tools có Swift 6)
- `swift test` chạy test, `./build.sh` build `build/SysMon.app`
- Mở `Package.swift` bằng Xcode nếu muốn dùng IDE (scheme `SysMon` để chạy app, `SysMonCoreTests` để chạy test)

## Cấu trúc

```
Package.swift
Sources/
  SysMonCore/            Logic thuần, không import SwiftUI/AppKit → test được
    Models/              ProcInfo, RunnerInfo (+ RunnerKind, StoppedRunner), Snapshot
    Sampling/            CPUSampler, NetSampler, SystemStats (RAM/disk/load), ProcessList (ps)
    CI/                  RunnerDetector, RunnerIdentity (.runner), RunnerRepoGuesser, RunnerRowText,
                         RunnerLogParser, RunnerLogFiles, CIJobWatcher, RunnerJobStatus,
                         RunnerPresence, CIJobLinks
    Alerts/              ResourceAlerts (ngưỡng + cooldown cảnh báo tài nguyên)
    Support/             Fmt, PrefKey/Prefs, NotificationSending, FloatingPlacement
  SysMon/                App menu bar
    SysMonApp.swift      @main, tuỳ chọn dòng lệnh
    Monitor.swift        Lấy mẫu mỗi 2s trên queue nền, publish Snapshot lên main
    Notifier.swift       UserNotifications + mở link khi bấm thông báo CI
    FloatingPanelController.swift  Cửa sổ nổi luôn hiển thị (NSPanel)
    Views/               MenuLabel, Panel, FloatingPanelView và các section con
Tests/SysMonCoreTests/   Swift Testing; Fixtures/ chứa log mẫu của runner
Resources/               Info.plist, AppIcon.icns (build.sh chép vào .app)
scripts/make_icon.py     Vẽ lại icon
```

Luồng dữ liệu mỗi 2 giây:

```
Monitor.sample()  (queue nền)
  ├─ CPUSampler / NetSampler / SystemStats / ProcessList  → Snapshot
  ├─ RunnerDetector.runners(from: procs)                  → snapshot.runners
  ├─ ResourceAlerts.evaluate(snapshot)                    → thông báo disk/CPU/RAM/nhiệt
  ├─ CIJobWatcher.poll(runners)                           → đọc _diag/Runner_*.log → thông báo job, mất kết nối
  ├─ RunnerPresence.evaluate(runners)                     → runner đã dừng
  └─ RunnerRepoGuesser.update(runners)                    → đoán repo khi không đọc được .runner
Monitor.publish()  (main) → SwiftUI views
```

## Quy ước

- **Logic mới đặt trong `SysMonCore`**, View chỉ hiển thị. Nếu cần gì từ UI (UserDefaults, thông báo) thì inject qua tham số
  (`NotificationSending`, closure `enabled`) như `ResourceAlerts`, `CIJobWatcher`, `RunnerPresence`.
- **Hàm nhận `now: Date`** thay vì gọi `Date()` bên trong, để test điều khiển được thời gian.
- **Sampler/watcher chỉ chạy trên queue của `Monitor`**; không gọi chúng từ View.
- **Key UserDefaults** khai báo trong `PrefKey`. Không đổi tên key hoặc `RunnerKind.rawValue`
  (đang là một phần id lưu trong `knownRunners`) nếu không có migration.
- **Ngưỡng / thời gian chờ** để thành `static let` ở đầu class liên quan, không viết số trực tiếp trong logic.
- **Mỗi file một trách nhiệm**, khoảng dưới 200 dòng. View lớn thì tách section con.
- Comment và chuỗi hiển thị viết tiếng Việt có dấu.
- Dữ liệu đọc từ log/tiến trình là không tin cậy: kiểm tra chặt trước khi ghép URL hoặc mở file (xem `CIJobLinks.webURL`).
  Gọi tiến trình ngoài chỉ với tham số cố định.

## Thêm một loại runner mới

1. Thêm case vào `RunnerKind` và tên tiến trình trong `RunnerKind.detect(processName:)`.
2. Nếu cách xác định "đang chạy job" khác (mặc định: có tiến trình con), sửa trong `RunnerDetector.runners(from:)`.
3. Thêm test vào `RunnerDetectorTests`.

## Sửa cách đọc log GitHub Actions

Thêm dòng log thật vào `Tests/SysMonCoreTests/Fixtures/Runner_sample.log` (bỏ thông tin nhạy cảm),
viết test trong `RunnerLogParserTests` trước, rồi sửa `RunnerLogParser`.

## Trước khi gửi MR/PR

```bash
swift test
./build.sh
```

Chạy thử `build/SysMon.app` và mở bảng trên menu bar nếu có sửa UI.
