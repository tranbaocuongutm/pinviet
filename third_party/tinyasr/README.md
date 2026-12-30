# tinyasr

Bộ nhận dạng giọng nói [dkaraush/tinyasr](https://github.com/dkaraush/tinyasr), Apache License 2.0 (xem `LICENSE`).
Chép nguyên `src/` ở commit `c2e03f26442ab2e4b9e14c3919a85eede2f86d84`. PinViet có sửa, các chỗ sửa đều ghi `PinViet:` trong mã:

- `model.rs`, `kernels.rs`, `lib.rs`: thêm dạng tệp TZF8, trọng số xếp sẵn cho lệnh `sdot` nên đọc thẳng từ tệp đã nối vào bộ nhớ (`Models::load_static`), không chép vào RAM.
- `kernels.rs`: máy ARM nào cũng ưu tiên `sdot`, để một tệp dùng được cho mọi máy.
- `zapformer.rs`: ma trận chuyển vị giữa các tầng giữ ở 8 bit thay vì số thực.

Không lấy từ crates.io: bản 0.1.0 ở đó ra trước ngày dự án đổi từ GPL sang Apache 2.0. Không trỏ thẳng vào git vì
lịch sử kho gốc nặng gần 1 GB mô hình.
