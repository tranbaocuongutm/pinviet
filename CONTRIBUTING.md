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

Bản iPhone chạy trên máy thật: `scripts/get-speech.sh`, `cargo build --release -p pinviet-ffi --features speech --target aarch64-apple-ios`, chạy `xcodegen` trong `apps/ios`, mở `PinViet.xcodeproj` và ký bằng tài khoản Apple của bạn.

## Cấu trúc

- `crates/core`: bộ máy gõ, không phụ thuộc thư viện ngoài
  - `data/seed.txt`: từ điển, `data/pairs.txt`: từ hay đi cùng nhau, `data/grammar.txt`: luật và mẹo ngữ pháp
- `crates/ffi`: C ABI cho Swift, Kotlin, C++, WebAssembly (`include/pinviet.h`)
- `crates/cli`: gõ thử, nạp từ điển, đo tốc độ
- `third_party/tinyasr`: bộ nghe giọng nói, chép nguyên, đừng sửa ở đây
- `apps/macos`: `Sources` là bộ gõ, `App` là app cài đặt và tuỳ chỉnh, `Shared` dùng chung
- `apps/`: bàn phím của từng hệ, `apps/web` là bản dùng thử

## Rotrix Transformer

Rotrix (rotary + matrix) là trí nhớ cá nhân có ngữ cảnh, nằm ở `crates/core/src/rotrix.rs` và `memory.rs`.

**Nó là gì.** Một lớp chú ý (attention) với mã hoá vị trí xoay (rotary), đúng phép tính mà các mô hình Transformer dùng, nhưng chạy trên lịch sử gõ của chính người dùng.

**Nó không phải là gì.** Không phải mô hình ngôn ngữ lớn, không có trọng số được huấn luyện, không tự viết câu. Nhờ vậy nó học ngay từ lần chọn đầu tiên và quên được hoàn toàn.

Mỗi lần chèn một từ:

1. Tối đa 4 từ đứng trước thành một **khoá**: vectơ 64 chiều, sinh từ mã băm của chữ và từ loại, mỗi từ xoay một góc theo khoảng cách tới con trỏ. Cùng những từ đó mà khác thứ tự thì ra khoá khác.
2. Từ vừa chèn là **giá trị** của khoá đó.

Khi gõ tiếp:

1. Ngữ cảnh hiện tại thành **câu hỏi**, so với mọi khoá cùng lúc.
2. Khoá càng giống và càng mới thì càng nặng, cộng dồn theo softmax. Một phần được chừa cho "không nhớ gì", để từ mới gặp một lần chưa lấn át từ điển.
3. Kết quả là điểm cộng cho từng từ. Điểm này gộp với tần suất, cặp từ và ngữ pháp để xếp thứ tự gợi ý.

Dùng phần cứng thế nào:

- Khoá là số nguyên 8 bit nằm liền nhau trong RAM, 8.192 ô hết 512 KB, để trình biên dịch dùng được lệnh vectơ của CPU. Đầy thì đè lên ô cũ nhất.
- Đo trên một máy Mac: khoảng 25 micro giây mỗi lần hỏi khi đầy ô. Tự đo: `cargo test --release -p pinviet-core -- --ignored --nocapture`.
- Trên đĩa là tệp chữ `rotrix.log` chỉ ghi nối đuôi, mất điện giữa chừng thì hỏng nhiều nhất dòng cuối. Dòng cũ được gộp thành số đếm trong `learned.txt`.

Riêng tư: hai tệp này chỉ nằm trên máy. Ô mật khẩu và ô ẩn danh trên Android không được học. Nút quên trong cài đặt xoá cả hai.

## Nghe giọng nói

`crates/ffi/src/speech.rs` bọc [TinyASR](https://github.com/dkaraush/tinyasr), chỉ có khi dựng với `--features speech` (Android và iPhone). `scripts/get-speech.sh` tải mô hình tiếng Việt và tiếng Trung, dùng `pinviet pack-speech` xếp lại cho nhẹ (bỏ bộ chữ phồn thể trùng lặp, xếp trọng số đúng thứ tự CPU nhân) rồi để vào `data/speech/`.

Quy tắc chung cho mọi tính năng nặng: **bấm mới nạp, xong là giải phóng**. Mô hình chỉ nằm trong RAM từ `pv_ear_open` tới `pv_ear_free`. Trọng số đọc thẳng từ tệp, trên Android là ngay trong gói APK, nên không có bản chép nào trong RAM hay trong bộ nhớ máy; hệ máy thu lại được bất cứ lúc nào. Khối nhớ lớn còn lại được xin thẳng từ hệ máy để trả lại được ngay, vì bộ cấp phát có sẵn giữ lại gần 100 MB sau khi nghe xong.

| Đo được | Trước khi nói | Đang nghe | Nói xong |
|---|---|---|---|
| Bàn phím Android (máy ảo), mở trong app khác | 29 MB | 84 MB, trong đó 38 MB là tệp thu lại được | 33 MB |
| App iPhone (máy ảo) | 34 MB | 46 MB lúc đã nạp xong mô hình | chưa đo lại |

Thử với một tệp WAV 16 kHz: `PV_WAV=cau.wav PV_LANG=vi cargo test --release -p pinviet-ffi --features speech nghe -- --nocapture`.

## Từ điển

`scripts/build-dict.sh` tạo `data/dict.txt` với khoảng 119.000 mục, từ [CVDICT](https://github.com/ph0ngp/CVDICT) và tần suất, từ loại của [jieba](https://github.com/fxsjy/jieba). Cạnh đó là `data/dict.bin`, cùng nội dung nhưng lập sẵn bảng tra (`pinviet pack`) để Mac, iPhone và Android mở thẳng. Tệp khác cùng định dạng CC-CEDICT cũng nạp được bằng `pinviet import`.

Từ riêng ghi vào `tu-rieng.txt`, đè lên từ điển chính và có hiệu lực sau khi bàn phím khởi động lại. Mỗi dòng một từ:

```
奶茶|奶茶|nai3 cha2|nãi trà|700|n|trà sữa
```

Các cột: giản thể, phồn thể, pinyin, Hán Việt (để trống được), tần suất 0-1000, từ loại, nghĩa. Vị trí tệp: `~/Library/Application Support/PinViet` trên macOS, cạnh `learned.txt` trong thư mục dữ liệu của bàn phím trên các hệ khác.

## Sau khi bạn gửi

GitHub tự kiểm tra và dựng thử trên mọi hệ máy. Người giữ dự án xem và gộp. Gộp xong, bản mới tự phát hành và tên bạn có trong ghi chú của bản đó.

Khi gửi, bạn đồng ý cho dùng phần đóng góp theo [giấy phép MIT](LICENSE). Mọi người tham gia theo [Quy tắc ứng xử](CODE_OF_CONDUCT.md).
