//! Chấm bài viết sẵn: tách từng câu, sửa các lỗi người Việt hay mắc và nói rõ vì sao.
//! Chỉ sửa khi luật chắc chắn; câu không khớp luật nào thì để nguyên.

use crate::engine::Engine;
use crate::lang::Word;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Check {
    pub text: String,
    /// Bằng `text` khi không thấy lỗi.
    pub fixed: String,
    /// Tên lỗi và cách sửa.
    pub reasons: Vec<(&'static str, &'static str)>,
}

/// Câu đã đổi thế nào, để giao diện diễn lại từng bước.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct Change {
    /// Mỗi chữ của câu mới lấy từ chữ thứ mấy của câu cũ; `None` là chữ thêm vào.
    pub map: Vec<Option<usize>>,
    /// Chữ thêm vào này thay chỗ cho chữ thứ mấy của câu cũ.
    pub over: Vec<Option<usize>>,
    /// Từng việc đã làm, ví dụ "Đưa 昨天 lên trước 去".
    pub notes: Vec<String>,
}

pub(crate) fn changes(engine: &Engine, old: &str, new: &str) -> Change {
    let (a, b): (Vec<char>, Vec<char>) = (old.chars().collect(), new.chars().collect());
    let head = a.iter().zip(&b).take_while(|(x, y)| x == y).count();
    let tail = (a[head..].iter().rev().zip(b[head..].iter().rev()))
        .take_while(|(x, y)| x == y)
        .count();
    let (n, m) = (a.len() - head - tail, b.len() - head - tail);
    let mut map: Vec<Option<usize>> = (0..b.len())
        .map(|j| match j {
            _ if j < head => Some(j),
            _ if j >= head + m => Some(j + a.len() - b.len()),
            _ => None,
        })
        .collect();
    // Phần chung dài nhất của đoạn giữa: những chữ đứng yên.
    let mut best = vec![vec![0u16; m + 1]; n + 1];
    for i in (0..n).rev() {
        for j in (0..m).rev() {
            best[i][j] = if a[head + i] == b[head + j] {
                best[i + 1][j + 1] + 1
            } else {
                best[i + 1][j].max(best[i][j + 1])
            };
        }
    }
    // Đoạn bị bỏ và đoạn thêm vào: (bắt đầu, dài, số chữ đứng yên phía trước).
    let (mut gone, mut added): (Vec<[usize; 3]>, Vec<[usize; 3]>) = (vec![], vec![]);
    let push = |list: &mut Vec<[usize; 3]>, at: usize, kept: usize| match list.last_mut() {
        Some(l) if l[0] + l[1] == at && l[2] == kept => l[1] += 1,
        _ => list.push([at, 1, kept]),
    };
    let (mut i, mut j, mut kept) = (0, 0, 0);
    while i < n || j < m {
        if i < n && j < m && a[head + i] == b[head + j] {
            map[head + j] = Some(head + i);
            (i, j, kept) = (i + 1, j + 1, kept + 1);
        } else if j == m || i < n && best[i + 1][j] > best[i][j + 1] {
            push(&mut gone, head + i, kept);
            i += 1;
        } else {
            push(&mut added, head + j, kept);
            j += 1;
        }
    }
    let text = |s: &[char], at: usize, len: usize| s[at..at + len].iter().collect::<String>();
    // Từ đứng ngay sau vị trí `at` của câu mới, để nói rõ là trước từ nào.
    let before = |at: usize| {
        let rest: String = b[at..].iter().take_while(|c| c.is_alphanumeric()).collect();
        engine.words(&rest).first().map(|w| w.text.clone())
    };
    let mut notes = Vec::new();
    let mut over = vec![None; b.len()];
    for [from, len, gap] in gone {
        let run = text(&a, from, len);
        let hit = added.iter().enumerate().find_map(|(k, &[at, l, _])| {
            let shift = (0..=l.checked_sub(len)?)
                .find(|s| b[at + s..at + s + len] == a[from..from + len])?;
            Some((k, shift))
        });
        if let Some((k, shift)) = hit {
            let [at, l, to_gap] = added.remove(k);
            for x in 0..len {
                map[at + shift + x] = Some(from + x);
            }
            let rest = [
                [at, shift, to_gap],
                [at + shift + len, l - shift - len, to_gap],
            ];
            added.extend(rest.into_iter().filter(|r| r[1] > 0));
            notes.push(match before(at + shift + len) {
                Some(w) if to_gap <= gap => format!("Đưa {run} lên trước {w}"),
                Some(w) => format!("Chuyển {run} xuống trước {w}"),
                None => format!("Chuyển {run} xuống cuối câu"),
            });
        } else if let Some(k) = added.iter().position(|x| x[2] == gap) {
            let [at, l, _] = added.remove(k);
            for x in 0..len.min(l) {
                over[at + x] = Some(from + x);
            }
            notes.push(format!("Đổi {run} thành {}", text(&b, at, l)));
        } else {
            notes.push(format!("Bỏ {run}"));
        }
    }
    for [at, len, _] in added {
        let run = text(&b, at, len);
        notes.push(match before(at + len) {
            Some(w) => format!("Thêm {run} trước {w}"),
            None => format!("Thêm {run}"),
        });
    }
    Change { map, over, notes }
}

