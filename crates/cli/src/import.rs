//! Đổi từ điển dạng CEDICT (như CVDICT) sang định dạng của PinViet.
//! Tần suất và từ loại lấy từ `dict.txt` của jieba nếu có.

use pinviet_core::{pinyin, Dict, SEED};
use std::collections::{HashMap, HashSet};
use std::fmt::Write;

/// Trả về từ điển và số dòng bị bỏ qua. Mục soạn tay luôn thắng mục nhập.
pub fn convert(cedict: &str, jieba: &str) -> (String, usize) {
    let stats: HashMap<&str, (u32, char)> = jieba
        .lines()
        .filter_map(|l| {
            let mut f = l.split(' ');
            let (word, count) = (f.next()?, f.next()?.parse::<f64>().ok()?);
            // Thang log: 的 (hơn 300 nghìn lần) ≈ 950, từ gặp 1 lần ≈ 50.
            let freq = ((count + 1.0).ln() * 75.0).min(1000.0) as u32;
            Some((word, (freq, map_pos(f.next().unwrap_or("")))))
        })
        .collect();

    let seed = Dict::seed();
    let mut have = HashSet::new();
    let mut known = HashSet::new();
    let mut hanviet: HashMap<(&str, &str), &str> = HashMap::new();
    for e in seed.entries() {
        have.insert((e.simplified.to_string(), e.pinyin.to_string()));
        known.insert(e.simplified);
        if e.simplified.chars().count() == 1 {
            hanviet.insert((e.simplified, e.pinyin), e.hanviet);
        }
    }

    // Gom các dòng cùng chữ, cùng âm: nghĩa thật thắng "biến thể của…" và họ người.
    let mut skipped = 0;
    let mut order: Vec<Item> = Vec::new();
    let mut index: HashMap<(&str, String), usize> = HashMap::new();
    for line in cedict
        .lines()
        .filter(|l| !l.starts_with('#') && !l.trim().is_empty())
    {
        let Some(item) = parse_line(line) else {
            skipped += 1;
            continue;
        };
        match index.get(&(item.simp, item.pin.clone())) {
            Some(&i) if item.rank < order[i].rank => order[i] = item,
            Some(_) => {}
            None => {
                index.insert((item.simp, item.pin.clone()), order.len());
                order.push(item);
            }
        }
    }

    let readings = Readings::count(&order, &stats);
    let mut out = format!(
        "{}\n# Phần dưới nhập từ từ điển dạng CEDICT.\n",
        SEED.trim_end()
    );
    for Item {
        trad,
        simp,
        pin,
        gloss,
        ..
    } in &order
    {
        if have.contains(&(simp.to_string(), pin.clone())) {
            continue;
        }
        let (freq, pos) = stats.get(simp).copied().unwrap_or((30, '?'));
        let freq = if known.contains(simp) {
            // Người soạn đã chọn âm chính cho chữ này, âm còn lại là âm hiếm.
            freq / 4
        } else {
            readings.adjust(simp, pin, freq)
        };
        // Chỉ ghép âm Hán Việt khi biết chắc từng chữ, không đoán.
        let reading: Option<Vec<&str>> = simp
            .char_indices()
            .zip(pin.split(' '))
            .map(|((i, c), p)| hanviet.get(&(&simp[i..i + c.len_utf8()], p)).copied())
            .collect();
        let reading = reading.unwrap_or_default().join(" ");
        let trad = if trad == simp { "" } else { trad };
        let _ = writeln!(out, "{simp}|{trad}|{pin}|{reading}|{freq}|{pos}|{gloss}");
    }
    (out, skipped)
}

struct Item<'a> {
    trad: &'a str,
    simp: &'a str,
    pin: String,
    gloss: String,
    /// 0: nghĩa thường, 1: họ người, 2: biến thể của chữ khác.
    rank: u8,
}

