//! Nghe giọng nói bằng TinyASR. Mở lúc bấm micro, nói xong thì giải phóng.

use crate::{give, take, Mapped};
use std::alloc::{GlobalAlloc, Layout, System};
use std::ffi::c_char;
use std::time::Instant;
use tinyasr::{Event, Models, Options, Session, Word};

pub struct PvEar {
    // `session` mượn `models`, `models` đọc trọng số thẳng từ `_file`: huỷ đúng thứ tự này.
    session: Session<'static>,
    done: String,
    open: String,
    _models: Box<Models>,
    _file: Mapped,
}

fn write(out: &mut String, words: &[Word]) {
    for w in words {
        if !out.is_empty() && !w.join {
            out.push(' ');
        }
        out.push_str(&w.text);
    }
}

impl PvEar {
    fn new(model: &str, vad: &str, lang: &str) -> Result<Self, String> {
        let file = Mapped::open(model).ok_or("không mở được mô hình")?;
        let vad = Mapped::open(vad).ok_or("không mở được bộ nhận tiếng nói")?;
        let mut models = Box::new(Models::load_static(file.data, vad.data)?);
        models.set_threads(2);
        // Địa chỉ trong Box không đổi và `models` sống lâu hơn `session`.
        let fixed: &'static Models = unsafe { &*std::ptr::from_ref(&*models) };
        let start = Instant::now();
        let options = Options {
            clock: Some(Box::new(move || start.elapsed().as_secs_f64())),
            low_cpu: true,
            ..Options::default()
        };
        Ok(Self {
            session: Session::new(fixed, lang, options)?,
            done: String::new(),
            open: String::new(),
            _models: models,
            _file: file,
        })
    }

    fn take_in(&mut self, events: Vec<Event>) {
        for e in events {
            match e {
                Event::Commit(w) => {
                    write(&mut self.done, &w);
                    self.open.clear();
                }
                Event::Replace(w) => {
                    self.done.clear();
                    write(&mut self.done, &w);
                }
                Event::Partial { open, tail } => {
                    // Nối tiếp vào phần đã chốt để biết có cần dấu cách ở chỗ nối không.
                    let mut all = self.done.clone();
                    write(&mut all, &open);
                    write(&mut all, &tail);
                    self.open = all.split_off(self.done.len());
                }
                Event::Eou { .. } => {}
            }
        }
    }

    fn text(&self) -> String {
        format!("{}{}", self.done, self.open)
    }
}

#[no_mangle]
pub unsafe extern "C" fn pv_ear_open(
    model: *const c_char,
    vad: *const c_char,
    lang: *const c_char,
) -> *mut PvEar {
    match PvEar::new(take(model), take(vad), take(lang)) {
        Ok(ear) => Box::into_raw(Box::new(ear)),
        Err(_) => std::ptr::null_mut(),
    }
}

/// Âm thanh 16 kHz, một kênh, từ -1 tới 1. Trả `true` khi chữ nghe được vừa đổi.
#[no_mangle]
pub unsafe extern "C" fn pv_ear_push(ear: &mut PvEar, pcm: *const f32, n: usize) -> bool {
    if pcm.is_null() || n == 0 {
        return false;
    }
    let before = ear.text();
    let events = ear.session.push(std::slice::from_raw_parts(pcm, n));
    ear.take_in(events);
    ear.text() != before
}

#[no_mangle]
pub unsafe extern "C" fn pv_ear_text(ear: &PvEar) -> *mut c_char {
    give(ear.text())
}

/// Chốt cả câu. Sau đó chỉ còn việc gọi `pv_ear_free`.
#[no_mangle]
pub unsafe extern "C" fn pv_ear_finish(ear: &mut PvEar) -> *mut c_char {
    let events = ear.session.finish();
    ear.take_in(events);
    give(ear.text())
}

#[no_mangle]
pub unsafe extern "C" fn pv_ear_free(ear: *mut PvEar) {
    if !ear.is_null() {
        drop(Box::from_raw(ear));
    }
}

/// Khối nhớ lớn xin thẳng từ hệ máy và trả lại ngay. Bộ cấp phát có sẵn giữ lại khối đã dùng:
/// nghe xong một câu trên máy Apple vẫn chiếm 100 MB, cách này còn khoảng 10 MB. Máy 32 bit
/// dùng kiểu tham số khác cho `mmap` nên giữ bộ cấp phát có sẵn.
struct Roomy;

#[global_allocator]
static MEMORY: Roomy = Roomy;

#[cfg(any(all(unix, target_pointer_width = "64"), target_os = "android"))]
const LARGE: usize = 32 << 10;
#[cfg(not(any(all(unix, target_pointer_width = "64"), target_os = "android")))]
const LARGE: usize = usize::MAX;