type Fix = (Vec<Word>, &'static str, &'static str);

/// Tách câu, giữ dấu câu và khoảng trắng để ghép lại đúng nguyên văn.
pub fn sentences(text: &str) -> Vec<String> {
    let mut out: Vec<String> = Vec::new();
    let mut now = String::new();
    let mut ended = false;
    for c in text.chars() {
        let end = "。！？!?\n".contains(c);
        if ended && !end && !c.is_whitespace() && !"”’」』）)\"".contains(c) {
            out.push(std::mem::take(&mut now));
            ended = false;
        }
        ended |= end;
        now.push(c);
    }
    if !now.is_empty() {
        out.push(now);
    }
    out
}

pub(crate) fn check(engine: &Engine, sentence: &str) -> Check {
    let mut fixed = String::new();
    let mut reasons = Vec::new();
    let mut clause = String::new();
    for c in sentence.chars().map(Some).chain([None]) {
        match c {
            Some(c) if c.is_alphanumeric() => clause.push(c),
            other => {
                if !clause.is_empty() {
                    fixed += &fix_clause(engine, &std::mem::take(&mut clause), &mut reasons);
                }
                fixed.extend(other);
            }
        }
    }
    Check {
        text: sentence.to_string(),
        fixed,
        reasons,
    }
}

fn fix_clause(
    engine: &Engine,
    text: &str,
    reasons: &mut Vec<(&'static str, &'static str)>,
) -> String {
    let mut text = text.to_string();
    for (wrong, right) in [
        ("我门", "我们"),
        ("你门", "你们"),
        ("他门", "他们"),
        ("她门", "她们"),
    ] {
        if text.contains(wrong) {
            text = text.replace(wrong, right);
            reasons.push((
                "Viết nhầm chữ 门",
                "们 chỉ số nhiều của người, 门 là cái cửa.",
            ));
        }
    }
    // Mỗi lượt sửa một lỗi; chặn vòng lặp phòng khi hai luật sửa qua sửa lại.
    for _ in 0..6 {
        let words = engine.words(&text);
        let Some((next, title, body)) = RULES.iter().find_map(|rule| rule(&words)) else {
            break;
        };
        text = next.into_iter().map(|w| w.text).collect();
        if !reasons.contains(&(title, body)) {
            reasons.push((title, body));
        }
    }
    text
}

type Rule = fn(&[Word]) -> Option<Fix>;
const RULES: [Rule; 15] = [
    all_order,
    meet,
    choice_question,
    a_bit,
    again,
    not_have,
    liang,
    measure,
    is_adjective,
    compare,
    double_question,
    past_negation,
    degree,
    time_last,
    place_last,
];

