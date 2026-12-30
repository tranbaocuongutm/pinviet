//! Tra và xếp hạng ứng viên.

use crate::dict::{Dict, Entry};
use crate::lang::{fold_into, strip_vietnamese, Lang, Tip, Word};
use crate::memory::Memory;
use crate::pinyin::Segmentation;
use crate::rotrix::{Rotrix, SLOTS, SPAN};
use std::collections::{HashMap, HashSet};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Kind {
    /// Khớp đúng toàn bộ phần đã gõ.
    Exact,
    /// Câu ghép từ nhiều từ.
    Sentence,
    /// Từ dài hơn phần đã gõ (gợi ý hoàn tất).
    Completion,
    /// Chỉ khớp phần đầu, phần còn lại gõ tiếp.
    Partial,
    /// Đoán từ kế tiếp khi chưa gõ gì.
    Prediction,
    /// Ứng viên đầu cộng thêm từ đoán tiếp. Pinyin và nghĩa chỉ của phần thêm.
    Extension,
    /// Tra ngược từ tiếng Việt.
    Lookup,
    /// Câu dịch sẵn được đưa vào để chú thích.
    Translation,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Candidate {
    pub text: String,
    pub pinyin: String,
    pub hanviet: String,
    pub gloss: String,
    pub kind: Kind,
    /// Số ký tự gõ mà ứng viên này dùng hết.
    pub consumed: usize,
    /// Các từ giản thể tạo nên ứng viên, dùng để học thói quen và xét ngữ pháp.
    pub words: Vec<Word>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Options {
    pub traditional: bool,
    /// Bỏ qua lỗi z/zh, c/ch, s/sh, rất hay gặp ở người Việt học tiếng Trung.
    pub fuzzy: bool,
}

impl Default for Options {
    fn default() -> Self {
        Self {
            traditional: false,
            fuzzy: true,
        }
    }
}

pub struct Engine {
    dict: Dict,
    pub options: Options,
    lang: Lang,
    /// Số lần đã chọn mỗi từ (`"你"`) và mỗi cặp liền nhau (`"你 好"`). Chỉ nằm trên máy.
    learned: HashMap<String, u32>,
    rotrix: Rotrix,
    memory: Option<Memory>,
    /// Đang ở ô mật khẩu hoặc cửa sổ ẩn danh: không học gì.
    pub private: bool,
    /// Nghĩa tiếng Việt → từ Trung hay dùng nhất. Chỉ dựng khi cần dịch dự phòng.
    reverse: std::sync::OnceLock<HashMap<String, String>>,
}

/// Kết quả so một từ với đầu chuỗi gõ.
#[derive(Clone, Copy)]
struct Match {
    consumed: usize,
    cost: u32,
    /// Số âm tiết của từ chưa được gõ đủ.
    missing: u32,
}

/// `cost` tính bằng phần: gõ tắt một âm là `SHORT`, lẫn z/zh, c/ch, s/sh là `SLIP`. Lẫn âm là
/// chuyện thường ở người Việt nên phạt nhẹ, để 老师 thắng 老死 trong câu.
const COST_WEIGHT: i64 = 100;
const SHORT: u32 = 4;
const SLIP: u32 = 1;
/// Mỗi từ thêm vào câu bị trừ chừng này, nên từ dài thắng chuỗi chữ rời.
const WORD_PENALTY: i64 = 1300;
/// Số câu bày thêm khi gõ tắt bằng chữ cái đầu.
const SHORT_CHOICES: usize = 4;
/// Từ ít gặp hơn mức này không được đứng trước câu ghép khi gõ tắt.
const COMMON: u32 = 300;
/// Gõ tắt thì tin thói quen hơn: hai từ bạn từng viết liền nhau được cộng thêm chừng này.
const FAMILIAR: i64 = 900;
/// Hai từ vốn hay đi liền nhau (`pairs.txt`) được cộng thêm chừng này.
const PAIRED: i64 = 400;
/// Một chữ cái đoán ra một chữ rời, không quen với chữ đứng trước, thì chưa đáng tin.
const LONE: i64 = 300;

impl Engine {
    pub fn new(dict: Dict) -> Self {
        Self {
            dict,
            options: Options::default(),
            lang: Lang::load(),
            learned: HashMap::new(),
            rotrix: Rotrix::default(),
            memory: None,
            private: false,
            reverse: std::sync::OnceLock::new(),
        }
    }

    pub fn dict(&self) -> &Dict {
        &self.dict
    }

    /// Ghi nhận `word` vừa được chèn sau `before`. Gọi `save` khi xong một lượt.
    pub fn learn(&mut self, before: &[Word], word: &str) {
        if self.private {
            return;
        }
        let before = &before[before.len().saturating_sub(SPAN)..];
        self.count(before.last().map(|w| w.text.as_str()), word);
        self.rotrix.remember(before, word);
        if let Some(m) = &mut self.memory {
            m.note(before, word);
        }
    }

    fn count(&mut self, prev: Option<&str>, word: &str) {
        for key in [word.to_string(), format!("{} {word}", prev.unwrap_or("^"))] {
            let n = self.learned.entry(key).or_default();
            *n = n.saturating_add(1);
        }
    }

    /// Nạp thói quen từ `folder` và từ nay tự ghi vào đó.
    pub fn open_memory(&mut self, folder: &std::path::Path) {
        let (memory, counts, notes, counted) = Memory::open(folder);
        self.import_learned(&counts);
        for (i, line) in notes.iter().enumerate() {
            let Some((before, word)) = line.split_once('\t') else {
                continue;
            };
            let before: Vec<Word> = before
                .split_whitespace()
                .map(|w| {
                    self.dict
                        .find(w)
                        .map_or_else(|| unknown(w), |e| self::word(&e))
                })
                .collect();
            if i >= counted {
                self.count(before.last().map(|w| w.text.as_str()), word);
            }
            self.rotrix.remember(&before, word);
        }
        if notes.len() > 2 * SLOTS {
            memory.fold(&self.export_learned(), &notes[notes.len() - SLOTS..]);
        }
        self.memory = Some(memory);
    }

    /// Ghi những gì vừa học xuống máy, chỉ nối vào cuối tệp.
    pub fn save(&mut self) {
        if let Some(m) = &mut self.memory {
            m.save();
        }
    }

    /// Quên hết thói quen, cả trong bộ nhớ lẫn trên máy.
    pub fn forget(&mut self) {
        self.learned.clear();
        self.rotrix = Rotrix::default();
        if let Some(m) = &mut self.memory {
            m.erase();
        }
    }

    /// Những từ đã gõ nhiều nhất, để ôn lại.
    pub fn review(&self, limit: usize) -> Vec<(Entry<'_>, u32)> {
        let mut rows: Vec<_> = self
            .learned
            .iter()
            .filter_map(|(w, n)| Some((self.dict.find(w)?, *n)))
            .collect();
        rows.sort_by_key(|(e, n)| (std::cmp::Reverse(*n), e.simplified));
        rows.truncate(limit);
        rows
    }

    /// Xuất dữ liệu đã học: mỗi dòng `từ<TAB>số lần`.
    pub fn export_learned(&self) -> String {
        let mut rows: Vec<_> = self.learned.iter().collect();
        rows.sort();
        rows.iter().map(|(w, n)| format!("{w}\t{n}\n")).collect()
    }

    /// Thay dữ liệu đã học; dòng hỏng bị bỏ qua.
    pub fn import_learned(&mut self, text: &str) {
        self.learned = text
            .lines()
            .filter_map(|l| {
                let (w, n) = l.split_once('\t')?;
                Some((w.to_string(), n.trim().parse().ok()?))
            })
            .collect();
    }

    fn weight(&self, e: &Entry) -> i64 {
        let n = self.learned.get(e.simplified).copied().unwrap_or(0);
        i64::from(e.freq) + boost(n, 150.0, 600.0)
    }

    /// Từ này hợp với từ đứng trước tới đâu: ngữ pháp + cụm quen + thói quen riêng.
    fn context(&self, prev: Option<&Word>, e: &Entry) -> i64 {
        let join = self.lang.affinity(prev, e.simplified, e.pos);
        let head = prev.map_or("^", |p| p.text.as_str());
        // Chưa từng gõ từ này thì cũng chưa có cặp nào, khỏi ghép chuỗi để tra.
        if self.learned.is_empty() || !self.learned.contains_key(e.simplified) {
            return join;
        }
        let habit = self
            .learned
            .get(&format!("{head} {}", e.simplified))
            .copied()
            .unwrap_or(0);
        let habit = boost(habit, 250.0, 800.0);
        join + habit
    }

    fn wrote(&self, before: &str, e: &Entry) -> bool {
        self.learned
            .contains_key(&format!("{before} {}", e.simplified))
    }

    fn text<'a>(&self, e: &Entry<'a>) -> &'a str {
        if self.options.traditional {
            e.traditional
        } else {
            e.simplified
        }
    }

    fn to_candidate(&self, e: &Entry, kind: Kind, consumed: usize) -> Candidate {
        Candidate {
            text: self.text(e).to_string(),
            pinyin: e.pinyin_marked(),
            hanviet: e.hanviet.to_string(),
            gloss: e.gloss.to_string(),
            kind,
            consumed,
            words: vec![word(e)],
        }
    }

    /// Mọi từ khớp với đầu `input`, kèm các cách khớp.
    fn matches<'a>(&'a self, input: &'a str) -> impl Iterator<Item = (Entry<'a>, Vec<Match>)> + 'a {
        let first = input.bytes().next().unwrap_or(0);
        self.dict.bucket(first).filter_map(move |(key, i)| {
            let mut found = Vec::new();
            match_word(key, input, self.options.fuzzy, 0, 0, &mut found);
            (!found.is_empty()).then(|| (self.dict.entry(i), found))
        })
    }

    /// Ứng viên cho `input` (chỉ gồm `a-z` và `'`), tốt nhất đứng trước.
    /// `before` là các từ của câu đứng trước con trỏ, để chọn chữ đồng âm hợp ngữ cảnh.
    pub fn candidates(&self, input: &str, before: &[Word], limit: usize) -> Vec<Candidate> {
        self.search(input, before, limit, true)
    }

    /// Ứng viên tốt nhất cho một đoạn đã gõ đủ âm, không đoán thêm âm nào.
    pub(crate) fn settled(&self, input: &str, before: &[Word]) -> Option<Candidate> {
        self.search(input, before, 1, false).into_iter().next()
    }

    fn search(&self, input: &str, before: &[Word], limit: usize, guess: bool) -> Vec<Candidate> {
        let prev = before.last();
        let lead = input.len() - input.trim_start_matches('\'').len();
        let body = &input[lead..];
        if body.is_empty() {
            return Vec::new();
        }
        let seg = Segmentation::new(body);
        let recall = self.rotrix.attend(before);
        let recalled = |e: &Entry| recall.get(e.simplified).copied().unwrap_or(0);
        let mut scored: Vec<(i64, Entry, Kind, usize)> = Vec::new();
        let mut has_exact = false;
        for (entry, found) in self.matches(body) {
            let weight = self.weight(&entry) + self.context(prev, &entry) + recalled(&entry);
            let best = found
                .into_iter()
                .filter_map(|m| {
                    let rest = seg.cost_from(m.consumed)?;
                    let cost = i64::from(m.cost + rest * SHORT) * COST_WEIGHT;
                    let (kind, base) = if m.missing > 0 {
                        (Kind::Completion, 2700 + weight - i64::from(m.missing) * 150)
                    } else if m.consumed == body.len() {
                        (Kind::Exact, 3000 + weight)
                    } else {
                        // Phần đã dùng càng dài càng tốt, tần suất chỉ phân định khi hoà.
                        let used = (2000 * m.consumed / body.len()) as i64;
                        (Kind::Partial, used + weight / 4)
                    };
                    Some((base - cost, kind, m))
                })
                .max_by_key(|x| x.0);
            if let Some((score, kind, m)) = best {
                has_exact |= kind == Kind::Exact && m.cost == 0;
                scored.push((score, entry, kind, m.consumed));
            }
        }
        scored.sort_by_key(|s| std::cmp::Reverse(s.0));

        let mut out = Vec::new();
        // Có từ khớp trọn vẫn ghép câu: 我是 phải thắng 卧室. Từ đơn cũng dự thi trong đó, thắng
        // thì `sentence` trả về None và thứ tự giữ nguyên.
        if let Some((cost, sentences)) = self.sentence(body, prev, &recall, guess) {
            if !has_exact || cost == 0 {
                // Câu phải đoán chữ tắt thì nhường một từ khớp trọn phần gõ.
                // Từ hiếm thì không: nhm là 你好吗 chứ không phải tên một căn bệnh.
                let word_first = cost > 0
                    && scored.first().is_some_and(|(_, e, kind, _)| {
                        *kind != Kind::Partial
                            && (e.freq >= COMMON || self.learned.contains_key(e.simplified))
                    });
                if word_first {
                    let (_, e, kind, consumed) = scored.remove(0);
                    out.push(self.to_candidate(&e, kind, consumed));
                }
                // Ghép ra đúng một từ có sẵn thì lấy từ đó, để 你好 là "xin chào" chứ không
                // phải "bạn · tốt".
                let same = |s: &(i64, Entry, Kind, usize)| {
                    s.2 == Kind::Exact && self.text(&s.1) == sentences[0].text
                };
                let skip = scored.iter().position(same).map_or(0, |i| {
                    let (_, e, kind, consumed) = scored.remove(i);
                    out.push(self.to_candidate(&e, kind, consumed));
                    1
                });
                out.extend(sentences.into_iter().skip(skip));
            }
        }
        let mut seen: HashSet<String> = out.iter().map(|c: &Candidate| c.text.clone()).collect();
        for (_, e, kind, consumed) in scored {
            if out.len() >= limit {
                break;
            }
            // Chữ đa âm (了 le/liǎo) chỉ hiện một ô, lấy cách đọc điểm cao nhất.
            if seen.insert(self.text(&e).to_string()) {
                out.push(self.to_candidate(&e, kind, consumed));
            }
        }
        out.truncate(limit);
        for c in &mut out {
            c.consumed += lead;
        }
        out
    }

    /// Ghép câu có tổng điểm cao nhất phủ hết `input`. Mỗi vị trí giữ vài phương án
    /// khác nhau ở từ cuối, vì từ cuối quyết định từ sau có hợp ngữ pháp không.
    fn sentence(
        &self,
        input: &str,
        prev: Option<&Word>,
        recall: &HashMap<&str, i64>,
        guess: bool,
    ) -> Option<(u32, Vec<Candidate>)> {
        struct Node<'a> {
            score: i64,
            cost: u32,
            back: Option<(usize, usize)>,
            entry: Entry<'a>,
            word: Word,
        }
        // Gõ tắt thì mỗi chữ cái ứng với rất nhiều từ, phải giữ nhiều phương án hơn.
        let short = Segmentation::new(input).cost_from(0).unwrap_or(0) > 0;
        let (beam, ways) = if short { (16, 3) } else { (6, 1) };
        /// Mỗi đoạn chữ chỉ xét chừng này từ đồng âm hay gặp nhất, cộng các từ đã học.
        const HOMOPHONES: u32 = 16;
        /// Mỗi âm phải đoán thêm ở từ cuối. Nhẹ, vì đoán ra từ có nghĩa vẫn hơn ghép chữ rời.
        const MISSING_PENALTY: i64 = 300;
        let n = input.len();
        let mut beams: Vec<Vec<Node>> = (0..=n).map(|_| Vec::new()).collect();
        for i in 0..n {
            beams[i].sort_by_key(|x| std::cmp::Reverse(x.score));
            beams[i].truncate(beam);
            if (i > 0 && beams[i].is_empty()) || input[i..].trim_start_matches('\'').is_empty() {
                continue;
            }
            let mut tried = vec![0u32; n + 1];
            // Từ hợp với từ đứng trước thì luôn được xét, dù chữ cái đó còn nhiều từ hay gặp hơn.
            let expected: HashSet<&str> = beams[i]
                .iter()
                .filter(|_| short)
                .flat_map(|x| self.lang.followers(&x.word.text).iter().copied())
                .collect();
            for (entry, mut found) in self.matches(&input[i..]) {
                let learned = self.learned.contains_key(entry.simplified);
                let expected = expected.contains(entry.simplified);
                let alone = short && entry.simplified.chars().nth(1).is_none();
                found.retain(|m| {
                    let slot = &mut tried[i + m.consumed];
                    // Từ cuối câu được phép còn gõ dở: woxianghekafe → 我想喝咖啡.
                    let open = m.missing > 0;
                    if open && (!guess || i == 0 || i + m.consumed < n) {
                        return false;
                    }
                    *slot += u32::from(!open);
                    open || learned || expected || *slot <= HOMOPHONES
                });
                if found.is_empty() {
                    continue;
                }
                let mut from: Vec<_> = if i == 0 {
                    let recalled = recall.get(entry.simplified).copied().unwrap_or(0);
                    vec![(self.context(prev, &entry) + recalled, None)]
                } else {
                    beams[i]
                        .iter()
                        .enumerate()
                        .map(|(k, x)| {
                            let before = &x.word.text;
                            let known = if !short {
                                0
                            } else if learned && self.wrote(before, &entry) {
                                FAMILIAR
                            } else if expected
                                && self.lang.followers(before).contains(&entry.simplified)
                            {
                                PAIRED
                            } else if alone {
                                -LONE
                            } else {
                                0
                            };
                            let score = x.score + self.context(Some(&x.word), &entry);
                            (score + known, Some((i, k)))
                        })
                        .collect()
                };
                from.sort_by_key(|x| std::cmp::Reverse(x.0));
                from.truncate(ways);
                let weight = self.weight(&entry) - WORD_PENALTY;
                for (m, (base, back)) in
                    found.iter().flat_map(|m| from.iter().map(move |f| (m, *f)))
                {
                    let quotes = input[i + m.consumed..]
                        .bytes()
                        .take_while(|&b| b == b'\'')
                        .count();
                    let node = Node {
                        score: base + weight
                            - i64::from(m.cost) * COST_WEIGHT * 2
                            - i64::from(m.missing) * MISSING_PENALTY,
                        cost: m.cost
                            + m.missing
                            + back.map_or(0, |(i, k): (usize, usize)| beams[i][k].cost),
                        back,
                        entry,
                        word: word(&entry),
                    };
                    beams[i + m.consumed + quotes].push(node);
                }
            }
        }
        let trace = |last: usize| {
            let mut path = Vec::new();
            let mut at = Some((n, last));
            while let Some((i, k)) = at {
                path.push((beams[i][k].entry, i));
                at = beams[i][k].back;
            }
            path.reverse();
            path
        };
        let mut order: Vec<usize> = (0..beams[n].len()).collect();
        order.sort_by_key(|&k| std::cmp::Reverse(beams[n][k].score));
        let cost = beams[n][*order.first()?].cost;
        let path = trace(order[0]);
        if path.len() < 2 {
            return None;
        }
        let words: Vec<Entry> = path.iter().map(|p| p.0).collect();
        // Cả câu trước, rồi các đoạn đầu ngắn dần để sửa được từ giữa câu.
        let mut all: Vec<Candidate> = (2..=words.len())
            .rev()
            .map(|k| self.join(&words[..k], path[k - 1].1))
            .collect();
        // Gõ tắt có nhiều cách hiểu: bày thêm vài câu trọn vẹn ngay sau câu tốt nhất.
        if short {
            let mut at = 1;
            // Mỗi phần đầu câu chỉ bày hai cách kết, để các câu khác nhau thật sự.
            let mut heads = vec![self.join(&words[..words.len() - 1], 0).text];
            for k in order.into_iter().skip(1) {
                let words: Vec<Entry> = trace(k).iter().map(|p| p.0).collect();
                let c = self.join(&words, n);
                let head = self.join(&words[..words.len() - 1], 0).text;
                let fresh = heads.iter().filter(|h| **h == head).count() < 2;
                if words.len() > 1 && fresh && !all.iter().any(|x| x.text == c.text) {
                    heads.push(head);
                    all.insert(at, c);
                    at += 1;
                }
                if at > SHORT_CHOICES {
                    break;
                }
            }
        }
        Some((cost, all))
    }

    fn join(&self, words: &[Entry], consumed: usize) -> Candidate {
        let join = |f: &dyn Fn(&Entry) -> String, sep: &str| {
            let parts: Vec<String> = words.iter().map(f).filter(|s| !s.is_empty()).collect();
            parts.join(sep)
        };
        Candidate {
            text: join(&|e| self.text(e).to_string(), ""),
            pinyin: join(&|e| e.pinyin_marked(), " "),
            hanviet: join(&|e| e.hanviet.to_string(), " "),
            gloss: join(&|e| short_gloss(e.gloss).to_string(), " · "),
            kind: Kind::Sentence,
            consumed,
            words: words.iter().map(word).collect(),
        }
    }

    /// Xen vào `list` các ứng viên "đã gõ + từ đoán tiếp" khi ứng viên đầu khớp trọn `typed`
    /// ký tự. Từ một chữ có nhiều chữ đồng âm nên nhường mấy ô đầu cho chúng.
    pub fn extend(&self, before: &[Word], typed: usize, list: &mut Vec<Candidate>) {
        const EXTRA: usize = 3;
        let Some(best) = list.first().cloned() else {
            return;
        };
        if best.consumed != typed || !matches!(best.kind, Kind::Exact | Kind::Sentence) {
            return;
        }
        let sentence: Vec<Word> = before.iter().chain(&best.words).cloned().collect();
        let at = if best.text.chars().count() > 1 { 1 } else { 3 }.min(list.len());
        let more = self
            .predict_sure(&sentence, EXTRA)
            .into_iter()
            .map(|c| Candidate {
                text: format!("{}{}", best.text, c.text),
                kind: Kind::Extension,
                consumed: typed,
                words: best.words.iter().chain(&c.words).cloned().collect(),
                ..c
            });
        let more: Vec<_> = more
            .filter(|m| !list.iter().any(|c| c.text == m.text))
            .collect();
        list.splice(at..at, more);
    }

    /// Các từ trong câu kèm từ loại, để người học thấy trật tự câu.
    pub fn structure(&self, sentence: &[Word]) -> String {
        crate::lang::structure(sentence)
    }

    /// Đoán từ kế tiếp khi chưa gõ gì.
    pub fn predict(&self, context: &[Word], limit: usize) -> Vec<Candidate> {
        // Chỉ đoán khi có lý do, không lấp chỗ trống bằng từ thông dụng.
        self.predict_above(80, context, limit)
    }

    /// Từ để mở đầu khi ô nhập còn trống: những từ bạn hay mở đầu câu, rồi tới từ thông dụng.
    pub fn starters(&self, limit: usize) -> Vec<Candidate> {
        const COMMON: &str = "你好 我 请问 谢谢 你 今天 好的 不好意思 我们 明天 早上好 可以";
        let mut mine: Vec<(&str, u32)> = self
            .learned
            .iter()
            .filter_map(|(k, n)| Some((k.strip_prefix("^ ")?, *n)))
            .collect();
        mine.sort_by_key(|(w, n)| (std::cmp::Reverse(*n), *w));
        let mut seen = HashSet::new();
        mine.iter()
            .map(|m| m.0)
            .chain(COMMON.split(' '))
            .filter(|w| seen.insert(*w))
            .filter_map(|w| self.dict.find(w))
            .take(limit)
            .map(|e| self.to_candidate(&e, Kind::Prediction, 0))
            .collect()
    }

    /// Như `predict` nhưng chỉ lấy cặp từ hay đi cùng hoặc thói quen của người dùng, không
    /// đoán chung chung theo từ loại. Dùng khi một phím là nhận ngay từ đoán.
    pub fn predict_sure(&self, context: &[Word], limit: usize) -> Vec<Candidate> {
        self.predict_above(200, context, limit)
    }

    fn predict_above(&self, least: i64, context: &[Word], limit: usize) -> Vec<Candidate> {
        let Some(prev) = context.last() else {
            return Vec::new();
        };
        // Vế đầu của cặp liên từ còn mở thì nhắc vế sau.
        let has = |w: &str| context.iter().any(|c| c.text == w);
        let expects = |w: &str| match w {
            "所以" => has("因为") && !has("所以"),
            "但是" => has("虽然") && !has("但是") && !has("可是"),
            "就" => has("如果") && !has("就"),
            "了" => has("太") && prev.pos == 'a',
            _ => false,
        };
        let pairs: HashMap<&str, i64> = self
            .lang
            .followers(&prev.text)
            .iter()
            .map(|w| (*w, self.lang.affinity(Some(prev), w, ' ')))
            .collect();
        let joins: Vec<i64> = (0..128u8)
            .map(|c| self.lang.affinity(Some(prev), "", char::from(c)))
            .collect();
        let join = |pos: char| joins.get(pos as usize).copied().unwrap_or(0);
        let recall = self.rotrix.attend(context);
        let mut scored: Vec<(i64, Entry)> = self
            .dict
            .entries()
            .filter_map(|e| {
                // Từ chưa học thì chỉ cần nối từ loại và cặp từ, đã tính sẵn ở trên.
                let mut context = if self.learned.contains_key(e.simplified) {
                    self.context(Some(prev), &e)
                } else {
                    join(e.pos) + pairs.get(e.simplified).copied().unwrap_or(0)
                };
                context += recall.get(e.simplified).copied().unwrap_or(0);
                if expects(e.simplified) && prev.pos != 'c' {
                    context += 400;
                }
                (context >= least && e.simplified != prev.text)
                    .then(|| (context * 3 + self.weight(&e), e))
            })
            .collect();
        scored.sort_by_key(|s| std::cmp::Reverse(s.0));
        let mut seen = HashSet::new();
        scored
            .into_iter()
            .filter(|(_, e)| seen.insert(e.simplified))
            .take(limit)
            .map(|(_, e)| self.to_candidate(&e, Kind::Prediction, 0))
            .collect()
    }

    /// Tra ngược: gõ tiếng Việt (có hoặc không dấu) hoặc âm Hán Việt, ra chữ Hán.
    pub fn lookup(&self, query: &str, limit: usize) -> Vec<Candidate> {
        let exact = query.trim().to_lowercase();
        let plain = strip_vietnamese(&exact);
        if plain.is_empty() {
            return Vec::new();
        }
        // Khớp đúng dấu xếp trên khớp bỏ dấu.
        let padded = [format!(" {plain} "), format!(" {exact} ")];
        let grade = |text: &str| {
            let score = |t: &str, q: &str, within: &str| match t.strip_prefix(q) {
                Some("") => 3000,
                Some(rest) if rest.starts_with(' ') => 2000,
                _ if t.contains(q) && format!(" {t} ").contains(within) => 1200,
                _ => 0,
            };
            let lower = text.trim().to_lowercase();
            match score(&strip_vietnamese(&lower), &plain, &padded[0]) {
                0 => 0, // Bỏ dấu còn không khớp thì có dấu cũng không.
                n => n + score(&lower, &exact, &padded[1]) / 2,
            }
        };
        let mut folded = String::new();
        let mut scored: Vec<(i64, Entry)> = self
            .dict
            .entries()
            .filter_map(|e| {
                // Lướt nhanh, chỉ chấm điểm mục có chứa từ cần tra.
                folded.clear();
                fold_into(e.gloss, &mut folded);
                folded.push('\n');
                fold_into(e.hanviet, &mut folded);
                if !folded.contains(&plain) {
                    return None;
                }
                let gloss = e
                    .gloss
                    .split([';', ',', '('])
                    .enumerate()
                    .map(|(i, g)| (grade(g) - 100 * i as i64).max(0))
                    .max();
                let best = gloss.unwrap_or(0).max(grade(e.hanviet) - 500);
                (best > 0).then(|| (best + self.weight(&e), e))
            })
            .collect();
        scored.sort_by_key(|s| std::cmp::Reverse(s.0));
        scored.truncate(limit);
        scored
            .iter()
            .map(|(_, e)| self.to_candidate(e, Kind::Lookup, 0))
            .collect()
    }

    /// Chữ Hán cho mấy tiếng Việt cuối của `line`, và số ký tự chúng chiếm ở cuối dòng.
    /// Lấy cụm dài nhất có nghĩa khớp trọn: `tôi muốn cảm ơn` → 谢谢, 6 ký tự.
    pub fn from_vietnamese(&self, line: &str, limit: usize) -> (usize, Vec<Candidate>) {
        let tail = line
            .rsplit(|c: char| c.is_ascii_punctuation() || c == '\n' || c >= '\u{2e80}')
            .next()
            .unwrap_or("");
        let starts: Vec<usize> = tail
            .split_whitespace()
            .map(|w| w.as_ptr() as usize - tail.as_ptr() as usize)
            .collect();
        for &at in &starts[starts.len().saturating_sub(4)..] {
            let phrase = tail[at..].trim_end();
            let found = self.lookup(phrase, limit);
            let plain = strip_vietnamese(&phrase.to_lowercase());
            let whole = |c: &Candidate| {
                let mut parts = c.gloss.split([';', ',', '(']).chain([c.hanviet.as_str()]);
                parts.any(|g| strip_vietnamese(&g.trim().to_lowercase()) == plain)
            };
            if found.first().is_some_and(whole) {
                return (tail[at..].chars().count(), found);
            }
        }
        (0, Vec::new())
    }

    /// Ghép nghĩa từng cụm trong từ điển thành bản nháp tiếng Trung, dùng khi máy không có
    /// bộ dịch. Không đúng ngữ pháp như dịch thật. `None`: quá nửa số tiếng không tra được.
    pub fn draft(&self, vietnamese: &str) -> Option<String> {
        let reverse = self.reverse.get_or_init(|| {
            let mut best: HashMap<String, (i64, &str)> = HashMap::new();
            for e in self.dict.entries() {
                for (i, g) in e.gloss.split([';', ',', '(']).take(4).enumerate() {
                    let score = i64::from(e.freq) - 150 * i as i64;
                    let slot = best
                        .entry(g.trim().to_lowercase())
                        .or_insert((i64::MIN, ""));
                    if score > slot.0 {
                        *slot = (score, e.simplified);
                    }
                }
            }
            best.into_iter().map(|(k, v)| (k, v.1.into())).collect()
        });
        let text = vietnamese.to_lowercase();
        let (mut out, mut found, mut total) = (String::new(), 0, 0);
        for clause in text.split_inclusive([',', '.', '?', '!']) {
            let mark = clause.chars().last().filter(|c| ",.?!".contains(*c));
            let words: Vec<&str> = clause
                .trim_end_matches([',', '.', '?', '!'])
                .split_whitespace()
                .collect();
            total += words.len();
            let mut i = 0;
            while i < words.len() {
                let hit = (1..=5.min(words.len() - i))
                    .rev()
                    .find_map(|n| Some((reverse.get(&words[i..i + n].join(" "))?, n)));
                if let Some((zh, n)) = hit {
                    out += zh;
                    found += n;
                    i += n;
                } else {
                    out += words[i];
                    i += 1;
                }
            }
            out.extend(mark.map(|m| match m {
                ',' => '，',
                '.' => '。',
                '?' => '？',
                _ => '！',
            }));
        }
        (found * 2 > total).then_some(out)
    }

    /// Học các từ trong một câu người dùng đã nhận là đúng, để lần sau gợi ý trúng hơn.
    pub fn learn_sentence(&mut self, text: &str) {
        for s in crate::sentences(text) {
            let words = self.read_context(s.trim_end_matches(|c: char| !c.is_alphanumeric()));
            for (i, w) in words.iter().enumerate() {
                if self.dict.find(&w.text).is_some() {
                    self.learn(&words[..i], &w.text);
                }
            }
        }
        self.save();
    }

    /// Mẹo ngữ pháp cho câu đang gõ.
    pub fn tips(&self, sentence: &[Word], limit: usize) -> Vec<Tip> {
        self.lang.tips(sentence, limit)
    }

    /// Lời khuyên về cách gõ `c`, dựa trên những gì vừa gõ.
    pub fn typing_tip(&self, input: &str, c: &Candidate) -> Option<String> {
        if matches!(c.kind, Kind::Extension | Kind::Translation) {
            return None;
        }
        let entries: Vec<_> = c
            .words
            .iter()
            .filter_map(|w| self.dict.find(&w.text))
            .collect();
        let syllables: Vec<String> = c.pinyin.split(' ').map(crate::pinyin::unmark).collect();
        let full = syllables.concat();
        if entries.is_empty() || c.consumed == 0 {
            return (c.consumed == 0 && !full.is_empty()).then(|| format!("Gõ: {full}"));
        }
        let typed: String = input[..c.consumed].replace('\'', "");
        if self.options.fuzzy {
            // Khớp được khi tắt chế độ lẫn âm thì tức là đã gõ đúng.
            let strict = |fuzzy| {
                let mut found = Vec::new();
                match_word(&syllables.join(" "), &typed, fuzzy, 0, 0, &mut found);
                found.iter().any(|m| m.consumed == typed.len())
            };
            if !strict(false) && strict(true) {
                return Some(format!(
                    "Âm chuẩn là {} ({})",
                    c.pinyin,
                    syllables.join(" ")
                ));
            }
        }
        // Chỉ mách gõ tắt khi cách đó thật sự ra từ này ở mấy ô đầu.
        if typed == full && syllables.len() > 1 {
            let short: String = syllables.iter().map(|s| &s[..1]).collect();
            let found = self
                .candidates(&short, &[], 5)
                .iter()
                .any(|x| x.text == c.text);
            return found.then(|| format!("Gõ tắt: {short}"));
        }
        (c.kind == Kind::Completion || typed.len() < full.len()).then(|| format!("Gõ đủ: {full}"))
    }

    /// Tách chữ Hán có sẵn trước con trỏ thành từ, chỉ lấy câu cuối.
    pub fn read_context(&self, text: &str) -> Vec<Word> {
        let tail = text
            .rsplit(['。', '！', '？', '.', '!', '?', '\n'])
            .next()
            .unwrap_or("");
        let chars: Vec<char> = tail.chars().collect();
        let chars = &chars[chars.len().saturating_sub(40)..];
        self.split(chars)
            .into_iter()
            .filter(|(text, e)| e.is_some() || text.chars().all(char::is_alphanumeric))
            .map(|(text, e)| e.map_or(Word { text, pos: '?' }, |e| word(&e)))
            .collect()
    }

    /// Cả câu thành từ, kèm từ loại.
    pub(crate) fn words(&self, text: &str) -> Vec<Word> {
        let chars: Vec<char> = text.chars().collect();
        self.split(&chars)
            .into_iter()
            .flat_map(|(text, e)| {
                // Hai cụm từ điển gộp sẵn che mất cấu trúc câu.
                let parts = match text.as_str() {
                    "我去" => [("我", 'r'), ("去", 'v')],
                    "在家" => [("在", 'p'), ("家", 'N')],
                    _ => return vec![e.map_or(Word { text, pos: '?' }, |e| word(&e))],
                };
                let make = |(t, pos): (&str, char)| Word {
                    text: t.into(),
                    pos,
                };
                parts.into_iter().map(make).collect()
            })
            .collect()
    }

    /// Chấm một câu viết sẵn, xem `check`.
    pub fn check(&self, sentence: &str) -> crate::Check {
        crate::check::check(self, sentence)
    }

    /// Câu mới khác câu cũ ở đâu, để giao diện diễn lại từng bước.
    pub fn changes(&self, old: &str, new: &str) -> crate::Change {
        crate::check::changes(self, old, new)
    }

    /// Cắt chữ thành từ, luôn lấy từ dài nhất. `None`: không có trong từ điển.
    fn split(&self, chars: &[char]) -> Vec<(String, Option<Entry<'_>>)> {
        let mut out = Vec::new();
        let mut i = 0;
        while i < chars.len() {
            let hit = (1..=6.min(chars.len() - i)).rev().find_map(|len| {
                let s: String = chars[i..i + len].iter().collect();
                self.dict.find(&s).map(|e| (s, Some(e), len))
            });
            let (text, entry, len) = hit.unwrap_or_else(|| (chars[i].to_string(), None, 1));
            out.push((text, entry));
            i += len;
        }
        out
    }

    /// Chú thích một câu chữ Hán có sẵn (ví dụ bản dịch): pinyin, Hán Việt, nghĩa từng từ.
    /// Pinyin có dấu của từng chữ, đọc theo từ chứa nó. Dấu câu và chữ lạ để trống.
    pub fn readings(&self, text: &str) -> Vec<String> {
        let chars: Vec<char> = text.chars().collect();
        let mut out = Vec::with_capacity(chars.len());
        for (word, entry) in self.split(&chars) {
            let n = word.chars().count();
            let marked = entry.map(|e| e.pinyin_marked()).unwrap_or_default();
            let list: Vec<&str> = marked.split(' ').collect();
            let han = word
                .chars()
                .all(|c| c >= '\u{3400}' && !('\u{ff00}'..='\u{ffef}').contains(&c));
            for i in 0..n {
                let one = if han && list.len() == n { list[i] } else { "" };
                out.push(one.to_string());
            }
        }
        out
    }

    /// Pinyin có dấu của cả câu, bỏ qua phần không phải chữ Hán.
    pub fn pinyin(&self, text: &str) -> String {
        let list = self.readings(text);
        let list: Vec<String> = list.into_iter().filter(|s| !s.is_empty()).collect();
        list.join(" ")
    }

    pub fn describe(&self, text: &str) -> Candidate {
        let chars: Vec<char> = text.chars().collect();
        let known: Vec<Entry> = self.split(&chars).into_iter().filter_map(|w| w.1).collect();
        Candidate {
            text: text.to_string(),
            kind: Kind::Translation,
            ..self.join(&known, 0)
        }
    }
}

