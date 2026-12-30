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

/// Một hàng 12 byte: chỗ bắt đầu của dòng và của khoá, rồi độ dài mỗi thứ. Dùng số nhỏ vì bàn
/// phím iOS bị giới hạn bộ nhớ, và ghi thẳng ra tệp được.
struct Row {
    line: Range<usize>,
    key: Range<usize>,
}
const ROW: usize = 12;

impl Row {
    fn read(rows: &[u8], i: usize) -> Self {
        let b = &rows[i * ROW..(i + 1) * ROW];
        let [line, key] = [word32(b, 0), word32(b, 1)];
        let short = |at| usize::from(u16::from_le_bytes([b[at], b[at + 1]]));
        Self {
            line: line..line + short(8),
            key: key..key + short(10),
        }
    }

    fn write(&self, out: &mut Vec<u8>) {
        for at in [self.line.start, self.key.start] {
            out.extend((at as u32).to_le_bytes());
        }
        for n in [self.line.len(), self.key.len()] {
            out.extend((n as u16).to_le_bytes());
        }
    }
}

/// Số nguyên 32 bit thứ `i` trong `b`.
fn word32(b: &[u8], i: usize) -> usize {
    u32::from_le_bytes([b[i * 4], b[i * 4 + 1], b[i * 4 + 2], b[i * 4 + 3]]) as usize
}

type Bytes = Cow<'static, [u8]>;

/// Đầu tệp từ điển đã lập sẵn bảng tra. Đổi cách xếp thì đổi số này.
const MAGIC: &[u8; 4] = b"PVD1";
const HEAD: usize = 4 * (4 + 27);

pub struct Dict {
    text: Bytes,
    /// Khoá không dấu (`xue sheng`) của mọi mục, nối liền nhau.
    keys: Cow<'static, str>,
    /// Các `Row`, xếp theo chữ cái đầu, rồi tần suất giảm dần.
    rows: Bytes,
    /// `buckets[c - 'a']..buckets[c - 'a' + 1]` là các hàng bắt đầu bằng chữ `c`.
    buckets: [usize; 27],
    /// Số thứ tự hàng (u32), xếp theo chữ giản thể rồi tần suất giảm dần.
    by_text: Bytes,
}

impl Dict {
    pub fn seed() -> Self {
        Self::parse(SEED).expect("bộ từ khởi đầu phải hợp lệ")
    }

