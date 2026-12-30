//! Đổi văn phong câu tiếng Trung bằng luật cố định: chỉ đổi xưng hô và lời xã giao,
//! không đụng tới nội dung.

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Style {
    Standard,
    Casual,
    Polite,
    Business,
}

impl Style {
    pub fn from_index(i: usize) -> Self {
        [Self::Standard, Self::Casual, Self::Polite, Self::Business]
            .get(i)
            .copied()
            .unwrap_or(Self::Standard)
    }
}

pub fn restyle(text: &str, style: Style) -> String {
    match style {
        Style::Standard => text.to_string(),
        Style::Casual => casual(text),
        Style::Polite => polite(text),
        Style::Business => business(text),
    }
}

fn casual(text: &str) -> String {
    let mut s = text.replace('您', "你");
    for (a, b) in [
        ("请问", ""),
        ("非常抱歉", "不好意思"),
        ("抱歉", "不好意思"),
        ("谅解", "理解"),
    ] {
        s = s.replace(a, b);
    }
    s
}

fn polite(text: &str) -> String {
    let mut s = text
        .replace("你们", "\u{1}")
        .replace('你', "您")
        .replace('\u{1}', "你们");
    // Lời chào đầu câu giữ nguyên, phần xã giao thêm vào vế sau nó.
    let start = ["您好，", "您好！"]
        .iter()
        .find_map(|g| s.starts_with(g).then_some(g.len()))
        .unwrap_or(0);
    let rest = &s[start..];
    let question = rest.ends_with(['？', '?']);
    let about_us = ["我", "咱"].iter().any(|w| rest.contains(w));
    if question && !about_us && !rest.starts_with('请') {
        s.insert_str(start, "请问");
    } else if !question
        && rest.starts_with('请')
        && !rest.starts_with("请问")
        && rest.contains('我')
    {
        let tail = rest.strip_prefix("请您").or(rest.strip_prefix('请'));
        s = format!("{}麻烦您{}", &s[..start], tail.unwrap_or(rest));
    }
    s
}

fn business(text: &str) -> String {
    let mut s = polite(text);
    for (a, b) in [
        ("你们公司", "贵公司"),
        ("您的公司", "贵公司"),
        ("您公司", "贵公司"),
        ("麻烦您", "烦请您"),
        ("谢谢", "感谢"),
        ("不好意思", "非常抱歉"),
        ("对不起", "非常抱歉"),
        ("便宜一点", "优惠一些"),
        ("便宜点", "优惠一些"),
    ] {
        s = s.replace(a, b);
    }
    if s.starts_with("抱歉") {
        s.insert_str(0, "非常");
    }
    s
}

/// Câu do AI viết lại có còn giữ ý không. Chặn các lỗi đã gặp: đổi câu kể thành câu hỏi,
/// đổi người nói, bịa số, thêm chữ lạ, bỏ mất nội dung.
pub fn keeps_meaning(source: &str, rewrite: &str) -> bool {
    let question = |s: &str| s.contains(['？', '?']);
    let first = |s: &str| s.contains('我');
    let you = |s: &str| s.contains(['你', '您', '贵']);
    let digits = |s: &str| -> String {
        s.chars()
            .filter(|c| c.is_ascii_digit() || "一二两三四五六七八九十百千万".contains(*c))
            .collect()
    };
    let negative = |s: &str| s.chars().filter(|c| "不没别无".contains(*c)).count();
    let han = |s: &str| -> Vec<char> {
        s.chars()
            .filter(|c| ('\u{4e00}'..='\u{9fff}').contains(c))
            .collect()
    };
    let latin = |s: &str| s.chars().filter(char::is_ascii_alphabetic).count();
    let (a, b) = (han(source), han(rewrite));
    // Xưng hô và lời xã giao được phép đổi, chỉ đếm phần nội dung.
    let a: Vec<char> = a
        .into_iter()
        .filter(|c| !"你您好吗呢吧呀请问的把".contains(*c))
        .collect();
    let kept = a.iter().filter(|c| b.contains(c)).count();
    // 不好意思 là lời xin lỗi, không phải phủ định.
    let plain = |s: &str| {
        s.replace("不好意思", "")
            .replace("一下", "")
            .replace("一点", "")
    };
    !b.is_empty()
        && question(source) == question(rewrite)
        && first(source) == first(rewrite)
        && (you(source) || source.contains('请') || !you(rewrite))
        && digits(&plain(source)) == digits(&plain(rewrite))
        && negative(&plain(source)) == negative(&plain(rewrite))
        && latin(source) == latin(rewrite)
        && !rewrite.contains('\n')
        && kept * 10 >= a.len() * 6
        && b.len() <= han(source).len() + 8
}