fn is(w: &Word, list: &[&str]) -> bool {
    list.contains(&w.text.as_str())
}
fn new(text: &str, pos: char) -> Word {
    Word {
        text: text.into(),
        pos,
    }
}
fn swap(w: &[Word], at: usize, len: usize, with: &[Word]) -> Vec<Word> {
    [&w[..at], with, &w[at + len..]].concat()
}
const VERY: [&str; 4] = ["很", "非常", "太", "真"];
const PEOPLE: [&str; 7] = ["我", "你", "您", "他", "她", "我们", "他们"];

fn not_have(w: &[Word]) -> Option<Fix> {
    let i = w.windows(2).position(|p| {
        is(&p[0], &["不"]) && is(&p[1], &["有", "有钱", "有时间", "有空", "有人", "有事"])
    })?;
    Some((
        swap(w, i, 1, &[new("没", 'd')]),
        "Dùng 没有, không dùng 不有",
        "Phủ định của 有 luôn là 没有.",
    ))
}

fn liang(w: &[Word]) -> Option<Fix> {
    let i = w
        .windows(2)
        .position(|p| is(&p[0], &["二"]) && p[1].pos == 'q')?;
    (i == 0 || w[i - 1].pos != 'm').then_some(())?;
    Some((
        swap(w, i, 1, &[new("两", 'm')]),
        "Trước lượng từ dùng 两",
        "二 để đếm số, còn \"hai cái, hai người\" dùng 两.",
    ))
}

fn measure(w: &[Word]) -> Option<Fix> {
    const UNITS: [(&str, &str); 6] = [
        ("本", "书/词典/杂志/小说"),
        ("杯", "咖啡/茶/水/牛奶/果汁/啤酒"),
        ("辆", "车/汽车/自行车/摩托车/出租车"),
        ("件", "衣服/衬衫/毛衣/外套"),
        ("张", "桌子/纸/票/床/照片/地图"),
        (
            "个",
            "苹果/朋友/问题/学生/老师/孩子/手机/公司/房间/杯子/面包/包/字/客人/同学",
        ),
    ];
    const NUMBERS: [&str; 10] = ["一", "两", "二", "三", "四", "五", "六", "七", "八", "九"];
    let (i, unit) = w.windows(2).enumerate().find_map(|(i, p)| {
        is(&p[0], &NUMBERS).then_some(())?;
        let unit = UNITS
            .iter()
            .find(|(_, nouns)| nouns.split('/').any(|n| n == p[1].text))?;
        // 十三人, 第三人 là cách nói khác.
        (i == 0 || !"mzQ".contains(w[i - 1].pos) && !is(&w[i - 1], &["第", "十"]))
            .then_some((i, unit.0))
    })?;
    let number = if is(&w[i], &["二"]) {
        "两"
    } else {
        &w[i].text
    };
    Some((
        swap(w, i, 1, &[new(number, 'm'), new(unit, 'q')]),
        "Thiếu lượng từ",
        "Giữa số và danh từ phải có lượng từ, giống \"một CÁI bánh\".",
    ))
}

fn is_adjective(w: &[Word]) -> Option<Fix> {
    let i = w
        .windows(2)
        .position(|p| is(&p[0], &["是"]) && is(&p[1], &VERY))?;
    // 他是很好的人 thì đúng: sau tính từ còn 的.
    let tail = &w[i + 2..];
    (i > 0 && "rnN".contains(w[i - 1].pos) && tail.len() == 1 && tail[0].pos == 'a')
        .then_some(())?;
    Some((
        swap(w, i, 1, &[]),
        "Bỏ 是 trước tính từ",
        "Tính từ tự làm vị ngữ nên không cần 是.",
    ))
}

fn compare(w: &[Word]) -> Option<Fix> {
    let i = w.windows(4).position(|p| {
        is(&p[0], &["比"]) && "rnN".contains(p[1].pos) && is(&p[2], &VERY) && p[3].pos == 'a'
    })?;
    Some((
        swap(w, i + 2, 1, &[]),
        "Câu so sánh không dùng 很",
        "Sau 比 dùng thẳng tính từ. Muốn nhấn mạnh thì thêm 多了 ở cuối.",
    ))
}