#[cfg(any(all(unix, target_pointer_width = "64"), target_os = "android"))]
unsafe fn get(n: usize) -> *mut u8 {
    // Đọc và ghi; vùng riêng, không gắn với tệp nào.
    let private = if cfg!(target_vendor = "apple") {
        0x1002
    } else {
        0x22
    };
    let p = crate::os::mmap(std::ptr::null_mut(), n, 3, private, -1, 0);
    if p as isize == -1 {
        std::ptr::null_mut()
    } else {
        p
    }
}
#[cfg(any(all(unix, target_pointer_width = "64"), target_os = "android"))]
unsafe fn put(p: *mut u8, n: usize) {
    crate::os::munmap(p, n);
}
#[cfg(not(any(all(unix, target_pointer_width = "64"), target_os = "android")))]
unsafe fn get(_: usize) -> *mut u8 {
    std::ptr::null_mut()
}
#[cfg(not(any(all(unix, target_pointer_width = "64"), target_os = "android")))]
unsafe fn put(_: *mut u8, _: usize) {}

// Trang nhớ của hệ máy bắt đầu ở bội số của 4 KB, đủ cho mọi kiểu dữ liệu ở đây.
fn large(l: &Layout) -> bool {
    l.size() >= LARGE && l.align() <= 4096
}

unsafe impl GlobalAlloc for Roomy {
    unsafe fn alloc(&self, l: Layout) -> *mut u8 {
        if large(&l) {
            get(l.size())
        } else {
            System.alloc(l)
        }
    }
    unsafe fn alloc_zeroed(&self, l: Layout) -> *mut u8 {
        if large(&l) {
            get(l.size()) // hệ máy giao trang nhớ đã xoá trắng
        } else {
            System.alloc_zeroed(l)
        }
    }
    unsafe fn dealloc(&self, p: *mut u8, l: Layout) {
        if large(&l) {
            put(p, l.size());
        } else {
            System.dealloc(p, l);
        }
    }
    unsafe fn realloc(&self, p: *mut u8, l: Layout, n: usize) -> *mut u8 {
        let new = Layout::from_size_align_unchecked(n, l.align());
        if !large(&l) && !large(&new) {
            return System.realloc(p, l, n);
        }
        let q = self.alloc(new);
        if !q.is_null() {
            std::ptr::copy_nonoverlapping(p, q, l.size().min(n));
            self.dealloc(p, l);
        }
        q
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::ffi::{CStr, CString};

    #[test]
    fn thieu_tep_thi_tra_null() {
        let none = CString::new("khong-co").unwrap();
        assert!(unsafe { pv_ear_open(none.as_ptr(), none.as_ptr(), none.as_ptr()) }.is_null());
        unsafe { pv_ear_free(std::ptr::null_mut()) };
    }

    #[test]
    fn khoi_nho_lon_dan_co_giu_noi_dung() {
        let mut v: Vec<u32> = Vec::new();
        v.extend(0..200_000);
        v.truncate(5_000);
        v.shrink_to_fit();
        assert!(v.iter().copied().eq(0..5_000));
        assert!(vec![0u8; 1 << 20].iter().all(|&b| b == 0));
    }

    /// Cần mô hình và một tệp WAV 16 kHz: PV_WAV=... PV_LANG=vi cargo test --features speech
    /// Chạy trên máy khác thì chỉ nơi để mô hình bằng PV_SPEECH, có dấu / ở cuối.
    #[test]
    fn nghe_mot_tep() {
        let Ok(wav) = std::env::var("PV_WAV") else {
            return;
        };
        let lang = std::env::var("PV_LANG").unwrap();
        let folder = std::env::var("PV_SPEECH").unwrap_or_else(|_| {
            concat!(env!("CARGO_MANIFEST_DIR"), "/../../data/speech/").to_owned()
        });
        let c = |s: String| CString::new(s).unwrap();
        let (m, v) = (
            c(format!("{folder}{lang}.tzf")),
            c(format!("{folder}vad.onnx")),
        );
        let pcm: Vec<f32> = std::fs::read(wav).unwrap()[44..]
            .as_chunks::<2>()
            .0
            .iter()
            .map(|b| f32::from(i16::from_le_bytes(*b)) / 32768.0)
            .collect();
        unsafe {
            let ear = pv_ear_open(m.as_ptr(), v.as_ptr(), c(lang).as_ptr());
            assert!(!ear.is_null());
            for x in pcm.chunks(1600) {
                if pv_ear_push(&mut *ear, x.as_ptr(), x.len()) {
                    println!("{}", CStr::from_ptr(pv_ear_text(&*ear)).to_str().unwrap());
                }
            }
            let end = pv_ear_finish(&mut *ear);
            println!("= {}", CStr::from_ptr(end).to_str().unwrap());
            pv_ear_free(ear);
        }
    }
}
