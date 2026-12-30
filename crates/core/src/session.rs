//! Một lượt soạn thảo: nhận phím, giữ phần đã chọn, trả về chữ để chèn.

use crate::engine::{Candidate, Engine, Kind};
use crate::lang::{Tip, Word};
use crate::pinyin::Segmentation;

/// Dài hơn mức này thì không ai gõ một mạch; chặn để mỗi phím luôn nhanh.
const MAX_INPUT: usize = 60;

struct Pick {
    raw: String,
    text: String,
    words: Vec<Word>,
}

#[derive(Default)]
pub struct Session {
    buffer: String,
    picks: Vec<Pick>,
    /// Các từ của câu hiện tại đã nằm trong văn bản.
    context: Vec<Word>,
    /// Xen thêm phần đoán tiếp ngay sau ứng viên đầu: gõ 我想喝, gợi ý luôn 我想喝茶.
    pub extend: bool,
}

impl Session {
    pub fn is_empty(&self) -> bool {
        self.buffer.is_empty() && self.picks.is_empty()
    }

    /// Nhận một phím. `false` nghĩa là phím này không thuộc pinyin.
    pub fn input(&mut self, c: char) -> bool {
        let c = match c.to_ascii_lowercase() {
            'ü' | 'Ü' => 'v',
            c => c,
        };
        let ok = c.is_ascii_lowercase() || (c == '\'' && !self.buffer.is_empty());
        if ok && self.buffer.len() < MAX_INPUT {
            self.buffer.push(c);
        }
        ok
    }

    /// Xoá một chữ; hết chữ thì trả lại lần chọn gần nhất.
    pub fn backspace(&mut self) -> bool {
        if self.buffer.pop().is_none() {
            return false;
        }
        if self.buffer.is_empty() {
            self.undo_pick();
        }
        true
    }

    fn undo_pick(&mut self) {
        if let Some(p) = self.picks.pop() {
            self.buffer = p.raw;
        }
    }

    pub fn clear(&mut self) {
        self.buffer.clear();
        self.picks.clear();
    }

    /// Báo cho bộ gõ biết chữ đang có trước con trỏ.
    pub fn set_context(&mut self, engine: &Engine, text: &str) {
        self.context = engine.read_context(text);
    }

    /// Câu hiện tại: phần đã chèn, phần đã chọn, rồi tới ứng viên đang xét.
    pub fn sentence(&self, candidate: Option<&Candidate>) -> Vec<Word> {
        let picked = self.picks.iter().flat_map(|p| &p.words);
        let next = candidate.into_iter().flat_map(|c| &c.words);
        self.context
            .iter()
            .chain(picked)
            .chain(next)
            .cloned()
            .collect()
    }

    pub fn tips(&self, engine: &Engine, candidate: Option<&Candidate>, limit: usize) -> Vec<Tip> {
        engine.tips(&self.sentence(candidate), limit)
    }

    pub fn typing_tip(&self, engine: &Engine, candidate: &Candidate) -> Option<String> {
        engine.typing_tip(&self.buffer, candidate)
    }

    /// Phần đang soạn để hiển thị: chữ đã chọn rồi tới pinyin đã tách âm.
    pub fn preedit(&self) -> String {
        let picked: String = self.picks.iter().map(|p| p.text.as_str()).collect();
        picked + &Segmentation::new(&self.buffer).display(&self.buffer)
    }

    pub fn candidates(&self, engine: &Engine, limit: usize) -> Vec<Candidate> {
        let sentence = self.sentence(None);
        if self.buffer.is_empty() && self.extend {
            engine.predict_sure(&sentence, limit)
        } else if self.buffer.is_empty() {
            engine.predict(&sentence, limit)
        } else {
            let mut list = engine.candidates(&self.buffer, sentence.last(), limit);
            if self.extend {
                engine.extend(&sentence, self.buffer.len(), &mut list);
                list.truncate(limit);
            }
            list
        }
    }

