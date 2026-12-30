//! C ABI của PinViet. Mọi chuỗi là UTF-8 kết thúc bằng NUL. Chuỗi trả về do
//! người gọi giải phóng bằng `pv_string_free`. Một `PvEngine` chỉ dùng trên một luồng.
//! Khai báo C nằm ở `include/pinviet.h`.
#![allow(clippy::missing_safety_doc)] // Điều kiện chung ghi ngay phía trên.

use pinviet_core::{Candidate, Dict, Engine, Kind, Session, Telex, SEED};
use std::ffi::{c_char, CStr, CString};
use std::fmt::Write;

#[cfg(feature = "speech")]
mod speech;

#[cfg(unix)]
mod os {
    use std::os::raw::c_int;
    extern "C" {
        #[cfg_attr(any(target_env = "gnu", target_os = "android"), link_name = "mmap64")]
        pub fn mmap(
            at: *mut u8,
            len: usize,
            prot: c_int,
            flags: c_int,
            fd: c_int,
            from: i64,
        ) -> *mut u8;
        pub fn munmap(at: *mut u8, len: usize) -> c_int;
    }
}

pub struct PvEngine {
    engine: Engine,
    session: Session,
    shown: Vec<Candidate>,
}

fn give(s: String) -> *mut c_char {
    CString::new(s.replace('\0', ""))
        .unwrap_or_default()
        .into_raw()
}

unsafe fn take<'a>(s: *const c_char) -> &'a str {
    if s.is_null() {
        return "";
    }
    CStr::from_ptr(s).to_str().unwrap_or("")
}

fn json(out: &mut String, s: &str) {
    out.push('"');
    for c in s.chars() {
        match c {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            c if c < ' ' => {
                let _ = write!(out, "\\u{:04x}", c as u32);
            }
            c => out.push(c),
        }
    }
    out.push('"');
}

fn object(out: &mut String, fields: &[(&str, &str)]) {
    for (i, (k, v)) in fields.iter().enumerate() {
        out.push(if i == 0 { '{' } else { ',' });
        json(out, k);
        out.push(':');
        json(out, v);
    }
    out.push('}');
}

fn array<T>(out: &mut String, items: &[T], mut each: impl FnMut(&mut String, &T)) {
    out.push('[');
    for (i, x) in items.iter().enumerate() {
        if i > 0 {
            out.push(',');
        }
        each(out, x);
    }
    out.push(']');
}

fn candidates_json(out: &mut String, list: &[Candidate]) {
    array(out, list, |out, c| {
        let kind = match c.kind {
            Kind::Exact => "exact",
            Kind::Sentence => "sentence",
            Kind::Completion => "completion",
            Kind::Partial => "partial",
            Kind::Prediction => "prediction",
            Kind::Extension => "extension",
            Kind::Lookup => "lookup",
            Kind::Translation => "translation",
        };
        object(
            out,
            &[
                ("text", &c.text),
                ("pinyin", &c.pinyin),
                ("hanviet", &c.hanviet),
                ("gloss", &c.gloss),
                ("kind", kind),
            ],
        );
    });
}

/// `dict` là nội dung từ điển, NULL thì dùng bộ từ có sẵn. `extra` là từ riêng của người
/// dùng, đè lên `dict`, có thể NULL. Trả NULL nếu `dict` hỏng.
#[no_mangle]
pub unsafe extern "C" fn pv_new(dict: *const c_char, extra: *const c_char) -> *mut PvEngine {
    let base = if dict.is_null() {
        SEED.to_owned()
    } else {
        take(dict).to_owned()
    };
    build(base, take(extra))
}

/// Như `pv_new` nhưng tự đọc tệp từ điển, đỡ phải giữ thêm một bản sao trong bộ nhớ.
/// Trả NULL nếu không đọc được tệp hoặc tệp hỏng.
#[no_mangle]
pub unsafe extern "C" fn pv_open(path: *const c_char, extra: *const c_char) -> *mut PvEngine {
    #[cfg(unix)]
    let Some(file) = Mapped::open(take(path)) else {
        return std::ptr::null_mut();
    };
    let data = file.forever();
    if let Some(dict) = Dict::open(data) {
        return engine(dict.extended(take(extra)));
    }
    std::str::from_utf8(data).map_or(std::ptr::null_mut(), |text| build(text, take(extra)))
}

