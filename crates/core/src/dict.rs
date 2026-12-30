//! Từ điển. Định dạng mỗi dòng (UTF-8, `#` là chú thích):
//!
//! ```text
//! giản|phồn|pin1 yin1|hán việt|tần suất 0-1000|từ loại|nghĩa tiếng Việt
//! ```
//!
//! Cột phồn để trống khi giống giản thể. Cột Hán Việt được phép trống.
//! Từ loại là một chữ, xem `data/grammar.txt`; `?` khi không rõ.

use crate::pinyin::{mark_tone, split_tone};
use std::borrow::Cow;
use std::ops::Range;

/// Bộ từ khởi đầu, soạn tay cho dự án này.
pub const SEED: &str = include_str!("../data/seed.txt");

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Entry<'a> {
    pub simplified: &'a str,
    pub traditional: &'a str,
    pub pinyin: &'a str,
    pub hanviet: &'a str,
    pub freq: u32,
    pub pos: char,
    pub gloss: &'a str,
}

impl Entry<'_> {
    pub fn pinyin_marked(&self) -> String {
        self.pinyin
            .split(' ')
            .map(|s| {
                let (base, tone) = split_tone(s);
                mark_tone(&base, tone)
            })
            .collect::<Vec<_>>()
            .join(" ")
    }
}

#[derive(Debug, PartialEq, Eq)]
pub struct DictError {
    pub line: usize,
    pub reason: &'static str,
}

impl std::fmt::Display for DictError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "từ điển lỗi ở dòng {}: {}", self.line, self.reason)
    }
}
impl std::error::Error for DictError {}

/// Vị trí trong `text` và `keys`. Dùng u32 vì bàn phím iOS bị giới hạn bộ nhớ.
struct Row {
    line: Range<u32>,
    key: Range<u32>,
}

fn slice<'a>(s: &'a str, r: &Range<u32>) -> &'a str {
    &s[r.start as usize..r.end as usize]
}

pub struct Dict {
    text: Cow<'static, str>,
    /// Khoá không dấu (`xue sheng`) của mọi mục, nối liền nhau.
    keys: String,
    /// Xếp theo chữ cái đầu, rồi tần suất giảm dần.
    rows: Vec<Row>,
    /// `buckets[c - 'a']` là khoảng các hàng bắt đầu bằng chữ `c`.
    buckets: [Range<usize>; 26],
    /// Số thứ tự hàng, xếp theo chữ giản thể rồi tần suất giảm dần.
    by_text: Vec<u32>,
}

impl Dict {
    pub fn seed() -> Self {
        Self::parse(SEED).expect("bộ từ khởi đầu phải hợp lệ")
    }

    pub fn parse(text: impl Into<Cow<'static, str>>) -> Result<Self, DictError> {
        let text = text.into();
        let mut keys = String::new();
        let mut rows: Vec<(u8, u32, Row)> = Vec::new();
        let mut start = 0;
        for (i, raw) in text.split_inclusive('\n').enumerate() {
            let line = raw.trim_end_matches(['\n', '\r']);
            let range = start..start + line.len();
            start += raw.len();
            if line.is_empty() || line.starts_with('#') {
                continue;
            }
            let fail = |reason| DictError {
                line: i + 1,
                reason,
            };
            let entry = split_line(line)
                .ok_or_else(|| fail("cần 7 cột ngăn bởi |, tần suất là số, từ loại là một chữ"))?;
            let key_start = keys.len();
            for (j, syl) in entry.pinyin.split(' ').enumerate() {
                if j > 0 {
                    keys.push(' ');
                }
                // Hầu hết âm có dạng `hao3`; dạng lạ hơn (`lu:4`, `Lü4`) đi đường chậm.
                let base = syl.trim_end_matches(|c: char| ('1'..='5').contains(&c));
                let plain = |s: &str| !s.is_empty() && s.bytes().all(|b| b.is_ascii_lowercase());
                if plain(base) && syl.len() - base.len() <= 1 {
                    keys.push_str(base);
                } else {
                    let (base, _) = split_tone(syl);
                    if !plain(&base) {
                        return Err(fail("pinyin không hợp lệ"));
                    }
                    keys.push_str(&base);
                }
            }
            let first = keys.as_bytes()[key_start];
            rows.push((
                first,
                entry.freq,
                Row {
                    line: range.start as u32..range.end as u32,
                    key: key_start as u32..keys.len() as u32,
                },
            ));
        }
        rows.sort_by_key(|(first, freq, _)| (*first, std::cmp::Reverse(*freq)));
        let buckets = std::array::from_fn(|c| {
            let c = b'a' + c as u8;
            rows.partition_point(|r| r.0 < c)..rows.partition_point(|r| r.0 <= c)
        });
        let mut order: Vec<(&str, std::cmp::Reverse<u32>, u32)> = rows
            .iter()
            .enumerate()
            .map(|(i, (_, freq, row))| {
                let line = slice(&text, &row.line);
                let word = line.split('|').next().unwrap_or(line);
                (word, std::cmp::Reverse(*freq), i as u32)
            })
            .collect();
        order.sort_unstable();
        let by_text = order.into_iter().map(|o| o.2).collect();
        let rows = rows.into_iter().map(|r| r.2).collect();
        Ok(Self {
            text,
            keys,
            rows,
            buckets,
            by_text,
        })
    }