/// Mỗi chữ hay đọc âm nào, đếm qua các từ nhiều chữ. Tần suất của jieba không
/// phân biệt âm, nên 见 (jiàn) sẽ kéo cả âm hiếm xiàn lên đầu nếu không chia lại.
struct Readings {
    by_char: HashMap<char, HashMap<String, f64>>,
}

impl Readings {
    fn count(items: &[Item], stats: &HashMap<&str, (u32, char)>) -> Self {
        let mut by_char: HashMap<char, HashMap<String, f64>> = HashMap::new();
        for it in items {
            let single = !it.pin.contains(' ');
            // Mỗi âm có sẵn một phiếu nhỏ để không âm nào bằng 0.
            let vote = if single {
                0.5
            } else {
                f64::from(stats.get(it.simp).map_or(1, |s| s.0)) / 100.0
            };
            for (c, p) in it.simp.chars().zip(it.pin.split(' ')) {
                *by_char
                    .entry(c)
                    .or_default()
                    .entry(p.to_string())
                    .or_default() += vote;
            }
        }
        Self { by_char }
    }

    fn adjust(&self, simp: &str, pin: &str, freq: u32) -> u32 {
        let mut chars = simp.chars();
        let (Some(c), None) = (chars.next(), chars.next()) else {
            return freq;
        };
        let Some(all) = self.by_char.get(&c) else {
            return freq;
        };
        // Thanh nhẹ là biến âm trong từ ghép, không phải cách đọc riêng.
        let total: f64 = all
            .iter()
            .filter(|(p, _)| !p.ends_with('5'))
            .map(|x| x.1)
            .sum();
        let share = all.get(pin).copied().unwrap_or(0.0) / total.max(0.5);
        (f64::from(freq) + share.clamp(0.001, 1.0).ln() * 150.0).max(10.0) as u32
    }
}

/// `Phồn Giản [pin1 yin1] /nghĩa/nghĩa/`
fn parse_line(line: &str) -> Option<Item<'_>> {
    let (head, rest) = line.split_once(" [")?;
    let (trad, simp) = head.split_once(' ')?;
    let (pin, senses) = rest.split_once("] /")?;
    let mut syllables = Vec::new();
    for raw in pin.split(' ') {
        // Âm uốn lưỡi 儿 viết là r5, người gõ gõ er.
        let raw = if raw == "r5" { "er5" } else { raw };
        let (base, tone) = pinyin::split_tone(raw);
        if !pinyin::is_syllable(&base) {
            return None;
        }
        syllables.push(format!("{base}{tone}"));
    }
    // Bỏ mục toàn số hay chữ Latin như 88, 3Q.
    if !simp.chars().any(|c| c as u32 >= 0x3400) || syllables.len() != simp.chars().count() {
        return None;
    }
    let mut gloss = String::new();
    let mut rank = 2;
    let senses: Vec<(u8, String)> = senses
        .trim_end()
        .trim_end_matches('/')
        .split('/')
        .filter(|s| !s.starts_with("LT:") && !s.starts_with("CL:"))
        .map(|s| {
            let rank = if ["biến thể", "dạng cũ", "cũng viết"]
                .iter()
                .any(|v| s.contains(v))
            {
                2
            } else {
                u8::from(s.starts_with("họ ") && s.contains('['))
            };
            (rank, clean(s))
        })
        .filter(|(_, s)| !s.is_empty())
        .collect();
    // CEDICT viết hoa pinyin của tên riêng: 金 [Jin1] là họ Kim, 金 [jin1] là vàng.
    let name = pin.starts_with(|c: char| c.is_ascii_uppercase()) && syllables.len() == 1;
    let best = senses.iter().map(|s| s.0).min()?;
    for (r, s) in senses.iter().filter(|s| s.0 == best).take(3) {
        rank = (*r).max(u8::from(name));
        if !gloss.is_empty() {
            if gloss.chars().count() + s.chars().count() > 60 {
                break;
            }
            gloss.push_str("; ");
        }
        gloss.push_str(s);
    }
    (!gloss.is_empty()).then(|| Item {
        trad,
        simp,
        pin: syllables.join(" "),
        gloss,
        rank,
    })
}