/// Tệp nối thẳng vào bộ nhớ: hệ máy tự nạp phần đang đọc và tự bỏ khi thiếu RAM, không tốn bản
/// sao nào. Tệp phải được thay bằng tệp mới, không ghi đè tại chỗ, trong lúc bàn phím đang chạy.
struct Mapped {
    data: &'static [u8],
    #[cfg(unix)]
    whole: (*mut u8, usize),
}

impl Mapped {
    /// `path` là đường dẫn tệp, hoặc `đường dẫn|vị trí|độ dài` cho tệp nằm không nén trong APK.
    fn open(path: &str) -> Option<Self> {
        let mut parts = path.split('|');
        let file = std::fs::File::open(parts.next()?).ok()?;
        let (from, len) = match (parts.next(), parts.next()) {
            (Some(from), Some(len)) => (from.parse().ok()?, len.parse().ok()?),
            _ => (0, usize::try_from(file.metadata().ok()?.len()).ok()?),
        };
        Self::map(&file, from, len)
    }

    #[cfg(any(all(unix, target_pointer_width = "64"), target_os = "android"))]
    fn map(file: &std::fs::File, from: usize, len: usize) -> Option<Self> {
        use std::os::fd::AsRawFd;
        // Chỗ bắt đầu phải chẵn trang nhớ; 64 KB chia hết cho mọi cỡ trang đang dùng.
        let extra = from % (64 << 10);
        let end = u64::try_from(from.checked_add(len)?).ok()?;
        if len == 0 || end > file.metadata().ok()?.len() {
            return None;
        }
        let (size, start) = (len + extra, (from - extra) as i64);
        // SAFETY: PROT_READ = 1, MAP_PRIVATE = 2 giống nhau trên macOS, iOS, Linux, Android.
        let at = unsafe { os::mmap(std::ptr::null_mut(), size, 1, 2, file.as_raw_fd(), start) };
        (at as isize != -1).then(|| Self {
            // SAFETY: vùng vừa nối dài `size` byte và sống tới khi `Mapped` bị huỷ.
            data: unsafe { std::slice::from_raw_parts(at.add(extra), len) },
            whole: (at, size),
        })
    }

    /// Windows và máy 32 bit không phải Android: đọc tệp như thường.
    #[cfg(not(any(all(unix, target_pointer_width = "64"), target_os = "android")))]
    fn map(mut file: &std::fs::File, from: usize, len: usize) -> Option<Self> {
        use std::io::{Read, Seek, SeekFrom};
        file.seek(SeekFrom::Start(from as u64)).ok()?;
        let mut data = vec![0; len];
        file.read_exact(&mut data).ok()?;
        let data = Box::leak(data.into_boxed_slice());
        Some(Self {
            #[cfg(unix)]
            whole: (data.as_mut_ptr(), len),
            data,
        })
    }

    /// Giữ tới hết tiến trình.
    fn forever(self) -> &'static [u8] {
        let data = self.data;
        std::mem::forget(self);
        data
    }
}

impl Drop for Mapped {
    fn drop(&mut self) {
        #[cfg(any(all(unix, target_pointer_width = "64"), target_os = "android"))]
        // SAFETY: đúng vùng mà `map` đã xin, không còn ai đọc.
        unsafe {
            os::munmap(self.whole.0, self.whole.1);
        }
        #[cfg(not(any(all(unix, target_pointer_width = "64"), target_os = "android")))]
        // SAFETY: vùng do `Box::leak` ở `map` để lại, không còn ai đọc.
        unsafe {
            drop(Box::from_raw(self.data.as_ptr().cast_mut()));
        }
    }
}

fn build(base: impl Into<std::borrow::Cow<'static, str>>, extra: &str) -> *mut PvEngine {
    Dict::with_extra(base, extra).map_or(std::ptr::null_mut(), engine)
}

