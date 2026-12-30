//! Rotrix (rotary + matrix): trí nhớ cá nhân có ngữ cảnh.
//!
//! Mỗi lần người dùng chèn một từ, mấy từ đứng trước nó thành một *khoá*, từ vừa chèn là
//! *giá trị*. Khi gõ tiếp, ngữ cảnh hiện tại thành *câu hỏi*, so với mọi khoá cùng lúc rồi
//! cộng dồn theo softmax. Đây đúng là phép chú ý có mã hoá vị trí xoay của Transformer, nhưng
//! chỉ một lớp và không có trọng số nào phải huấn luyện: vectơ của từ sinh từ mã băm, còn
//! "kiến thức" là chính những gì đã gõ. Vì vậy nó học ngay từ lần đầu và quên được hết.
//!
//! Khoá là số nguyên 8 bit nằm liền nhau trong RAM (512 KB) để CPU quét bằng lệnh vectơ. Trên
//! đĩa chỉ có một tệp chữ ghi nối đuôi, đọc lại được bằng mắt thường.

use crate::lang::Word;
use std::collections::HashMap;

/// Số từ đứng trước được nhìn tới.
pub const SPAN: usize = 4;
/// Số lần gõ gần nhất được giữ.
pub const SLOTS: usize = 8192;
const DIM: usize = 64;
/// Từ càng xa càng nhẹ.
const NEAR: [f32; SPAN] = [1.0, 0.8, 0.6, 0.45];
/// Độ dài vectơ khoá sau khi làm tròn về số nguyên.
const NORM: f32 = 320.0;
const SHARP: f32 = 12.0;
/// Giống dưới mức này là trùng hợp ngẫu nhiên.
const LEAST: f32 = 0.6;
/// Điểm cộng khi trí nhớ chắc chắn hoàn toàn.
const FULL: f32 = 900.0;

type Key = [i8; DIM];

#[derive(Default)]
pub struct Rotrix {
    keys: Vec<Key>,
    values: Vec<u32>,
    /// Ô sẽ ghi tiếp khi đã đầy.
    at: usize,
    words: Vec<String>,
    ids: HashMap<String, u32>,
}

/// 64 bit ngẫu nhiên nhưng cố định cho một chuỗi.
fn hash(s: &str) -> u64 {
    let h = s.bytes().fold(0xcbf2_9ce4_8422_2325_u64, |h, b| {
        (h ^ u64::from(b)).wrapping_mul(0x0100_0000_01b3)
    });
    let h = (h ^ (h >> 30)).wrapping_mul(0xbf58_476d_1ce4_e5b9);
    let h = (h ^ (h >> 27)).wrapping_mul(0x94d0_49bb_1331_11eb);
    h ^ (h >> 31)
}

/// Ngữ cảnh thành một vectơ: mỗi từ xoay một góc theo khoảng cách tới con trỏ, nên cùng
/// những từ đó mà khác thứ tự thì ra vectơ khác.
fn encode(before: &[Word]) -> Key {
    let mut sum = [0f32; DIM];
    for (d, w) in before.iter().rev().take(SPAN).enumerate() {
        let (text, pos) = (hash(&w.text), hash(w.pos.encode_utf8(&mut [0; 4])));
        let sign = |bits: u64, i: usize| if bits >> i & 1 == 1 { 1.0 } else { -1.0 };
        // Từ loại góp một phần nhỏ: 他想喝 vẫn hơi giống 我想喝.
        let v = |i: usize| (3.0 * sign(text, i) + sign(pos, i)) * NEAR[d];
        for i in (0..DIM).step_by(2) {
            let angle = d as f32 * 10000f32.powf(-(i as f32) / DIM as f32);
            let (sin, cos) = angle.sin_cos();
            sum[i] += v(i) * cos - v(i + 1) * sin;
            sum[i + 1] += v(i) * sin + v(i + 1) * cos;
        }
    }
    let norm = sum.iter().map(|x| x * x).sum::<f32>().sqrt().max(1e-6);
    sum.map(|x| (x / norm * NORM).round().clamp(-127.0, 127.0) as i8)
}

fn dot(a: &Key, b: &Key) -> i32 {
    a.iter()
        .zip(b)
        .map(|(x, y)| i32::from(i16::from(*x) * i16::from(*y)))
        .sum()
}

impl Rotrix {
    pub fn len(&self) -> usize {
        self.keys.len()
    }

    pub fn is_empty(&self) -> bool {
        self.keys.is_empty()
    }

    /// Nhớ rằng `word` đã được chèn sau `before`. Đầy thì đè lên lần cũ nhất.
    pub fn remember(&mut self, before: &[Word], word: &str) {
        if before.is_empty() {
            return;
        }
        let id = *self.ids.entry(word.to_string()).or_insert_with(|| {
            self.words.push(word.to_string());
            self.words.len() as u32 - 1
        });
        let key = encode(before);
        if self.keys.len() < SLOTS {
            self.keys.push(key);
            self.values.push(id);
        } else {
            self.keys[self.at] = key;
            self.values[self.at] = id;
        }
        self.at = (self.at + 1) % SLOTS;
    }

    /// Điểm cộng cho những từ người dùng hay viết trong ngữ cảnh giống thế này.
    pub fn attend(&self, before: &[Word]) -> HashMap<&str, i64> {
        if before.is_empty() || self.is_empty() {
            return HashMap::new();
        }
        let query = encode(before);
        let mut mass: HashMap<u32, f32> = HashMap::new();
        // Một phần "không nhớ gì", để mới gặp một lần thì chưa chắc hẳn.
        let mut total = 1.0;
        for (i, (key, id)) in self.keys.iter().zip(&self.values).enumerate() {
            let like = dot(&query, key) as f32 / (NORM * NORM);
            if like < LEAST {
                continue;
            }
            let age = (self.at + SLOTS - 1 - i) % SLOTS;
            let w = (SHARP * (like - 1.0)).exp() * 0.5f32.powf(age as f32 / 2048.0);
            *mass.entry(*id).or_default() += w;
            total += w;
        }
        mass.into_iter()
            .map(|(id, w)| (self.words[id as usize].as_str(), (FULL * w / total) as i64))
            .collect()
    }
}