    /// Ứng viên đang hiện thành chữ Hán tại con trỏ. Âm cuối còn gõ dở thì để nguyên chữ
    /// cái, nên chữ phía trước không nhảy. `None`: chưa đủ chắc, cứ hiện pinyin.
    fn resolve(&self, engine: &Engine, shown: &[Candidate], index: usize) -> Option<Candidate> {
        if index > 0 {
            return shown.get(index).cloned();
        }
        let settled = Segmentation::new(&self.buffer).settled(&self.buffer)?;
        let whole = |c: &&Candidate| {
            c.consumed == settled && matches!(c.kind, Kind::Exact | Kind::Sentence)
        };
        if settled == self.buffer.len() {
            return shown.first().filter(whole).cloned();
        }
        // Gõ dở từ hai chữ cái trở lên thì đã đủ để đoán cả từ: kafe → 咖啡.
        if self.buffer.len() - settled > 1 {
            if let Some(c) = self.covering(shown) {
                return Some(c);
            }
        }
        let sentence = self.sentence(None);
        let head = engine.settled(&self.buffer[..settled], sentence.last());
        head.filter(|c| whole(&c))
    }

    /// Ứng viên đầu, nếu nó dùng hết phần đã gõ.
    fn covering(&self, shown: &[Candidate]) -> Option<Candidate> {
        shown
            .first()
            .filter(|c| c.consumed == self.buffer.len())
            .cloned()
    }

    /// Chữ hiện tại con trỏ khi gõ liền mạch: `woxiangh` → `我想h`.
    pub fn live(&self, engine: &Engine, shown: &[Candidate], index: usize) -> String {
        let Some(c) = self.resolve(engine, shown, index) else {
            return self.preedit();
        };
        let picked: String = self.picks.iter().map(|p| p.text.as_str()).collect();
        let rest = &self.buffer[c.consumed.min(self.buffer.len())..];
        picked + &c.text + &Segmentation::new(rest).display(rest)
    }

    /// Chèn những gì `live` đang hiện, và học từ đó. Âm cuối còn dở thì lấy luôn ô đang
    /// chọn, không để lọt chữ cái lẻ như 卡fe.
    pub fn commit_live(
        &mut self,
        engine: &mut Engine,
        shown: &[Candidate],
        index: usize,
    ) -> String {
        self.resolve(engine, shown, index)
            .map(|c| match self.covering(shown) {
                Some(top) if c.consumed < self.buffer.len() => top,
                _ => c,
            })
            .and_then(|c| self.select(engine, &c))
            .unwrap_or_else(|| self.commit_raw())
    }

    /// Chọn một ứng viên. Trả về chữ cần chèn khi đã dùng hết phần gõ.
    pub fn select(&mut self, engine: &mut Engine, c: &Candidate) -> Option<String> {
        let rest = self.buffer.split_off(c.consumed.min(self.buffer.len()));
        let raw = std::mem::replace(&mut self.buffer, rest);
        self.picks.push(Pick {
            raw,
            text: c.text.clone(),
            words: c.words.clone(),
        });
        if !self.buffer.trim_matches('\'').is_empty() {
            return None;
        }
        // Chỉ học khi thật sự chèn chữ, nên lần chọn bị hoàn tác không tính.
        for w in self.picks.iter().flat_map(|p| &p.words) {
            engine.learn(self.context.last().map(|p| p.text.as_str()), &w.text);
            self.context.push(w.clone());
        }
        let text = self.picks.iter().map(|p| p.text.as_str()).collect();
        self.clear();
        Some(text)
    }

    /// Chèn nguyên phần đang có (phím Enter): chữ đã chọn + chữ Latin đã gõ.
    pub fn commit_raw(&mut self) -> String {
        let mut text: String = self.picks.iter().map(|p| p.text.as_str()).collect();
        text.push_str(&self.buffer);
        self.clear();
        text
    }
}