fn engine(dict: Dict) -> *mut PvEngine {
    Box::into_raw(Box::new(PvEngine {
        engine: Engine::new(dict),
        session: Session::default(),
        shown: Vec::new(),
    }))
}

#[no_mangle]
pub unsafe extern "C" fn pv_free(p: *mut PvEngine) {
    if !p.is_null() {
        drop(Box::from_raw(p));
    }
}

#[no_mangle]
pub unsafe extern "C" fn pv_string_free(s: *mut c_char) {
    if !s.is_null() {
        drop(CString::from_raw(s));
    }
}

/// Đưa một ký tự Unicode vào. Trả `false` nếu không phải phím pinyin.
#[no_mangle]
pub unsafe extern "C" fn pv_input(p: &mut PvEngine, ch: u32) -> bool {
    char::from_u32(ch).is_some_and(|c| p.session.input(c))
}

#[no_mangle]
pub unsafe extern "C" fn pv_backspace(p: &mut PvEngine) -> bool {
    p.session.backspace()
}

#[no_mangle]
pub unsafe extern "C" fn pv_clear(p: &mut PvEngine) {
    p.session.clear();
}

#[no_mangle]
pub unsafe extern "C" fn pv_is_composing(p: &PvEngine) -> bool {
    !p.session.is_empty()
}

/// Báo chữ đang có trước con trỏ để xếp hạng theo ngữ cảnh.
#[no_mangle]
pub unsafe extern "C" fn pv_set_context(p: &mut PvEngine, text: *const c_char) {
    p.session.set_context(&p.engine, take(text));
}

/// JSON `{"preedit": "...", "candidates": [{text, pinyin, hanviet, gloss, kind}]}`.
#[no_mangle]
pub unsafe extern "C" fn pv_state(p: &mut PvEngine, limit: usize) -> *mut c_char {
    p.shown = p.session.candidates(&p.engine, limit);
    let mut out = String::from("{\"preedit\":");
    json(&mut out, &p.session.preedit());
    out.push_str(",\"candidates\":");
    candidates_json(&mut out, &p.shown);
    out.push('}');
    give(out)
}

/// Từ mở đầu câu cho ô nhập còn trống, dạng JSON. Chọn bằng `pv_select` như thường.
#[no_mangle]
pub extern "C" fn pv_starters(p: &mut PvEngine, limit: usize) -> *mut c_char {
    p.shown = p.engine.starters(limit);
    let mut out = String::new();
    candidates_json(&mut out, &p.shown);
    give(out)
}

/// Bản không cần JSON, cho mã C/C++: tính lại danh sách, trả số ứng viên.
#[no_mangle]
pub unsafe extern "C" fn pv_update(p: &mut PvEngine, limit: usize) -> usize {
    p.shown = p.session.candidates(&p.engine, limit);
    p.shown.len()
}

#[no_mangle]
pub unsafe extern "C" fn pv_preedit(p: &PvEngine) -> *mut c_char {
    give(p.session.preedit())
}

/// Một trường của ứng viên: 0 chữ, 1 pinyin, 2 Hán Việt, 3 nghĩa. NULL nếu ngoài danh sách.
#[no_mangle]
pub unsafe extern "C" fn pv_candidate(p: &PvEngine, index: usize, field: u32) -> *mut c_char {
    let Some(c) = p.shown.get(index) else {
        return std::ptr::null_mut();
    };
    give(match field {
        0 => c.text.clone(),
        1 => c.pinyin.clone(),
        2 => c.hanviet.clone(),
        _ => c.gloss.clone(),
    })
}

/// Lời khuyên cho ứng viên, dạng chữ thường, mỗi ý một dòng.
#[no_mangle]
pub unsafe extern "C" fn pv_tip_text(p: &PvEngine, index: usize) -> *mut c_char {
    let c = p.shown.get(index);
    let mut lines: Vec<String> = Vec::new();
    lines.extend(
        c.filter(|c| !c.hanviet.is_empty())
            .map(|c| format!("Hán Việt: {}", c.hanviet)),
    );
    lines.extend(c.and_then(|c| p.session.typing_tip(&p.engine, c)));
    for t in p.session.tips(&p.engine, c, 1) {
        let fix = if t.fix { "Nên sửa: " } else { "" };
        lines.push(format!("{fix}{}", t.title));
        lines.push(t.example.to_string());
        lines.push(p.engine.pinyin(t.example));
    }
    give(lines.join("\n"))
}