fn double_question(w: &[Word]) -> Option<Fix> {
    let last = w.len().checked_sub(1)?;
    if is(&w[last], &["呢"]) && last > 0 && is(&w[last - 1], &["吗"]) {
        return Some((
            w[..last].to_vec(),
            "Chỉ dùng một từ hỏi cuối câu",
            "吗 và 呢 không đứng cạnh nhau.",
        ));
    }
    const ASK: [&str; 7] = ["谁", "哪里", "哪儿", "怎么", "为什么", "多少", "怎么样"];
    // 你知道他是谁吗 thì đúng.
    const KNOW: [&str; 6] = ["知道", "记得", "明白", "告诉", "想", "懂"];
    let asks = w.iter().any(|x| is(x, &ASK)) && !w.iter().any(|x| is(x, &KNOW));
    (is(&w[last], &["吗"]) && asks).then(|| {
        (
            w[..last].to_vec(),
            "Bỏ 吗",
            "Câu đã có từ để hỏi thì không dùng thêm 吗.",
        )
    })
}

fn past_negation(w: &[Word]) -> Option<Fix> {
    const DID: [&str; 9] = ["去", "来", "吃", "喝", "看", "买", "做", "睡觉", "上班"];
    let past = w
        .iter()
        .position(|x| is(x, &["昨天", "前天", "昨晚", "上周"]))?;
    let i = past
        + w[past..]
            .windows(2)
            .position(|p| is(&p[0], &["不"]) && is(&p[1], &DID))?;
    Some((
        swap(w, i, 1, &[new("没", 'd')]),
        "Việc đã qua thì phủ định bằng 没",
        "不 phủ định hiện tại, tương lai, ý muốn; 没 phủ định việc đã xảy ra.",
    ))
}

fn degree(w: &[Word]) -> Option<Fix> {
    const ACTS: [&str; 10] = ["说", "做", "写", "跑", "唱", "吃", "学", "睡", "长", "玩"];
    let i = w.windows(3).position(|p| {
        is(&p[0], &ACTS)
            && is(&p[1], &["的"])
            && (is(&p[2], &VERY) || is(&p[2], &["很好", "太好了"]))
    })?;
    (w.len() <= i + 4).then_some(())?;
    // 他做的很好吃 (món anh ấy làm rất ngon) thì 的 là đúng.
    let last = &w[w.len() - 1];
    (!last.text.starts_with("好") && last.text != "对" || last.text == "好").then_some(())?;
    Some((
        swap(w, i + 1, 1, &[new("得", 'E')]),
        "Sau động từ dùng 得",
        "\"Nói rất hay\" là 说得很好. 的 đứng trước danh từ.",
    ))
}

/// Chủ ngữ là đại từ ở đầu câu, để biết chèn vào đâu.
fn subject(w: &[Word]) -> Option<()> {
    let one_verb = w.iter().filter(|x| x.pos == 'v').count() == 1;
    (one_verb && w.len() >= 3 && is(&w[0], &PEOPLE)).then_some(())
}

fn time_last(w: &[Word]) -> Option<Fix> {
    subject(w)?;
    let last = w.len() - 1;
    is(&w[last], &["今天", "明天", "昨天", "后天", "晚上", "早上"]).then_some(())?;
    // 我喜欢今天, 生日是明天: thời gian là tân ngữ.
    "nNg".contains(w[last - 1].pos).then_some(())?;
    let mut out = w[..last].to_vec();
    out.insert(1, w[last].clone());
    Some((
        out,
        "Thời gian đứng trước động từ",
        "Đặt thời gian ở đầu câu hoặc ngay sau chủ ngữ.",
    ))
}

fn place_last(w: &[Word]) -> Option<Fix> {
    subject(w)?;
    const ACTS: [&str; 9] = [
        "吃饭", "工作", "学习", "睡觉", "休息", "吃", "喝", "看", "买",
    ];
    let at = w.len().checked_sub(2)?;
    (is(&w[at], &["在"]) && "nN".contains(w[at + 1].pos)).then_some(())?;
    let verb = w[..at].iter().position(|x| is(x, &ACTS))?;
    let mut out = w[..verb].to_vec();
    out.extend_from_slice(&w[at..]);
    out.extend_from_slice(&w[verb..at]);
    Some((
        out,
        "Nơi chốn đứng trước động từ",
        "Tiếng Việt: ăn cơm ở nhà. Tiếng Trung: ở nhà ăn cơm.",
    ))
}

