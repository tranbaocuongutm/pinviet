<a href="https://ceestudio.app/vi/pinviet/"><img src="assets/banner.svg" alt="PinViet: gõ tiếng Trung, hiểu bằng tiếng Việt. Dự án của ceestudio.app" width="100%"></a>

# PinViet

[![Dựng và phát hành](https://github.com/tranbaocuongutm/pinviet/actions/workflows/build.yml/badge.svg)](https://github.com/tranbaocuongutm/pinviet/actions/workflows/build.yml) [![Bản mới nhất](https://img.shields.io/github/v/release/tranbaocuongutm/pinviet?label=b%E1%BA%A3n%20m%E1%BB%9Bi)](https://github.com/tranbaocuongutm/pinviet/releases/latest) [![MIT](https://img.shields.io/badge/m%C3%A3%20ngu%E1%BB%93n-MIT-12936A)](LICENSE)

**[Tải về](https://github.com/tranbaocuongutm/pinviet/releases/latest)** · [Cài đặt](#cài-đặt) · [Báo câu gõ sai](https://github.com/tranbaocuongutm/pinviet/issues/new/choose) · [Đóng góp](CONTRIBUTING.md) · [ceestudio.app/pinviet](https://ceestudio.app/vi/pinviet/)

*PinViet is an open-source pinyin input method for Vietnamese speakers: type Chinese, see short Vietnamese meanings, grammar hints and predictions at the caret. Rust core, native keyboards for macOS, Windows, Android and iOS.*

Bộ gõ pinyin mã nguồn mở cho người Việt trên macOS, Windows, Android và iPhone: vừa gõ tiếng Trung, vừa học. Đây là bàn phím hệ thống, dùng được trong mọi ứng dụng và xuất chữ Unicode. Mỗi ô gợi ý có chữ Hán, pinyin có dấu và nghĩa tiếng Việt ngắn.

## Làm được gì

| | Ví dụ |
|---|---|
| Gõ cả câu, hiện nghĩa từng từ | `woaiyuenan` → 我爱越南, "tôi · yêu · Việt Nam" |
| Sửa từ giữa câu | chọn ô 我爱 rồi gõ tiếp phần sau |
| Hiểu ngữ cảnh | sau 我想, `he` ra 喝 (uống) trước 和 (và) |
| Đoán từ kế tiếp | 我想喝 → 茶, 水, 咖啡 |
| Sửa lỗi người Việt hay mắc | 我学习中文在越南 → nơi chốn đứng trước động từ |
| Bỏ qua lẫn z/zh, c/ch, s/sh và chỉ âm chuẩn | `zongguo` → 中国, "Âm chuẩn là zhōng guó" |
| Gõ liền mạch, không phải chọn (macOS) | chữ Hán hiện thẳng tại con trỏ, dấu câu hoặc Enter tự xác nhận |
| Đoán tiếp ngay khi đang gõ (macOS) | 我想喝 kèm …茶, …水, …咖啡; dấu cách nhận từ đoán |
| Dịch Việt → Trung (macOS 26 trở lên) | chạm Shift phải, gõ `tooi muoons uoongs caf phee` rồi Enter → 我想喝咖啡; dịch ngay trên máy, không dịch được thì ghép tạm từ từ điển |
| Văn phong dịch (macOS) | ↑ ↓ đổi giữa chuẩn, thân mật, lịch sự, công việc |
| Chấm đoạn văn (macOS) | bôi đen chữ Hán → xem từng câu, chỗ sai in đậm, lý do, Enter để sửa; nhớ lỗi hay gặp |
| Đổi nhanh Telex ↔ pinyin (macOS) | chạm Shift; gõ nhầm kiểu thì chữ đang gõ được đổi theo |
| Gõ tắt | `xs` → 学生 |
| Tra ngược từ tiếng Việt | `cam on` → 谢谢, "Gõ: xiexie" |
| Học thói quen, ôn từ đã gõ | dữ liệu chỉ lưu trên máy, lõi không dùng mạng |

## Tình trạng

| Nền tảng | Chuẩn của hãng | Khung gợi ý | Đã kiểm tra |
|---|---|---|---|
| Android | InputMethodService | nổi ngay trên con trỏ; ứng dụng không báo vị trí con trỏ thì nằm trên hàng phím | gõ, chọn chữ, đoán từ trên máy ảo |
| iOS | Custom Keyboard Extension | trên hàng phím, pinyin hiện tại con trỏ | gõ, chọn chữ trên Simulator |
| macOS | InputMethodKit | nổi ngay trên con trỏ | đã cài và gõ thật bằng pinyin; Telex, dịch và chấm câu mới thử tự động |
| Windows | Text Services Framework | nổi ngay trên con trỏ | tự động thử đăng ký và gỡ trên Windows; chưa có người gõ thật |

Apple không cho bàn phím bên thứ ba vẽ ra ngoài khung của nó, nên iOS không có khung nổi tại con trỏ.

## Cài đặt

Tải tệp cho hệ máy của bạn ở [trang phát hành](https://github.com/tranbaocuongutm/pinviet/releases/latest). PinViet còn mới và chưa mua chứng chỉ ký của Apple hay Microsoft, nên hệ máy sẽ hỏi lại trước khi cho chạy. Muốn chắc hơn thì đối chiếu `SHA256SUMS.txt` hoặc tự dựng từ mã nguồn.

### macOS

Giải nén `PinViet-macOS.zip` trong thư mục Tải về, rồi chạy lần lượt hai lệnh. Lệnh sau bỏ dấu "tải từ mạng" của riêng PinViet, để macOS cho phép chạy.

```bash
mkdir -p ~/Library/Input\ Methods && ditto ~/Downloads/PinViet.app ~/Library/Input\ Methods/PinViet.app
```

```bash
xattr -dr com.apple.quarantine ~/Library/Input\ Methods/PinViet.app
```

Mở Cài đặt hệ thống > Bàn phím > Nguồn đầu vào > Sửa, bấm dấu +, tìm PinViet trong mục tiếng Trung giản thể. Chưa thấy thì đăng xuất rồi đăng nhập lại.

### Android

Mở `PinViet-Android.apk`, cho phép cài từ nguồn này, rồi vào ứng dụng PinViet và làm theo hai nút. Nếu máy không cho cài đè bản cũ thì gỡ bản cũ trước.

### Windows

Giải nén `PinViet-Windows-x64.zip` vào một thư mục cố định, bấm chuột phải `cai-dat.bat` và chọn chạy với quyền quản trị. Đổi bộ gõ bằng phím Windows + Space. Gỡ bằng `go-bo.bat`.

### iPhone

Chưa có bản cài sẵn. Bạn cần máy Mac có Xcode và [xcodegen](https://github.com/yonaskolb/XcodeGen): chạy `cargo build --release -p pinviet-ffi --target aarch64-apple-ios`, rồi `xcodegen` trong `apps/ios`, mở `PinViet.xcodeproj` và ký bằng tài khoản Apple của mình.

## Tự dựng

Cần [Rust](https://rustup.rs). Chạy `scripts/build-dict.sh` trước, nếu không bàn phím chỉ có 378 mục.

| | Lệnh | Cần thêm |
|---|---|---|
| macOS | `scripts/build-macos.sh` | Xcode 26 trở lên |
| Android | `scripts/build-android.sh` | Android SDK 36 và NDK |
| iOS (Simulator) | `scripts/build-ios-sim.sh` | Xcode, xcodegen |
| Windows | `scripts/build-windows.sh` | MinGW-w64 |

Thử nhanh không cần cài: `cargo run -p pinviet-cli -- --dict data/dict.txt`, hoặc bản web:

```bash
scripts/build-web.sh
```

```bash
python3 -m http.server 8765 --directory apps/web
```

## Cấu trúc

- `crates/core`: bộ máy gõ, không phụ thuộc thư viện ngoài
  - `data/seed.txt`: từ điển, `data/pairs.txt`: từ hay đi cùng nhau, `data/grammar.txt`: luật và mẹo ngữ pháp
- `crates/ffi`: C ABI cho Swift, Kotlin, C++, WebAssembly (`include/pinviet.h`)
- `crates/cli`: gõ thử, nạp từ điển, đo tốc độ
- `apps/`: bàn phím của từng hệ, `apps/web` là bản dùng thử

## Đóng góp

Mỗi câu gõ sai bạn báo, mỗi từ bạn thêm đều giúp bộ gõ tốt hơn, và không cần biết lập trình. Xem [CONTRIBUTING.md](CONTRIBUTING.md). Đóng góp được gộp vào thì bản mới tự phát hành cho mọi hệ máy.

## Từ điển

`scripts/build-dict.sh` tạo `data/dict.txt` với khoảng 119.000 mục, từ [CVDICT](https://github.com/ph0ngp/CVDICT) và tần suất, từ loại của [jieba](https://github.com/fxsjy/jieba). Tệp khác cùng định dạng CC-CEDICT cũng nạp được bằng `pinviet import`.

Từ riêng ghi vào `tu-rieng.txt`, đè lên từ điển chính và có hiệu lực sau khi bàn phím khởi động lại. Mỗi dòng một từ:

```
奶茶|奶茶|nai3 cha2|nãi trà|700|n|trà sữa
```

Các cột: giản thể, phồn thể, pinyin, Hán Việt (để trống được), tần suất 0-1000, từ loại, nghĩa. Vị trí tệp: `~/Library/Application Support/PinViet` trên macOS, cạnh `learned.txt` trong thư mục dữ liệu của bàn phím trên các hệ khác.

## Giấy phép

Mã nguồn và dữ liệu soạn tay: MIT. `data/dict.txt` theo CC BY-SA 4.0, xem [data/NOTICE.md](data/NOTICE.md).

---

PinViet là một dự án của [**ceestudio.app/pinviet**](https://ceestudio.app/vi/pinviet/), làm cùng cộng đồng.
