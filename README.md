<p align="center"><img src="icon-preview.png" width="128" alt="SysMon"></p>

# SysMon — menu bar monitor cho macOS

App menu bar nhỏ theo dõi máy Mac đang chạy CI runner: CPU, RAM, ổ đĩa, mạng, nhiệt độ và trạng thái các runner CI. Là một Swift Package nhỏ, build bằng `swift build`, không cần Xcode project.

Ví dụ trên menu bar: `▶CI1 C23% M71% D120G ↓1.2M ↑30K`

## Tính năng

- **Menu bar:** CPU, RAM, dung lượng ổ đĩa còn trống, tốc độ mạng, trạng thái CI (chọn mục hiển thị trong bảng).
- **Bảng chi tiết:** biểu đồ CPU/RAM 3 phút, load average, nhiệt độ, swap, top 5 tiến trình theo CPU và RAM, tài nguyên mà từng runner đang dùng (cộng dồn cả cây tiến trình của job).
- **Tự tìm runner** theo tên tiến trình: GitHub Actions (`Runner.Listener`), GitLab Runner, Buildkite.
- **Thông báo:**
  - Ổ đĩa sắp đầy (< 10% hoặc < 15 GB), CPU quá tải (> 90% trong 1 phút), RAM quá tải (memory pressure), máy quá nóng (đang giảm hiệu năng).
  - Job CI bắt đầu / thành công / lỗi / bị huỷ, kèm thời gian chạy. Bấm vào thông báo để mở trang job trên GitHub hoặc log trên máy.
  - Runner bị dừng (quá 30 giây), không lên sau khi khởi động máy, chạy lại.
  - Runner mất kết nối GitHub (quá 60 giây) và kết nối lại.
- **Mở cùng macOS.**

Với GitHub Actions, tên job, kết quả và trạng thái kết nối được đọc từ `<runner>/_diag/Runner_*.log`, không cần token GitHub. Nếu không đọc được log, SysMon chuyển sang dò tiến trình và chỉ báo job bắt đầu / kết thúc.

## Yêu cầu

- macOS 14 trở lên
- Xcode hoặc Command Line Tools (có `swiftc`)

## Build và cài

```bash
./build.sh            # hoặc ./build.sh --test để chạy test trước
cp -R build/SysMon.app /Applications/
open /Applications/SysMon.app
```

Lần đầu mở, cho phép thông báo khi macOS hỏi. Để tự mở cùng macOS, bấm vào SysMon trên menu bar và tick **Mở cùng macOS**, hoặc:

```bash
open -a /Applications/SysMon.app --args --enable-login-item
```

App được ký ad-hoc. Nếu copy app đã build sang máy khác và macOS chặn, bấm chuột phải → Open, hoặc chạy `xattr -dr com.apple.quarantine /Applications/SysMon.app`. Build lại trên chính máy đó cũng tránh được việc này (và cần thiết với Mac Intel).

## Tuỳ chọn dòng lệnh

| Tuỳ chọn | Tác dụng |
|---|---|
| `--enable-login-item` | Bật mở cùng macOS |
| `--disable-login-item` | Tắt mở cùng macOS |
| `--test-notification` | Gửi một thông báo thử |

## Cho phép đọc log runner

Nếu runner chạy dưới user khác và log bị khoá quyền, cấp quyền đọc riêng thư mục `_diag` (không mở quyền cho `.credentials`, `.runner`):

```bash
sudo chmod -R o+rX /Users/<user-runner>/actions-runner/_diag
```

## Icon

`scripts/make_icon.py` vẽ lại `Resources/AppIcon.icns` (cần Pillow): `python3 scripts/make_icon.py`, rồi build lại app.

## Phát triển

```bash
swift test       # chạy test
open Package.swift   # mở bằng Xcode
```

Cấu trúc code và quy ước: xem [CONTRIBUTING.md](CONTRIBUTING.md).

## Giới hạn

- Không hiển thị nhiệt độ °C: macOS không có API công khai, SysMon dùng trạng thái nhiệt của hệ thống.
- Runner chạy trong Docker/VM: chỉ thấy runner đang chạy, không thấy job.
- Mất kết nối GitHub chỉ phát hiện được khi runner ghi lỗi vào log. Runner có thể tự kết nối lại mà không ghi gì, nên SysMon coi là đã kết nối lại sau 5 phút không có lỗi mới.
