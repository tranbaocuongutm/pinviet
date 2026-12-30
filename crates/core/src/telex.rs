//! Gõ tiếng Việt kiểu Telex, để đổi qua lại với pinyin ngay trong một bộ gõ.
//! Chữ ra là Unicode dựng sẵn (NFC). Phím `w` đứng một mình vẫn là `w`.

const INITIALS: &str = " b c ch d đ g gh gi h k kh l m n ng ngh nh p ph qu r s t th tr v x ";
const FINALS: &str = " c ch k m n ng nh p t ";
const NUCLEI: &str = " a ă â e ê i o ô ơ u ư y ai ao au ay âu ây eo êu ia iu iê iêu yê yêu oa oă \
    oe oi ôi ơi oo oai oay oao oeo ua ưa ui ưi uâ uây uê uô uôi uơ ươ ươi ươu ưu uy uya uyê uyu ";
/// Chưa đủ dấu mũ, dấu móc; chỉ hợp lệ trong lúc còn đang gõ.
const PARTIAL: &str = " eu ie ye ieu yeu uay ue uo uoi uou uye ưo ưoi ưou uu ";
/// Mỗi nguyên âm theo thứ tự: ngang, huyền, sắc, hỏi, ngã, nặng.
const TONES: [&str; 12] = [
    "aàáảãạ",
    "ăằắẳẵặ",
    "âầấẩẫậ",
    "eèéẻẽẹ",
    "êềếểễệ",
    "iìíỉĩị",
    "oòóỏõọ",
    "ôồốổỗộ",
    "ơờớởỡợ",
    "uùúủũụ",
    "ưừứửữự",
    "yỳýỷỹỵ",
];

#[derive(Clone, Copy)]
struct Letter {
    /// Chữ thường, chưa có dấu thanh.
    ch: char,
    upper: bool,
}

/// Một từ đang gõ.
#[derive(Default)]
pub struct Telex {
    word: Vec<Letter>,
    tone: usize,
    /// Phím đã bấm; None khi đã xoá lùi nên không còn khớp với chữ.
    raw: Option<String>,
    /// Người dùng vừa gõ lặp để bỏ dấu: phần còn lại của từ giữ nguyên.
    literal: bool,
}

struct Syllable {
    /// Vị trí cụm nguyên âm.
    from: usize,
    to: usize,
    complete: bool,
    stop: bool,
}

fn has(list: &str, s: &str) -> bool {
    s.is_empty() || list.split_whitespace().any(|x| x == s)
}

fn is_vowel(c: char) -> bool {
    TONES.iter().any(|t| t.starts_with(c))
}

fn parse(word: &[Letter]) -> Option<Syllable> {
    let s: Vec<char> = word.iter().map(|l| l.ch).collect();
    let mut from = s.iter().position(|&c| is_vowel(c))?;
    let next_vowel = s.get(from + 1).is_some_and(|&c| is_vowel(c));
    if from == 1 && (s[0] == 'q' && s[1] == 'u' || s[0] == 'g' && s[1] == 'i' && next_vowel) {
        from += 1;
    }
    let to = (from..s.len())
        .find(|&i| !is_vowel(s[i]))
        .unwrap_or(s.len());
    if from == to {
        return None;
    }
    let text = |r: &[char]| r.iter().collect::<String>();
    let (initial, nucleus, last) = (text(&s[..from]), text(&s[from..to]), text(&s[to..]));
    let complete = has(NUCLEI, &nucleus);
    (has(INITIALS, &initial) && has(FINALS, &last) && (complete || has(PARTIAL, &nucleus)))
        .then_some(Syllable {
            from,
            to,
            complete,
            stop: matches!(last.as_str(), "c" | "ch" | "k" | "p" | "t"),
        })
}

impl Telex {
    /// Nhận một chữ cái. Trả `false` nếu không phải chữ cái: hãy `commit` rồi chèn phím đó.
    pub fn input(&mut self, key: char) -> bool {
        if !key.is_ascii_alphabetic() {
            return false;
        }
        if self.word.is_empty() {
            self.clear();
            self.raw = Some(String::new());
        }
        if let Some(raw) = &mut self.raw {
            raw.push(key);
        }
        if self.literal || !self.mark(key.to_ascii_lowercase()) {
            self.push(key);
        }
        true
    }

    fn push(&mut self, key: char) {
        // "uơ", "ưo" có chữ theo sau thì thành "ươ": muơ + i → mươi, thuơ + ng → thương.
        if let (false, Some(s)) = (self.literal, parse(&self.word)) {
            for i in s.from + 1..s.to {
                if matches!(
                    (self.word[i - 1].ch, self.word[i].ch),
                    ('u', 'ơ') | ('ư', 'o')
                ) {
                    self.word[i - 1].ch = 'ư';
                    self.word[i].ch = 'ơ';
                }
            }
        }
        self.word.push(Letter {
            ch: key.to_ascii_lowercase(),
            upper: key.is_ascii_uppercase(),
        });
    }

    /// Bỏ dấu vừa đặt rồi giữ nguyên phím: ass → as, aaa → aa.
    fn undo(&mut self, key: char) -> bool {
        self.literal = true;
        self.word.push(Letter {
            ch: key,
            upper: false,
        });
        true
    }

