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

Thư mục nào làm việc gì có trong [README](README.md#cấu-trúc). Vài quy ước:

- Sửa cách chọn chữ thì thêm câu vào `crates/core/tests/cau.txt`.
- Thêm luật chấm câu trong `check.rs` thì thêm cả câu sai lẫn câu đúng gần giống. Bỏ sót còn hơn báo nhầm.
- Chạy `cargo fmt` và `cargo clippy` trước khi gửi.
- Icon và banner sinh từ `scripts/build-icons.py`, đừng sửa tay tệp kết quả.

## Sau khi bạn gửi

GitHub tự kiểm tra và dựng thử trên mọi hệ máy. Người giữ dự án xem và gộp. Gộp xong, bản mới tự phát hành và tên bạn có trong ghi chú của bản đó.

Khi gửi, bạn đồng ý cho dùng phần đóng góp theo [giấy phép MIT](LICENSE). Mọi người tham gia theo [Quy tắc ứng xử](CODE_OF_CONDUCT.md).