fn word(e: &Entry) -> Word {
    Word {
        text: e.simplified.to_string(),
        pos: e.pos,
    }
}

fn unknown(text: &str) -> Word {
    Word {
        text: text.to_string(),
        pos: '?',
    }
}

fn boost(n: u32, step: f64, cap: f64) -> i64 {
    (f64::from(n.saturating_add(1)).log2() * step).min(cap) as i64
}

/// Nghĩa đầu tiên của một mục: `học sinh; học trò` → `học sinh`.
fn short_gloss(gloss: &str) -> &str {
    gloss.split([';', ',']).next().unwrap_or(gloss).trim()
}

/// So các âm tiết của `key` với đầu `input`, gom mọi cách khớp vào `out`.
/// Mỗi âm được gõ đủ, gõ lẫn z/zh..., gõ tắt bằng phụ âm đầu, hoặc đang gõ dở.
fn match_word(key: &str, input: &str, fuzzy: bool, used: usize, cost: u32, out: &mut Vec<Match>) {
    let quote = input.bytes().take_while(|&b| b == b'\'').count();
    let (input, used) = (&input[quote..], used + quote);
    let (syl, rest) = match key.split_once(' ') {
        Some((s, r)) => (s, Some(r)),
        None => (key, None),
    };
    let missing_after = rest.map_or(0, |r| r.split(' ').count() as u32);
    if input.is_empty() {
        out.push(Match {
            consumed: used,
            cost,
            missing: missing_after + 1,
        });
        return;
    }
    let mut step = |len: usize, extra: u32| match rest {
        Some(r) => match_word(r, &input[len..], fuzzy, used + len, cost + extra, out),
        None => out.push(Match {
            consumed: used + len,
            cost: cost + extra,
            missing: 0,
        }),
    };

    let swapped = if fuzzy { swap_retroflex(syl) } else { None };
    if input.starts_with(syl) {
        step(syl.len(), 0);
    }
    if let Some(s) = swapped.as_deref().filter(|s| input.starts_with(s)) {
        step(s.len(), SLIP);
    }
    if syl.len() > 1 {
        step_initials(syl, input, &mut step);
    }
    // Đang gõ dở âm này: `xueshe` → 学生.
    let typing = |s: &str| s.len() > input.len() && s.starts_with(input);
    if input.len() > 1 && !matches!(input, "zh" | "ch" | "sh") {
        let extra = match (typing(syl), swapped.as_deref().is_some_and(typing)) {
            (true, _) => 0,
            (_, true) => SLIP,
            _ => return,
        };
        out.push(Match {
            consumed: used + input.len(),
            cost: cost + extra,
            missing: missing_after + 1,
        });
    }
}

fn step_initials(syl: &str, input: &str, step: &mut impl FnMut(usize, u32)) {
    let first = syl.as_bytes()[0];
    if input.as_bytes()[0] != first {
        return;
    }
    if syl.as_bytes()[1] == b'h' && input.as_bytes().get(1) == Some(&b'h') {
        step(2, SHORT);
    } else {
        step(1, SHORT);
    }
}

/// `zhong` ↔ `zong`, `shi` ↔ `si`, `chang` ↔ `cang`.
fn swap_retroflex(syl: &str) -> Option<String> {
    let first = syl
        .chars()
        .next()
        .filter(|c| matches!(c, 'z' | 'c' | 's'))?;
    Some(match syl[1..].strip_prefix('h') {
        Some(tail) => format!("{first}{tail}"),
        None => format!("{first}h{}", &syl[1..]),
    })
}
