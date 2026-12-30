# Đóng góp cho PinViet

Cảm ơn bạn đã muốn giúp. Không cần biết lập trình vẫn đóng góp được.

## Không cần viết mã

- **Báo câu gõ sai hoặc dịch sai**: [gửi câu đó](https://github.com/tranbaocuongutm/pinviet/issues/new/choose). Đây là cách giúp nhiều nhất.
- **Thêm từ**: sửa `crates/core/data/seed.txt` ngay trên trang GitHub, bấm biểu tượng bút chì rồi gửi đề xuất. Mỗi dòng một từ:

  ```
  奶茶||nai3 cha2|nãi trà|700|n|trà sữa
  ```

  Các cột: giản thể, phồn thể (trống nếu giống), pinyin kèm số thanh, Hán Việt, tần suất 0-1000, từ loại, nghĩa. Nghĩa đầu tiên nên dưới 20 ký tự vì nó nằm trong ô gợi ý.
- **Thêm cặp từ hay đi cùng nhau**: `crates/core/data/pairs.txt`, giúp chọn đúng chữ và đoán từ tiếp theo.
- **Thêm mẹo ngữ pháp**: `crates/core/data/grammar.txt`, cách viết nằm ở đầu tệp.

Chỉ gửi nội dung bạn tự soạn hoặc có giấy phép cho dùng lại. Đừng chép từ từ điển có bản quyền.

Người và nguồn được ghi công trong app nằm ở `data/ghi-cong.txt`, dùng chung cho mọi hệ máy.

## Viết mã

Cần [Rust](https://rustup.rs). Lõi không dùng thư viện ngoài và không dùng mạng, xin giữ như vậy.

```bash
scripts/build-dict.sh
```

```bash
cargo test
```

```bash
cargo run --release -p pinviet-cli -- --dict data/dict.txt
```

Vài quy ước:

- Sửa cách chọn chữ thì thêm câu vào `crates/core/tests/cau.txt`.
- Thêm luật chấm câu trong `check.rs` thì thêm cả câu sai lẫn câu đúng gần giống. Bỏ sót còn hơn báo nhầm.
- Chạy `cargo fmt` và `cargo clippy` trước khi gửi.
- Icon và banner sinh từ `scripts/build-icons.py`, đừng sửa tay tệp kết quả.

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

Bản iPhone chạy trên máy thật: `cargo build --release -p pinviet-ffi --target aarch64-apple-ios`, chạy `xcodegen` trong `apps/ios`, mở `PinViet.xcodeproj` và ký bằng tài khoản Apple của bạn.

## Cấu trúc

- `crates/core`: bộ máy gõ, không phụ thuộc thư viện ngoài
  - `data/seed.txt`: từ điển, `data/pairs.txt`: từ hay đi cùng nhau, `data/grammar.txt`: luật và mẹo ngữ pháp
- `crates/ffi`: C ABI cho Swift, Kotlin, C++, WebAssembly (`include/pinviet.h`)
- `crates/cli`: gõ thử, nạp từ điển, đo tốc độ
- `apps/macos`: `Sources` là bộ gõ, `App` là app cài đặt và tuỳ chỉnh, `Shared` dùng chung
- `apps/`: bàn phím của từng hệ, `apps/web` là bản dùng thử

## Từ điển

`scripts/build-dict.sh` tạo `data/dict.txt` với khoảng 119.000 mục, từ [CVDICT](https://github.com/ph0ngp/CVDICT) và tần suất, từ loại của [jieba](https://github.com/fxsjy/jieba). Tệp khác cùng định dạng CC-CEDICT cũng nạp được bằng `pinviet import`.

Từ riêng ghi vào `tu-rieng.txt`, đè lên từ điển chính và có hiệu lực sau khi bàn phím khởi động lại. Mỗi dòng một từ:

```
奶茶|奶茶|nai3 cha2|nãi trà|700|n|trà sữa
```

Các cột: giản thể, phồn thể, pinyin, Hán Việt (để trống được), tần suất 0-1000, từ loại, nghĩa. Vị trí tệp: `~/Library/Application Support/PinViet` trên macOS, cạnh `learned.txt` trong thư mục dữ liệu của bàn phím trên các hệ khác.

## Sau khi bạn gửi

GitHub tự kiểm tra và dựng thử trên mọi hệ máy. Người giữ dự án xem và gộp. Gộp xong, bản mới tự phát hành và tên bạn có trong ghi chú của bản đó.

Khi gửi, bạn đồng ý cho dùng phần đóng góp theo [giấy phép MIT](LICENSE). Mọi người tham gia theo [Quy tắc ứng xử](CODE_OF_CONDUCT.md).