/// Tra tiếng Việt. Trả JSON mảng ứng viên; `pv_select` sau đó chọn trong mảng này.
#[no_mangle]
pub unsafe extern "C" fn pv_lookup(
    p: &mut PvEngine,
    query: *const c_char,
    limit: usize,
) -> *mut c_char {
    p.session.clear();
    p.shown = p.engine.lookup(take(query), limit);
    let mut out = String::new();
    candidates_json(&mut out, &p.shown);
    give(out)
}

/// Chữ Hán cho mấy tiếng Việt cuối dòng: `{"used": số ký tự, "candidates": [...]}`.
/// Không đụng tới phần đang gõ.
#[no_mangle]
pub unsafe extern "C" fn pv_from_vietnamese(
    p: &PvEngine,
    line: *const c_char,
    limit: usize,
) -> *mut c_char {
    let (used, list) = p.engine.from_vietnamese(take(line), limit);
    let mut out = format!("{{\"used\":{used},\"candidates\":");
    candidates_json(&mut out, &list);
    out.push('}');
    give(out)
}

/// Danh sách cho kiểu gõ dịch: câu `chinese` kèm chú thích, rồi các từ tra được từ `query`
/// (NULL thì thôi). `variant` là cách viết khác của câu, NULL nếu không có. Trả JSON như `pv_lookup`; `pv_tips` và `pv_select` dùng tiếp được.
#[no_mangle]
pub unsafe extern "C" fn pv_annotate(
    p: &mut PvEngine,
    chinese: *const c_char,
    variant: *const c_char,
    query: *const c_char,
    limit: usize,
) -> *mut c_char {
    p.session.clear();
    p.session.set_context(&p.engine, "");
    let text = take(chinese);
    p.shown = vec![p.engine.describe(text)];
    if !variant.is_null() {
        p.shown.push(p.engine.describe(take(variant)));
    }
    if !query.is_null() {
        let found = p.engine.lookup(take(query), limit);
        p.shown.extend(found.into_iter().filter(|c| c.text != text));
    }
    let mut out = String::new();
    candidates_json(&mut out, &p.shown);
    give(out)
}

/// Đổi văn phong: 0 chuẩn, 1 thân mật, 2 lịch sự, 3 công việc.
#[no_mangle]
pub unsafe extern "C" fn pv_restyle(text: *const c_char, style: usize) -> *mut c_char {
    give(pinviet_core::restyle(
        take(text),
        pinviet_core::Style::from_index(style),
    ))
}

/// Câu viết lại có giữ nguyên ý câu gốc không.
#[no_mangle]
pub unsafe extern "C" fn pv_keeps_meaning(source: *const c_char, rewrite: *const c_char) -> bool {
    pinviet_core::keeps_meaning(take(source), take(rewrite))
}

/// Bản nháp ghép từ từ điển khi không có bộ dịch. NULL nếu tra được quá ít từ.
#[no_mangle]
pub unsafe extern "C" fn pv_draft(p: &PvEngine, vietnamese: *const c_char) -> *mut c_char {
    p.engine
        .draft(take(vietnamese))
        .map_or(std::ptr::null_mut(), give)
}

/// Học một câu người dùng đã nhận là đúng.
#[no_mangle]
pub unsafe extern "C" fn pv_learn(p: &mut PvEngine, text: *const c_char) {
    p.engine.learn_sentence(take(text));
}