fn all_order(w: &[Word]) -> Option<Fix> {
    const MANY: [&str; 6] = ["我们", "你们", "他们", "她们", "咱们", "大家"];
    let i = w
        .windows(2)
        .position(|p| is(&p[0], &["都", "也"]) && is(&p[1], &MANY))?;
    // 连老师都我们… hay câu dài thì không chắc; chỉ sửa khi đứng đầu câu.
    (i == 0 && w.len() > 2).then_some(())?;
    Some((
        swap(w, 0, 2, &[w[1].clone(), w[0].clone()]),
        "都, 也 đứng sau chủ ngữ",
        "Tiếng Việt: đều, cũng. Tiếng Trung: 我们都…, 我们也…",
    ))
}

fn meet(w: &[Word]) -> Option<Fix> {
    const PAIRED: [&str; 4] = ["见面", "结婚", "聊天", "吵架"];
    let who = w.last().filter(|x| is(x, &PEOPLE))?;
    // Xét theo chữ, vì 想见面 có thể bị cắt thành 想见 + 面.
    let head: String = w[..w.len() - 1].iter().map(|x| x.text.as_str()).collect();
    let verb = PAIRED.iter().find(|v| head.ends_with(**v))?;
    let head = head.strip_suffix(verb)?;
    (!head.is_empty() && !head.contains(['跟', '和', '与'])).then_some(())?;
    let out = [new(head, '?'), new("跟", 'p'), who.clone(), new(verb, 'v')];
    Some((
        out.to_vec(),
        "见面, 结婚 không mang tân ngữ",
        "Nói \"với ai\" bằng 跟 đặt trước: 跟你见面, 跟他结婚.",
    ))
}

fn choice_question(w: &[Word]) -> Option<Fix> {
    let last = w.len().checked_sub(1)?;
    let text: String = w.iter().map(|x| x.text.as_str()).collect();
    const EITHER: [&str; 8] = [
        "是不是",
        "有没有",
        "好不好",
        "能不能",
        "会不会",
        "要不要",
        "去不去",
        "对不对",
    ];
    (is(&w[last], &["吗"]) && EITHER.iter().any(|e| text.contains(e))).then_some(())?;
    // 你知道他是不是老师吗 thì đúng.
    (!w.iter()
        .any(|x| is(x, &["知道", "记得", "明白", "告诉", "懂"])))
    .then_some(())?;
    Some((
        w[..last].to_vec(),
        "Câu hỏi 是不是, 有没有 không dùng 吗",
        "Kiểu hỏi \"có… không\" này đã là câu hỏi rồi.",
    ))
}

fn a_bit(w: &[Word]) -> Option<Fix> {
    let last = w.len().checked_sub(1)?;
    let i = last.checked_sub(1)?;
    (is(&w[i], &["一点", "一点儿"]) && w[last].pos == 'a').then_some(())?;
    (i > 0 && "rntN".contains(w[i - 1].pos)).then_some(())?;
    Some((
        swap(w, i, 1, &[new("有点", 'd')]),
        "\"Hơi\" là 有点, không phải 一点",
        "有点 đứng trước tính từ: 有点贵. 一点 đứng sau: 贵一点.",
    ))
}

fn again(w: &[Word]) -> Option<Fix> {
    let i = w.iter().position(|x| is(x, &["再"]))?;
    (i > 0 && w.get(i + 1)?.pos == 'v').then_some(())?;
    let past = |x: &Word| is(x, &["昨天", "前天", "昨晚", "上周"]);
    (past(&w[i - 1]) || i > 1 && past(&w[i - 2]) && is(&w[i - 1], &PEOPLE)).then_some(())?;
    Some((
        swap(w, i, 1, &[new("又", 'd')]),
        "Việc đã lặp lại thì dùng 又",
        "再 cho lần sắp tới, 又 cho lần đã xảy ra.",
    ))
}
