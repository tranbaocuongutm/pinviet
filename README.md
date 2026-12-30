<a href="https://ceestudio.app/vi/pinviet/"><img src="assets/banner.svg" alt="PinViet: bộ gõ tiếng Trung cho người Việt, gõ pinyin thấy ngay nghĩa tiếng Việt" width="100%"></a>

# <img src="assets/icon.svg" alt="" width="44" align="top"> PinViet: bộ gõ tiếng Trung cho người Việt

[![Tải bản mới nhất](https://img.shields.io/github/v/release/tranbaocuongutm/pinviet?style=for-the-badge&label=t%E1%BA%A3i%20v%E1%BB%81&color=12936A)](https://github.com/tranbaocuongutm/pinviet/releases/latest) [![Tặng sao](https://img.shields.io/github/stars/tranbaocuongutm/pinviet?style=for-the-badge&label=t%E1%BA%B7ng%20sao&color=FFC83D)](https://github.com/tranbaocuongutm/pinviet/stargazers) [![Góp từ, báo lỗi](https://img.shields.io/badge/g%C3%B3p%20t%E1%BB%AB-b%C3%A1o%20l%E1%BB%97i-2F6FDE?style=for-the-badge)](https://github.com/tranbaocuongutm/pinviet/issues/new/choose)

Gõ pinyin, thấy ngay chữ Hán kèm nghĩa tiếng Việt cạnh con trỏ. Vừa nhắn tin tiếng Trung, vừa học. Miễn phí, dùng được trong mọi ứng dụng.

**[Gõ thử ngay trên web](https://ceestudio.app/vi/pinviet/)**, không cần cài.

<img src="assets/go.gif" alt="Gõ woxianghe ra 我想喝, có pinyin và nghĩa bên dưới" width="100%">

## Có gì hay

- **Hiểu mình đang gõ gì.** Dưới mỗi chữ Hán có pinyin và nghĩa tiếng Việt ngắn.
- **Gõ cả câu một mạch.** `woaiyuenan` ra 我爱越南, "tôi yêu Việt Nam".
- **Đoán từ tiếp theo.** Gõ 我想喝 (tôi muốn uống), PinViet gợi ý sẵn trà, nước, cà phê.
- **Sửa câu và chỉ rõ đã sửa gì.** 我去学校昨天 thành 我昨天去学校: thấy chữ nào đổi chỗ, chữ nào bị thay, kèm lý do. Không ưng thì hoàn tác.
- **Quen lỗi của người Việt.** Lẫn z/zh, c/ch, s/sh vẫn ra đúng chữ, và được nhắc âm chuẩn.
- **Tìm bằng tiếng Việt.** Gõ `cam on` ra 谢谢.
- **Dịch Việt sang Trung ngay lúc gõ.** Chọn được giọng thân mật, lịch sự hay công việc.
- **Đổi kiểu gõ bằng một phím.** Chạm Shift để đổi giữa tiếng Trung và tiếng Việt, chạm tiếp để sang Dịch.
- **Bàn phím điện thoại chỉnh theo ý mình.** Tiếng gõ, độ nhạy, thời gian giữ phím, chiều cao phím.
- **Gõ tắt.** Gõ chữ cái đầu của mỗi âm là ra cả câu: `wxhkf` thành 我想喝咖啡, tôi muốn uống cà phê. Câu nào bạn đã viết thì lần sau gõ tắt ra ngay, bàn phím cũng nhắc cách gõ tắt.
- **Nói thay gõ.** Nói tiếng Việt hay tiếng Trung, chữ hiện ra ngay, không cần mạng. Android bấm micro trên bàn phím, iPhone vào trang Nói trong app.
- **Nhẹ máy.** Tính năng nào bấm mới nạp, dùng xong là trả lại bộ nhớ.
- **Riêng tư.** Những gì PinViet học từ bạn chỉ nằm trên máy của bạn.

## Công nghệ Rotrix Transformer

Phần trí nhớ riêng của PinViet, để bàn phím quen dần cách viết của bạn.

- **Nhớ cả ngữ cảnh.** Rotrix nhớ bạn hay viết từ nào sau những từ nào, và theo thứ tự ra sao, chứ không chỉ đếm từ nào dùng nhiều.
- **Học ngay từ lần đầu.** Chọn một từ là nó nhớ. Càng dùng, từ bạn cần càng hay đứng đầu.
- **Nhanh.** Trí nhớ nằm sẵn trong RAM, tra 8.192 lần gõ gần nhất chưa tới một phần nghìn giây.
- **Đi trước AI.** Rotrix lo phần đoán từ ngay lúc gõ. Việc nặng hơn như dịch cả câu mới tới lượt AI.
- **Của riêng bạn.** Không cần mạng, không gửi đi đâu, xoá sạch được bất cứ lúc nào.

Muốn biết bên trong chạy thế nào thì xem [cách Rotrix hoạt động](CONTRIBUTING.md#rotrix-transformer).

## Dùng được trên máy nào

<img src="assets/may.svg" alt="Mac và Android: có sẵn. Windows: đang kiểm tra. iPhone: chưa có." width="652">

## Xem thử

**Gõ tiếng Việt, ra tiếng Trung.** Đổi giọng thân mật, lịch sự bằng phím mũi tên. Có trên máy Mac, macOS 26 trở lên.

<img src="assets/dich.gif" alt="Gõ bạn có công ty ở hồng kông, PinViet dịch ra tiếng Trung và đổi văn phong" width="100%">

**Sửa câu, thấy rõ chữ nào đã đổi.** Có trên máy Mac.

<table>
<tr><th width="50%">Thêm chữ</th><th>Bớt chữ</th></tr>
<tr><td><img src="assets/them.gif" alt="Thêm 本 vào 我想买三书" width="100%"></td><td><img src="assets/bot.gif" alt="Bỏ 是 khỏi 我是很高兴" width="100%"></td></tr>
<tr><td>我想买三书 → 我想买三<b>本</b>书<br><sub>wǒ xiǎng mǎi sān běn shū</sub></td><td>我<del>是</del>很高兴 → 我很高兴<br><sub>wǒ hěn gāo xìng</sub></td></tr>
<tr><th>Đổi vị trí</th><th>Thay từ</th></tr>
<tr><td><img src="assets/hoan-vi.gif" alt="昨天 bay lên trước 去" width="100%"></td><td><img src="assets/thay-tu.gif" alt="Đổi 不 thành 没" width="100%"></td></tr>
<tr><td>我去学校<del>昨天</del> → 我<b>昨天</b>去学校<br><sub>wǒ zuó tiān qù xué xiào</sub></td><td>我昨天<del>不</del>去公司 → 我昨天<b>没</b>去公司<br><sub>wǒ zuó tiān méi qù gōng sī</sub></td></tr>
</table>

**Bôi đen cả đoạn, sửa một lần.** Không ưng thì hoàn tác.

<img src="assets/sua-doan.gif" alt="Bôi đen ba câu, bấm Shift + Enter để sửa hết, rồi hoàn tác" width="100%">

## Phím tắt trên Mac

| Phím | Để làm gì |
|---|---|
| **Shift** | Đổi giữa tiếng Trung và tiếng Việt, chạm tiếp để sang Dịch |
| **Shift phải** | Vào thẳng Dịch, chạm lần nữa để ra |
| **Dấu cách** | Nhận từ đang chọn |
| **1 đến 9** | Chọn từ theo số |
| **Tab** | Sửa câu vừa gõ sai |
| **Bôi đen rồi Enter** | Sửa câu đang xem, Shift + Enter sửa hết |
| **Esc** | Đóng khung |

## Cài đặt

Vào [trang tải về](https://github.com/tranbaocuongutm/pinviet/releases/latest) và chọn tệp cho máy của bạn.

<img src="assets/mac.svg" alt="" width="20" align="top"> **Mac:** mở `PinViet-macOS.zip`, mở app PinViet rồi bấm **Cài đặt**. Nếu macOS chặn, vào Cài đặt hệ thống > Quyền riêng tư & Bảo mật, kéo xuống và bấm **Vẫn mở**. Chỉ cần làm một lần.

<img src="assets/android.svg" alt="" width="20" align="top"> **Android:** mở `PinViet-Android.apk`, cho phép cài, rồi làm theo hai nút trong ứng dụng.

<img src="assets/windows.svg" alt="" width="20" align="top"> **Windows:** giải nén `PinViet-Windows-x64.zip`, bấm chuột phải vào `cai-dat.bat` và chọn chạy với quyền quản trị. Đổi bộ gõ bằng phím Windows + Space. Bản này chưa có người gõ thử trên máy thật, bạn dùng thì báo giúp nhé.

<img src="assets/iphone.svg" alt="" width="20" align="top"> **iPhone:** chưa có bản cài sẵn. Biết lập trình thì xem [cách tự dựng](CONTRIBUTING.md#tự-dựng).

Máy hỏi lại khi mở vì PinViet còn mới, chưa mua chứng chỉ của Apple và Microsoft.

## Thấy hữu ích? Tặng một sao

Bấm **Star** ở đầu trang này. Có thêm sao thì người học tiếng Trung khác dễ tìm thấy PinViet hơn.

<a href="https://github.com/tranbaocuongutm/pinviet/stargazers"><img src="https://raw.githubusercontent.com/tranbaocuongutm/pinviet/sao/sao.svg" alt="Biểu đồ số sao của PinViet theo thời gian" width="100%"></a>

## Góp một tay

Không cần biết lập trình:

- [Báo một câu gõ sai hoặc sửa sai](https://github.com/tranbaocuongutm/pinviet/issues/new?template=1-cau-sai.yml)
- [Thêm một từ mới](https://github.com/tranbaocuongutm/pinviet/issues/new?template=2-tu-moi.yml)
- [Báo lỗi phần mềm](https://github.com/tranbaocuongutm/pinviet/issues/new?template=3-loi.yml)

Biết lập trình thì xem [hướng dẫn đóng góp](CONTRIBUTING.md).

---

*PinViet is a free, open-source Chinese pinyin keyboard (IME) for Vietnamese speakers on macOS, Windows, Android and iPhone.*

Dự án của [ceestudio.app](https://ceestudio.app/vi/pinviet/). [Giấy phép MIT](LICENSE), dữ liệu từ điển theo [CC BY-SA 4.0](data/NOTICE.md).