    /// Từ điển nền cộng từ riêng của người dùng. Từ riêng đè mục nền cùng chữ cùng âm;
    /// dòng viết sai bị bỏ qua để một lỗi gõ không làm hỏng cả bàn phím.
    pub fn with_extra(base: impl Into<Cow<'static, str>>, extra: &str) -> Result<Self, DictError> {
        let id = |l: &str| split_line(l).map(|e| (e.simplified.to_string(), e.pinyin.to_string()));
        let mine: std::collections::HashMap<_, &str> = extra
            .lines()
            .map(str::trim)
            .filter(|l| Self::parse(l.to_string()).is_ok_and(|d| d.len() == 1))
            .filter_map(|l| Some((id(l)?, l)))
            .collect();
        let base = base.into();
        if mine.is_empty() {
            return Self::parse(base);
        }
        let kept = base
            .lines()
            .filter(|l| id(l).is_none_or(|k| !mine.contains_key(&k)));
        let text: Vec<&str> = mine.values().copied().chain(kept).collect();
        Self::parse(text.join("\n"))
    }

    pub fn len(&self) -> usize {
        self.rows.len()
    }

    pub fn is_empty(&self) -> bool {
        self.rows.is_empty()
    }

    /// Khoá không dấu và số thứ tự của mọi mục có âm đầu bắt đầu bằng `letter`,
    /// tần suất cao trước. Chỉ gọi `entry` cho mục đã khớp vì phải tách dòng.
    pub(crate) fn bucket(&self, letter: u8) -> impl Iterator<Item = (&str, usize)> {
        let range = match letter {
            b'a'..=b'z' => self.buckets[usize::from(letter - b'a')].clone(),
            _ => 0..0,
        };
        range.map(|i| (slice(&self.keys, &self.rows[i].key), i))
    }

    pub(crate) fn entry(&self, i: usize) -> Entry<'_> {
        split_line(slice(&self.text, &self.rows[i].line)).expect("đã kiểm khi nạp")
    }

    pub fn entries(&self) -> impl Iterator<Item = Entry<'_>> {
        (0..self.rows.len()).map(|i| self.entry(i))
    }

    /// Tìm theo chữ giản thể; chữ đa âm lấy cách đọc hay gặp nhất.
    pub fn find(&self, simplified: &str) -> Option<Entry<'_>> {
        let at = self
            .by_text
            .partition_point(|&i| self.entry(i as usize).simplified < simplified);
        let e = self.entry(*self.by_text.get(at)? as usize);
        (e.simplified == simplified).then_some(e)
    }
}

fn split_line(line: &str) -> Option<Entry<'_>> {
    let mut cols = line.splitn(7, '|');
    let simplified = cols.next().filter(|s| !s.is_empty())?;
    let traditional = cols.next()?;
    let pinyin = cols.next()?;
    let hanviet = cols.next()?;
    let freq = cols.next()?.parse().ok()?;
    let mut pos = cols.next()?.chars();
    let pos = pos.next().filter(|_| pos.as_str().is_empty())?;
    let gloss = cols.next()?;
    let traditional = if traditional.is_empty() {
        simplified
    } else {
        traditional
    };
    Some(Entry {
        simplified,
        traditional,
        pinyin,
        hanviet,
        freq,
        pos,
        gloss,
    })
}