/// Chấm đoạn văn theo từng câu. Trả JSON mảng
/// `{text, fixed, reason, body, pinyin, gloss}`; `fixed` bằng `text` là không thấy lỗi.
/// Không đụng tới câu đang gõ.
#[no_mangle]
pub unsafe extern "C" fn pv_check(p: &PvEngine, text: *const c_char) -> *mut c_char {
    let list = pinviet_core::sentences(take(text));
    let mut out = String::new();
    array(&mut out, &list, |out, s| {
        let r = p.engine.check(s);
        let c = p.engine.describe(&r.fixed);
        let titles: Vec<&str> = r.reasons.iter().map(|x| x.0).collect();
        let bodies: Vec<&str> = r.reasons.iter().map(|x| x.1).collect();
        object(
            out,
            &[
                ("text", &r.text),
                ("fixed", &r.fixed),
                ("reason", &titles.join("; ")),
                ("body", &bodies.join(" ")),
                ("pinyin", &c.pinyin),
                ("before", &p.engine.pinyin(&r.text)),
                ("gloss", &c.gloss),
            ],
        );
    });
    give(out)
}

/// Mẹo cho ứng viên đang xét: `{"typing": "...", "structure": "...", "tips": [{kind, title, body, example}]}`.
#[no_mangle]
pub unsafe extern "C" fn pv_tips(p: &PvEngine, index: usize, limit: usize) -> *mut c_char {
    let c = p.shown.get(index);
    let typing = c
        .and_then(|c| p.session.typing_tip(&p.engine, c))
        .unwrap_or_default();
    let mut out = String::from("{\"typing\":");
    json(&mut out, &typing);
    out.push_str(",\"structure\":");
    json(&mut out, &p.engine.structure(&p.session.sentence(c)));
    out.push_str(",\"tips\":");
    array(&mut out, &p.session.tips(&p.engine, c, limit), |out, t| {
        let kind = if t.fix { "fix" } else { "learn" };
        object(
            out,
            &[
                ("kind", kind),
                ("title", t.title),
                ("body", t.body),
                ("example", t.example),
                ("pinyin", &p.engine.pinyin(t.example)),
            ],
        );
    });
    out.push('}');
    give(out)
}

/// Chọn ứng viên trong danh sách vừa trả. NULL nghĩa là còn phần chưa chọn xong.
#[no_mangle]
pub unsafe extern "C" fn pv_select(p: &mut PvEngine, index: usize) -> *mut c_char {
    let Some(c) = p.shown.get(index).cloned() else {
        return std::ptr::null_mut();
    };
    p.shown.clear();
    p.session
        .select(&mut p.engine, &c)
        .map_or(std::ptr::null_mut(), give)
}

/// Bật ứng viên "đã gõ + từ đoán tiếp" (`kind` là `extension`). Mặc định tắt.
#[no_mangle]
pub unsafe extern "C" fn pv_set_extend(p: &mut PvEngine, on: bool) {
    p.session.extend = on;
}

/// Chữ hiện tại con trỏ khi gõ liền mạch, theo ứng viên `index` của danh sách vừa trả.
#[no_mangle]
pub unsafe extern "C" fn pv_live(p: &PvEngine, index: usize) -> *mut c_char {
    give(p.session.live(&p.engine, &p.shown, index))
}

/// Chèn đúng những gì `pv_live` đang hiện.
#[no_mangle]
pub unsafe extern "C" fn pv_commit_live(p: &mut PvEngine, index: usize) -> *mut c_char {
    let shown = std::mem::take(&mut p.shown);
    give(p.session.commit_live(&mut p.engine, &shown, index))
}

/// Chèn nguyên những gì đang soạn (phím Enter).
#[no_mangle]
pub unsafe extern "C" fn pv_commit_raw(p: &mut PvEngine) -> *mut c_char {
    give(p.session.commit_raw())
}

#[no_mangle]
pub unsafe extern "C" fn pv_set_options(p: &mut PvEngine, traditional: bool, fuzzy: bool) {
    p.engine.options.traditional = traditional;
    p.engine.options.fuzzy = fuzzy;
}

