//! Thói quen trên máy. Mỗi từ vừa gõ là một dòng nối vào cuối `rotrix.log`:
//! `mấy từ đứng trước<TAB>từ`. Ghi nối đuôi là kiểu ghi nhanh nhất của ổ flash, và mất điện
//! giữa chừng thì chỉ hỏng dòng cuối. `learned.txt` là bảng đếm gộp của những dòng đã cũ.

use crate::lang::Word;
use std::io::Write;
use std::path::{Path, PathBuf};

const HEAD: &str = "# đã đếm ";

pub struct Memory {
    counts: PathBuf,
    log: PathBuf,
    fresh: String,
}

impl Memory {
    /// Trả về kho nhớ, bảng đếm, các dòng nhật ký, và số dòng đầu đã nằm trong bảng đếm.
    pub fn open(folder: &Path) -> (Self, String, Vec<String>, usize) {
        let new = Self {
            counts: folder.join("learned.txt"),
            log: folder.join("rotrix.log"),
            fresh: String::new(),
        };
        let read = |p: &Path| {
            let bytes = std::fs::read(p).unwrap_or_default();
            String::from_utf8_lossy(&bytes).into_owned()
        };
        let log = read(&new.log);
        let counted = log
            .lines()
            .next()
            .and_then(|l| l.strip_prefix(HEAD)?.parse().ok())
            .unwrap_or(0);
        let notes = log.lines().filter(|l| !l.starts_with(HEAD));
        let notes = notes.map(str::to_string).collect();
        let counts = read(&new.counts);
        (new, counts, notes, counted)
    }

    pub fn note(&mut self, before: &[Word], word: &str) {
        let before: Vec<&str> = before.iter().map(|w| w.text.as_str()).collect();
        self.fresh += &format!("{}\t{word}\n", before.join(" "));
    }

    /// Hỏng việc ghi cũng không được làm hỏng việc gõ, nên lỗi bị bỏ qua.
    pub fn save(&mut self) {
        let fresh = std::mem::take(&mut self.fresh);
        if fresh.is_empty() {
            return;
        }
        let mut how = std::fs::OpenOptions::new();
        how.create(true).append(true);
        #[cfg(unix)]
        std::os::unix::fs::OpenOptionsExt::mode(&mut how, 0o600);
        // Một lần ghi duy nhất, nên hai tiến trình cùng ghi cũng không xen dòng của nhau.
        let _ = how
            .open(&self.log)
            .and_then(|mut f| f.write_all(fresh.as_bytes()));
    }

    /// Nhật ký dài quá thì dồn số đếm vào bảng và chỉ giữ những dòng mới nhất.
    pub fn fold(&self, counts: &str, keep: &[String]) {
        let log = format!("{HEAD}{}\n{}\n", keep.len(), keep.join("\n"));
        let _ = replace(&self.counts, counts).and_then(|()| replace(&self.log, &log));
    }

    pub fn erase(&mut self) {
        self.fresh.clear();
        let _ = std::fs::remove_file(&self.counts);
        let _ = std::fs::remove_file(&self.log);
    }
}

/// Ghi ra tệp tạm rồi đổi tên, nên không bao giờ có tệp viết dở.
fn replace(path: &Path, text: &str) -> std::io::Result<()> {
    let temp = path.with_extension("tmp");
    let mut how = std::fs::OpenOptions::new();
    how.create(true).write(true).truncate(true);
    #[cfg(unix)]
    std::os::unix::fs::OpenOptionsExt::mode(&mut how, 0o600);
    how.open(&temp)?.write_all(text.as_bytes())?;
    std::fs::rename(temp, path)
}