/// `biến thể của 擬|拟[ni3]` → `biến thể của 拟`.
fn clean(sense: &str) -> String {
    let mut out = String::new();
    let mut in_brackets = false;
    for c in sense.chars() {
        match c {
            '[' => in_brackets = true,
            ']' => in_brackets = false,
            _ if in_brackets => {}
            // Phần ngay trước | là chữ phồn thể, giữ lại chữ giản thể đứng sau.
            '|' => {
                let keep = out.trim_end_matches(|c: char| c as u32 >= 0x2e80).len();
                out.truncate(keep);
            }
            c => out.push(c),
        }
    }
    // `(kinh doanh) hợp đồng` → `hợp đồng (kinh doanh)`: nghĩa chính lên trước.
    let out = out.trim();
    match out.strip_prefix('(').and_then(|s| s.split_once(") ")) {
        Some((note, rest)) if !note.contains('(') => format!("{} ({note})", rest.trim()),
        _ => out.to_string(),
    }
}

/// Từ loại của jieba → từ loại của PinViet.
fn map_pos(tag: &str) -> char {
    match tag {
        "ns" | "nt" | "s" => 'N',
        "f" => 'f',
        "uj" => 'D',
        "ul" | "uz" | "ug" => 'g',
        _ => match tag.chars().next() {
            Some('n') => 'n',
            Some('v') => 'v',
            Some('a') => 'a',
            Some(c @ ('d' | 'r' | 'm' | 'q' | 'p' | 'c' | 't' | 'y')) => c,
            Some('i' | 'l') => 'x',
            _ => '?',
        },
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use pinviet_core::Engine;

    #[test]
    fn nhap_dong_cedict() {
        let cedict = "# chú thích\n\
            綠茶 绿茶 [lu:4 cha2] /trà xanh/CL:杯[bei1]/\n\
            你好 你好 [ni3 hao3] /không được ghi đè/\n\
            T恤 T恤 [T xu4] /áo thun/\n\
            名片 名片 [ming2 pian4] /danh thiếp/thiếp/\n\
            線 线 [xian4] /biến thể của 綫|线[xian4]/\n\
            線 线 [xian4] /sợi chỉ/LT:條|条[tiao2]/\n\
            88 88 [ba1 ba1] /tạm biệt/\n\
            行 行 [xing2] /đi/\n\
            行 行 [hang2] /hàng, dãy/\n\
            行人 行人 [xing2 ren2] /người đi bộ/\n";
        let (text, skipped) = convert(cedict, "绿茶 100 n\n名片 900 n\n行 9000 v\n行人 900 n\n");
        assert_eq!(skipped, 2);
        let e = Engine::new(Dict::parse(text).unwrap());
        let c = &e.candidates("lvcha", None, 5)[0];
        assert_eq!(
            (c.text.as_str(), c.pinyin.as_str(), c.gloss.as_str()),
            ("绿茶", "lǜ chá", "trà xanh")
        );
        assert_eq!(c.hanviet, "lục trà");
        assert_eq!(e.candidates("nihao", None, 1)[0].gloss, "xin chào");
        assert_eq!(
            e.candidates("mingpian", None, 1)[0].gloss,
            "danh thiếp; thiếp"
        );
        assert_eq!(
            e.candidates("xian", None, 9)
                .iter()
                .find(|c| c.text == "线")
                .unwrap()
                .gloss,
            "sợi chỉ"
        );
        let freq = |p: &str| {
            e.dict()
                .entries()
                .find(|x| x.simplified == "行" && x.pinyin == p)
                .unwrap()
                .freq
        };
        assert!(freq("xing2") > freq("hang2") + 200);
        assert_eq!(clean("biến thể của 擬|拟[ni3]"), "biến thể của 拟");
        assert_eq!(clean("(kinh doanh) hợp đồng"), "hợp đồng (kinh doanh)");
    }
}