/// Câu mới khác câu cũ ở đâu: `{map, over, was, now, changes}`. `map`: mỗi chữ (Unicode) của câu mới lấy từ
/// chữ thứ mấy của câu cũ, -1 là chữ thêm vào, ngăn bằng dấu phẩy. `over`: chữ thêm vào đó thay cho chữ cũ thứ mấy.
/// `was`, `now`: pinyin của từng chữ ở câu cũ và câu mới. `changes`: mỗi dòng một việc.
#[no_mangle]
pub unsafe extern "C" fn pv_changes(
    p: &PvEngine,
    old: *const c_char,
    new: *const c_char,
) -> *mut c_char {
    let (old, new) = (take(old), take(new));
    let c = p.engine.changes(old, new);
    let list = |v: &[Option<usize>]| {
        let v: Vec<String> = (v.iter())
            .map(|m| m.map_or("-1".into(), |i| i.to_string()))
            .collect();
        v.join(",")
    };
    let mut out = String::new();
    object(
        &mut out,
        &[
            ("map", &list(&c.map)),
            ("over", &list(&c.over)),
            ("was", &p.engine.readings(old).join(",")),
            ("now", &p.engine.readings(new).join(",")),
            ("changes", &c.notes.join("\n")),
        ],
    );
    give(out)
}

/// JSON mảng từ đã gõ nhiều nhất: `[{text, pinyin, hanviet, gloss, count}]`.
#[no_mangle]
pub unsafe extern "C" fn pv_review(p: &PvEngine, limit: usize) -> *mut c_char {
    let mut out = String::new();
    array(&mut out, &p.engine.review(limit), |out, (e, n)| {
        object(
            out,
            &[
                ("text", e.simplified),
                ("pinyin", &e.pinyin_marked()),
                ("hanviet", e.hanviet),
                ("gloss", e.gloss),
                ("count", &n.to_string()),
            ],
        );
    });
    give(out)
}

/// Nạp thói quen từ thư mục này và từ nay tự ghi vào đó, xem `rotrix`.
#[no_mangle]
pub unsafe extern "C" fn pv_open_memory(p: &mut PvEngine, folder: *const c_char) {
    p.engine.open_memory(std::path::Path::new(take(folder)));
}

/// Bật ở ô mật khẩu và cửa sổ ẩn danh: không học gì.
#[no_mangle]
pub extern "C" fn pv_set_private(p: &mut PvEngine, on: bool) {
    p.engine.private = on;
}

/// Quên hết thói quen, cả tệp trên máy.
#[no_mangle]
pub extern "C" fn pv_forget(p: &mut PvEngine) {
    p.engine.forget();
}

/// Dữ liệu đã học, cho nơi không có tệp như trang web.
#[no_mangle]
pub unsafe extern "C" fn pv_export_learned(p: &PvEngine) -> *mut c_char {
    give(p.engine.export_learned())
}

#[no_mangle]
pub unsafe extern "C" fn pv_import_learned(p: &mut PvEngine, text: *const c_char) {
    p.engine.import_learned(take(text));
}

// --- Tiếng Việt kiểu Telex, độc lập với `PvEngine`.

#[no_mangle]
pub extern "C" fn pv_telex_new() -> *mut Telex {
    Box::into_raw(Box::default())
}

#[no_mangle]
pub unsafe extern "C" fn pv_telex_free(t: *mut Telex) {
    if !t.is_null() {
        drop(Box::from_raw(t));
    }
}

/// Trả `false` nếu không phải chữ cái: hãy `pv_telex_commit` rồi chèn phím đó.
#[no_mangle]
pub unsafe extern "C" fn pv_telex_input(t: &mut Telex, ch: u32) -> bool {
    char::from_u32(ch).is_some_and(|c| t.input(c))
}

#[no_mangle]
pub unsafe extern "C" fn pv_telex_backspace(t: &mut Telex) -> bool {
    t.backspace()
}

#[no_mangle]
pub unsafe extern "C" fn pv_telex_clear(t: &mut Telex) {
    t.clear();
}

#[no_mangle]
pub unsafe extern "C" fn pv_telex_text(t: &Telex) -> *mut c_char {
    give(t.text())
}

/// Phím đã gõ, rỗng nếu đã xoá lùi. Dùng khi đổi kiểu gõ giữa chừng.
#[no_mangle]
pub unsafe extern "C" fn pv_telex_raw(t: &Telex) -> *mut c_char {
    give(t.raw().to_owned())
}

