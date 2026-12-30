# Nguồn của `dict.txt`

`dict.txt` được tạo tự động và phát hành theo [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/). Ai phát hành lại phải giữ ghi nguồn này và cùng giấy phép.

- [CVDICT](https://github.com/ph0ngp/CVDICT), Phong Phan, CC BY-SA 4.0: chữ, pinyin, nghĩa tiếng Việt.
- [CC-CEDICT](https://www.mdbg.net/chinese/dictionary?page=cc-cedict), Copyright (C) 1997, 1998 Paul Andrew Denisowski, CC BY-SA: từ điển gốc của CVDICT.
- [jieba](https://github.com/fxsjy/jieba), Sun Junyi, MIT: tần suất và từ loại.
- `crates/core/data/seed.txt` của PinViet, MIT: các từ thông dụng soạn tay, đè lên mục trùng.

PinViet dùng các nguồn trên làm dữ liệu nền rồi chỉnh sửa và phát triển thêm. Đã thay đổi so với CVDICT: gộp mục trùng, rút gọn nghĩa, bỏ mục không có chữ Hán, thêm âm Hán Việt khi suy ra được từ từng chữ, tính lại tần suất.