    pub fn parse(text: impl Into<Cow<'static, str>>) -> Result<Self, DictError> {
        let text: Cow<'static, str> = text.into();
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
            if line.len().max(keys.len() - key_start) > usize::from(u16::MAX) {
                return Err(fail("dòng quá dài"));
            }
            rows.push((
                first,
                entry.freq,
                Row {
                    line: range,
                    key: key_start..keys.len(),
                },
            ));
        }
        rows.sort_by_key(|(first, freq, _)| (*first, std::cmp::Reverse(*freq)));
        let buckets = std::array::from_fn(|c| {
            let c = b'a' + c as u8;
            rows.partition_point(|r| r.0 < c)
        });
        let mut order: Vec<(&str, std::cmp::Reverse<u32>, u32)> = rows
            .iter()
            .enumerate()
            .map(|(i, (_, freq, row))| {
                let line = &text[row.line.clone()];
                let word = line.split('|').next().unwrap_or(line);
                (word, std::cmp::Reverse(*freq), i as u32)
            })
            .collect();
        order.sort_unstable();
        let by_text: Vec<u8> = order.iter().flat_map(|o| o.2.to_le_bytes()).collect();
        let mut table = Vec::with_capacity(rows.len() * ROW);
        rows.iter().for_each(|r| r.2.write(&mut table));
        Ok(Self {
            text: match text {
                Cow::Borrowed(t) => Cow::Borrowed(t.as_bytes()),
                Cow::Owned(t) => Cow::Owned(t.into_bytes()),
            },
            keys: Cow::Owned(keys),
            rows: Cow::Owned(table),
            buckets,
            by_text: Cow::Owned(by_text),
        })
    }

    /// Ghi ra dạng đã lập sẵn bảng tra. Dòng và khoá xếp lại theo thứ tự hàng để những từ hay
    /// gặp nằm gần nhau: máy chỉ phải nạp ít trang nhớ.
    pub fn pack(&self) -> Vec<u8> {
        let (mut text, mut keys, mut rows) = (Vec::new(), String::new(), Vec::new());
        for i in 0..self.len() {
            let r = Row::read(&self.rows, i);
            let (line, key) = (text.len(), keys.len());
            text.extend(&self.text[r.line]);
            keys.push_str(&self.keys[r.key]);
            Row {
                line: line..text.len(),
                key: key..keys.len(),
            }
            .write(&mut rows);
        }
        let mut out = MAGIC.to_vec();
        for n in [self.len(), keys.len(), text.len()]
            .iter()
            .chain(&self.buckets)
        {
            out.extend((*n as u32).to_le_bytes());
        }
        for part in [&rows, &self.by_text[..], keys.as_bytes(), &text] {
            out.extend(part);
        }
        out
    }

    /// Mở dạng `pack` đã ghi, không chép gì vào RAM. `None` nếu không phải dạng đó.
    pub fn open(file: &'static [u8]) -> Option<Self> {
        let head = file.get(..HEAD)?.strip_prefix(MAGIC)?;
        let (n, keys, text) = (word32(head, 0), word32(head, 1), word32(head, 2));
        let buckets: [usize; 27] = std::array::from_fn(|i| word32(head, 3 + i));
        let mut rest = &file[HEAD..];
        let mut part = |len: usize| {
            let p;
            (p, rest) = rest.split_at_checked(len)?;
            Some(p)
        };
        let (rows, by_text) = (part(n.checked_mul(ROW)?)?, part(n.checked_mul(4)?)?);
        let (keys, text) = (std::str::from_utf8(part(keys)?).ok()?, part(text)?);
        let sound = keys.is_ascii() && buckets.is_sorted() && buckets[26] == n;
        sound.then_some(Self {
            text: Cow::Borrowed(text),
            keys: Cow::Borrowed(keys),
            rows: Cow::Borrowed(rows),
            buckets,
            by_text: Cow::Borrowed(by_text),
        })
    }

    /// Thêm từ riêng của người dùng vào từ điển đã lập sẵn.
    pub fn extended(self, extra: &str) -> Self {
        if extra
            .lines()
            .all(|l| l.trim().is_empty() || l.starts_with('#'))
        {
            return self;
        }
        let lines: Vec<&str> = (0..self.len())
            .filter_map(|i| std::str::from_utf8(self.line(i)).ok())
            .collect();
        Self::with_extra(lines.join("\n"), extra).unwrap_or(self)
    }

    fn line(&self, i: usize) -> &[u8] {
        self.text.get(Row::read(&self.rows, i).line).unwrap_or(b"")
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
        self.rows.len() / ROW
    }

    pub fn is_empty(&self) -> bool {
        self.rows.is_empty()
    }

    /// Khoá không dấu và số thứ tự của mọi mục có âm đầu bắt đầu bằng `letter`,
    /// tần suất cao trước. Chỉ gọi `entry` cho mục đã khớp vì phải tách dòng.
    pub(crate) fn bucket(&self, letter: u8) -> impl Iterator<Item = (&str, usize)> {
        let range = match letter {
            b'a'..=b'z' => {
                let c = usize::from(letter - b'a');
                self.buckets[c]..self.buckets[c + 1]
            }
            _ => 0..0,
        };
        range.filter_map(|i| Some((self.keys.get(Row::read(&self.rows, i).key)?, i)))
    }

    /// Dòng hỏng (tệp bị sửa) thành mục trống thay vì làm sập bàn phím.
    pub(crate) fn entry(&self, i: usize) -> Entry<'_> {
        let line = std::str::from_utf8(self.line(i)).ok().and_then(split_line);
        line.unwrap_or(Entry {
            simplified: "",
            traditional: "",
            pinyin: "",
            hanviet: "",
            freq: 0,
            pos: 'x',
            gloss: "",
        })
    }

    pub fn entries(&self) -> impl Iterator<Item = Entry<'_>> {
        (0..self.len()).map(|i| self.entry(i))
    }

    /// Tìm theo chữ giản thể; chữ đa âm lấy cách đọc hay gặp nhất.
    pub fn find(&self, simplified: &str) -> Option<Entry<'_>> {
        let at = |k: usize| self.entry(word32(&self.by_text, k));
        let (mut low, mut high) = (0, self.len());
        while low < high {
            let mid = (low + high) / 2;
            if at(mid).simplified < simplified {
                low = mid + 1;
            } else {
                high = mid;
            }
        }
        if low == self.len() {
            return None;
        }
        let e = at(low);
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