    /// Thử hiểu phím là dấu. `false`: phím chỉ là chữ thường.
    fn mark(&mut self, key: char) -> bool {
        if key == 'd' {
            let whole = self.word.len() == 1 || parse(&self.word).is_some();
            return match self.word.first().map(|l| l.ch) {
                Some('d') if whole => {
                    self.word[0].ch = 'đ';
                    true
                }
                Some('đ') if whole => {
                    self.word[0].ch = 'd';
                    self.undo(key)
                }
                _ => false,
            };
        }
        let Some(s) = parse(&self.word) else {
            return false;
        };
        match key {
            'z' if self.tone > 0 => {
                self.tone = 0;
                true
            }
            'f' | 's' | 'r' | 'x' | 'j' => {
                let tone = "?fsrxj".find(key).unwrap_or(0);
                if s.stop && !matches!(key, 's' | 'j') {
                    return false;
                }
                if self.tone == tone {
                    self.tone = 0;
                    return self.undo(key);
                }
                self.tone = tone;
                true
            }
            'a' | 'e' | 'o' => self.hat(key, &s),
            'w' => self.horn(&s),
            _ => false,
        }
    }

    fn hat(&mut self, key: char, s: &Syllable) -> bool {
        let (bases, to) = match key {
            'a' => (['a', 'ă'], 'â'),
            'e' => (['e', 'e'], 'ê'),
            _ => (['o', 'ơ'], 'ô'),
        };
        for i in s.from..s.to {
            if self.word[i].ch == to {
                self.word[i].ch = key;
                return self.undo(key);
            }
            if bases.contains(&self.word[i].ch) {
                let mut next = self.word.clone();
                next[i].ch = to;
                if i > s.from && next[i - 1].ch == 'ư' {
                    next[i - 1].ch = 'u';
                }
                if self.accept(next) {
                    return true;
                }
            }
        }
        false
    }

    fn horn(&mut self, s: &Syllable) -> bool {
        for i in s.from + 1..s.to {
            if matches!(self.word[i - 1].ch, 'u' | 'ư') && matches!(self.word[i].ch, 'o' | 'ô') {
                let mut next = self.word.clone();
                next[i].ch = 'ơ';
                next[i - 1].ch = if i + 1 < next.len() { 'ư' } else { 'u' };
                return self.accept(next);
            }
        }
        if self.word[s.from..s.to]
            .iter()
            .any(|l| matches!(l.ch, 'ă' | 'ơ' | 'ư'))
        {
            for l in &mut self.word[s.from..s.to] {
                l.ch = match l.ch {
                    'ă' => 'a',
                    'ơ' => 'o',
                    'ư' => 'u',
                    c => c,
                };
            }
            return self.undo('w');
        }
        (s.from..s.to).any(|i| {
            let mut next = self.word.clone();
            next[i].ch = match next[i].ch {
                'a' | 'â' => 'ă',
                'o' | 'ô' => 'ơ',
                'u' => 'ư',
                _ => return false,
            };
            self.accept(next)
        })
    }

    fn accept(&mut self, next: Vec<Letter>) -> bool {
        let ok = parse(&next).is_some();
        if ok {
            self.word = next;
        }
        ok
    }

    /// Chữ mang dấu thanh, đặt kiểu quen dùng: hòa, thúy, hoàn, được.
    fn tone_at(&self) -> Option<usize> {
        let from = self.word.iter().position(|l| is_vowel(l.ch))?;
        let (from, to) = match parse(&self.word) {
            Some(s) => (s.from, s.to),
            None => {
                let n = self.word[from..]
                    .iter()
                    .take_while(|l| is_vowel(l.ch))
                    .count();
                (from, from + n)
            }
        };
        if let Some(i) = (from..to)
            .rev()
            .find(|&i| "ăâêôơư".contains(self.word[i].ch))
        {
            return Some(i);
        }
        Some(match to - from {
            1 => from,
            2 if to == self.word.len() => from,
            _ => from + 1,
        })
    }

    /// Chữ đang hiện ở con trỏ.
    pub fn text(&self) -> String {
        let at = self.tone_at().filter(|_| self.tone > 0);
        let mut out = String::new();
        for (i, l) in self.word.iter().enumerate() {
            let row = TONES.iter().find(|t| at == Some(i) && t.starts_with(l.ch));
            let c = row.and_then(|t| t.chars().nth(self.tone)).unwrap_or(l.ch);
            if l.upper {
                out.extend(c.to_uppercase());
            } else {
                out.push(c);
            }
        }
        out
    }

    /// Chốt từ. Dấu rơi vào từ không phải tiếng Việt thì trả lại đúng phím đã gõ: user, wifi.
    pub fn commit(&mut self) -> String {
        let text = self.text();
        let vowels = self.word.iter().any(|l| is_vowel(l.ch));
        let vietnamese = parse(&self.word)
            .is_some_and(|s| s.complete && !(s.stop && !matches!(self.tone, 0 | 2 | 5)));
        let raw = self
            .raw
            .take()
            .filter(|_| vowels && !vietnamese && !self.literal);
        self.clear();
        raw.unwrap_or(text)
    }

    /// Phím đã gõ, để đưa sang pinyin khi đổi kiểu gõ giữa chừng. Rỗng nếu không còn biết.
    pub fn raw(&self) -> &str {
        self.raw.as_deref().unwrap_or("")
    }

    /// Xoá một chữ đang thấy. `false` nếu không có gì để xoá.
    pub fn backspace(&mut self) -> bool {
        if self.word.pop().is_none() {
            return false;
        }
        self.raw = None;
        self.literal = false;
        if !self.word.iter().any(|l| is_vowel(l.ch)) {
            self.tone = 0;
        }
        true
    }

    pub fn clear(&mut self) {
        *self = Self::default();
    }

    pub fn is_empty(&self) -> bool {
        self.word.is_empty()
    }
}
