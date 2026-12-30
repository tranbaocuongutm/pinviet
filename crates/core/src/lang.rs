//! Kiến thức tiếng Trung: từ loại nối nhau, từ hay đi cùng, mẹo ngữ pháp.

use std::collections::HashMap;

const GRAMMAR: &str = include_str!("../data/grammar.txt");
const PAIRS: &str = include_str!("../data/pairs.txt");

/// Một từ trong câu, kèm từ loại (`'?'` khi không rõ).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Word {
    pub text: String,
    pub pos: char,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Tip {
    /// `true`: câu nhiều khả năng sai. `false`: giới thiệu cấu trúc.
    pub fix: bool,
    pub title: &'static str,
    pub body: &'static str,
    pub example: &'static str,
}

enum Part {
    Start,
    End,
    Gap,
    Words(Vec<&'static str>),
    Class(&'static str),
}

pub(crate) struct Lang {
    joins: HashMap<(char, char), i64>,
    pairs: HashMap<&'static str, Vec<&'static str>>,
    rules: Vec<(Vec<Part>, Tip)>,
}

impl Lang {
    pub fn load() -> Self {
        let mut lang = Lang {
            joins: HashMap::new(),
            pairs: HashMap::new(),
            rules: Vec::new(),
        };
        let mut section = "";
        for line in GRAMMAR
            .lines()
            .filter(|l| !l.is_empty() && !l.starts_with('#'))
        {
            if line.starts_with('[') {
                section = line;
            } else if section == "[noi]" {
                let mut f = line.split_whitespace();
                let (a, b) = (f.next().expect("vế trước"), f.next().expect("vế sau"));
                let score = f.next().and_then(|s| s.parse().ok()).expect("điểm");
                for x in a.chars() {
                    lang.joins.extend(b.chars().map(|y| ((x, y), score)));
                }
            } else {
                let c: Vec<&'static str> = line.split('|').collect();
                let [kind, pattern, title, body, example] = c[..] else {
                    panic!("mẹo cần 5 cột: {line}")
                };
                let tip = Tip {
                    fix: kind == "sua",
                    title,
                    body,
                    example,
                };
                lang.rules
                    .push((pattern.split(' ').map(parse_part).collect(), tip));
            }
        }
        for line in PAIRS
            .lines()
            .filter(|l| !l.is_empty() && !l.starts_with('#'))
        {
            let mut words = line.split_whitespace();
            if let Some(head) = words.next() {
                lang.pairs.insert(head, words.collect());
            }
        }
        lang
    }

    /// `next` đứng sau `prev` hợp lý tới đâu. `None` là đầu câu.
    pub fn affinity(&self, prev: Option<&Word>, next: &str, pos: char) -> i64 {
        let (head, class) = prev.map_or(("^", '^'), |w| (w.text.as_str(), w.pos));
        let join = self.joins.get(&(class, pos)).copied().unwrap_or(0);
        let pair = self
            .followers(head)
            .iter()
            .position(|w| *w == next)
            .map_or(0, |i| (350 - 20 * i as i64).max(100));
        join + pair
    }

    pub fn followers(&self, head: &str) -> &[&'static str] {
        self.pairs.get(head).map_or(&[], Vec::as_slice)
    }

    /// Mẹo cho câu đang gõ: lỗi trước, rồi cấu trúc gần con trỏ nhất.
    pub fn tips(&self, sentence: &[Word], limit: usize) -> Vec<Tip> {
        let mut hits: Vec<(bool, usize, usize, &Tip)> = Vec::new();
        for (order, (parts, tip)) in self.rules.iter().enumerate() {
            let end = (0..sentence.len())
                .filter_map(|i| match_rule(parts, sentence, i))
                .max();
            if let Some(end) = end {
                hits.push((!tip.fix, sentence.len() - end, order, tip));
            }
        }
        hits.sort_by_key(|h| (h.0, h.1, h.2));
        let mut out: Vec<Tip> = Vec::new();
        for (.., tip) in hits {
            if out.len() < limit && !out.iter().any(|t| t.title == tip.title) {
                out.push(tip.clone());
            }
        }
        out
    }
}

/// `我 đại từ + 想 động từ + 喝 động từ`, chỉ lấy mấy từ cuối cho vừa một dòng.
pub(crate) fn structure(sentence: &[Word]) -> String {
    const SHOWN: usize = 6;
    let tail = &sentence[sentence.len().saturating_sub(SHOWN)..];
    let parts: Vec<String> = tail
        .iter()
        .map(|w| {
            let label = match w.pos {
                'r' => "đại từ",
                'z' => "chỉ định",
                'n' => "danh từ",
                'N' => "nơi chốn",
                't' => "thời gian",
                'v' => "động từ",
                'V' => "trợ động từ",
                'b' => "là",
                'a' => "tính từ",
                'd' => "phó từ",
                'p' => "giới từ",
                'c' => "liên từ",
                'm' => "số từ",
                'q' => "lượng từ",
                'Q' => "số + lượng",
                'f' => "vị trí",
                'D' | 'L' | 'E' | 'g' | 'y' => "trợ từ",
                'x' => "cụm có sẵn",
                _ => return w.text.clone(),
            };
            format!("{} {label}", w.text)
        })
        .collect();
    parts.join(" + ")
}

fn parse_part(s: &'static str) -> Part {
    match s {
        "^" => Part::Start,
        "$" => Part::End,
        "..." => Part::Gap,
        _ => match s.strip_prefix('<').and_then(|s| s.strip_suffix('>')) {
            Some(class) => Part::Class(class),
            None => Part::Words(s.split('/').collect()),
        },
    }
}

/// Khớp mẫu bắt đầu ở từ `at`; trả về vị trí ngay sau chỗ khớp.
fn match_rule(parts: &[Part], s: &[Word], at: usize) -> Option<usize> {
    let Some((part, rest)) = parts.split_first() else {
        return Some(at);
    };
    match part {
        Part::Start => (at == 0).then(|| match_rule(rest, s, at))?,
        Part::End => (at == s.len()).then(|| match_rule(rest, s, at))?,
        Part::Gap => (at..=s.len()).find_map(|i| match_rule(rest, s, i)),
        Part::Words(ws) => {
            let w = s.get(at)?;
            ws.contains(&w.text.as_str())
                .then(|| match_rule(rest, s, at + 1))?
        }
        Part::Class(c) => {
            let w = s.get(at)?;
            c.contains(w.pos).then(|| match_rule(rest, s, at + 1))?
        }
    }
}

/// Bỏ dấu tiếng Việt và viết thường: `Cảm ơn` → `cam on`.
pub fn strip_vietnamese(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    fold_into(s, &mut out);
    out
}

/// Như `strip_vietnamese` nhưng ghi vào vùng nhớ dùng lại, để lướt nhanh cả từ điển.
pub(crate) fn fold_into(s: &str, out: &mut String) {
    const GROUPS: [(char, &str); 7] = [
        ('a', "àáảãạăằắẳẵặâầấẩẫậ"),
        ('e', "èéẻẽẹêềếểễệ"),
        ('i', "ìíỉĩị"),
        ('o', "òóỏõọôồốổỗộơờớởỡợ"),
        ('u', "ùúủũụưừứửữự"),
        ('y', "ỳýỷỹỵ"),
        ('d', "đ"),
    ];
    /// Mọi chữ tiếng Việt nằm dưới mốc này.
    const END: usize = 0x1f00;
    static TABLE: std::sync::OnceLock<Vec<u8>> = std::sync::OnceLock::new();
    let table = TABLE.get_or_init(|| {
        let mut t = vec![0u8; END];
        for (base, group) in GROUPS {
            for c in group
                .chars()
                .flat_map(|c| [Some(c), c.to_uppercase().next()])
            {
                t[c.map_or(0, |c| c as usize)] = base as u8;
            }
        }
        t
    });
    for c in s.chars() {
        if c.is_ascii() {
            out.push(c.to_ascii_lowercase());
        } else if let Some(&b) = table.get(c as usize).filter(|b| **b > 0) {
            out.push(char::from(b));
        } else if !('\u{300}'..='\u{36f}').contains(&c) {
            // Dấu tổ hợp bị bỏ ở trên, phòng khi hệ điều hành gửi chữ dạng NFD.
            out.extend(c.to_lowercase());
        }
    }
}