#[no_mangle]
pub unsafe extern "C" fn pv_telex_commit(t: &mut Telex) -> *mut c_char {
    give(t.commit())
}

/// Vùng nhớ để JavaScript ghi chuỗi vào WebAssembly. Trả lại bằng `pv_dealloc` cùng `len`.
#[no_mangle]
pub extern "C" fn pv_alloc(len: usize) -> *mut u8 {
    Box::into_raw(vec![0u8; len].into_boxed_slice()).cast()
}

#[no_mangle]
pub unsafe extern "C" fn pv_dealloc(p: *mut u8, len: usize) {
    drop(Box::from_raw(std::ptr::slice_from_raw_parts_mut(p, len)));
}

#[cfg(test)]
mod tests {
    use super::*;

    unsafe fn read(p: *mut c_char) -> String {
        let s = take(p).to_owned();
        pv_string_free(p);
        s
    }

    #[test]
    fn mot_luot_go_qua_c_abi() {
        unsafe {
            let p = &mut *pv_new(std::ptr::null(), std::ptr::null());
            for c in "nihao".chars() {
                assert!(pv_input(p, c as u32));
            }
            assert!(!pv_input(p, '5' as u32));
            let state = read(pv_state(p, 9));
            assert!(
                state.starts_with(r#"{"preedit":"ni hao","candidates":[{"text":"你好""#),
                "{state}"
            );
            assert!(read(pv_tips(p, 0, 2)).contains("Gõ tắt: nh"));
            assert!(pv_select(p, 99).is_null());
            assert_eq!(read(pv_select(p, 0)), "你好");
            assert!(!pv_is_composing(p));
            assert!(read(pv_review(p, 5)).contains(r#""count":"1""#));
            let q = CString::new("cảm ơn").unwrap();
            assert!(read(pv_lookup(p, q.as_ptr(), 3)).contains("谢谢"));
            assert_eq!(read(pv_select(p, 0)), "谢谢");
            pv_free(p);
            assert!(pv_new(c"hong".as_ptr(), std::ptr::null()).is_null());
            let seed = concat!(env!("CARGO_MANIFEST_DIR"), "/../core/data/seed.txt\0");
            let p = pv_open(seed.as_ptr().cast(), std::ptr::null());
            assert!(!p.is_null());
            pv_free(p);
            let ready = std::env::temp_dir().join(format!("pinviet-{}.bin", std::process::id()));
            let packed = Dict::seed().pack();
            // Như trong APK: tệp nằm giữa một tệp lớn hơn.
            std::fs::write(&ready, [&[7; 70_001][..], &packed, b"duoi"].concat()).unwrap();
            let at = format!("{}|70001|{}", ready.display(), packed.len());
            let at = CString::new(at).unwrap();
            let p = pv_open(at.as_ptr(), c"".as_ptr());
            assert!(!p.is_null());
            let thanks = CString::new("cảm ơn").unwrap();
            assert!(read(pv_lookup(&mut *p, thanks.as_ptr(), 3)).contains("谢谢"));
            pv_free(p);
            assert!(Mapped::open(&format!("{}|70001|99999999", ready.display())).is_none());
            std::fs::remove_file(ready).unwrap();
            assert!(pv_open(c"/khong-co".as_ptr(), std::ptr::null()).is_null());
        }
    }

    #[test]
    fn telex_qua_c_abi() {
        unsafe {
            let t = &mut *pv_telex_new();
            for c in "vieetj".chars() {
                assert!(pv_telex_input(t, c as u32));
            }
            assert!(!pv_telex_input(t, ' ' as u32));
            assert_eq!(read(pv_telex_raw(t)), "vieetj");
            assert_eq!(read(pv_telex_text(t)), "việt");
            assert!(pv_telex_backspace(t));
            assert_eq!(read(pv_telex_commit(t)), "việ");
            pv_telex_free(t);
        }
    }

    #[test]
    fn json_thoat_ky_tu() {
        let mut s = String::new();
        json(&mut s, "a\"\\\n");
        assert_eq!(s, r#""a\"\\\u000a""#);
    }
}
