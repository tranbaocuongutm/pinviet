//! `pinviet`                       gõ thử trong terminal
//! `pinviet import CEDICT [JIEBA]` đổi từ điển dạng CEDICT sang dạng của PinViet
//! `pinviet pack TỪ_ĐIỂN TỆP`      lập sẵn bảng tra để bàn phím mở ngay
//! `pinviet pack-speech GỐC TỆP`  xếp lại mô hình nghe để đọc thẳng từ tệp, bỏ phần không dùng
//! `pinviet bench TỪ_ĐIỂN`         đo thời gian mỗi phím

mod import;
mod speech;

use pinviet_core::{Dict, Engine, Session};
use std::io::{BufRead, Write};

type Result<T> = std::result::Result<T, Box<dyn std::error::Error>>;

fn main() -> Result<()> {
    let args: Vec<String> = std::env::args().skip(1).collect();
    match args.iter().map(String::as_str).collect::<Vec<_>>()[..] {
        [] => repl(Dict::seed()),
        ["--dict", path] => repl(Dict::parse(std::fs::read_to_string(path)?)?),
        ["import", cedict] => run_import(cedict, None),
        ["import", cedict, jieba] => run_import(cedict, Some(jieba)),
        ["pack", path, out] => {
            let dict = Dict::parse(std::fs::read_to_string(path)?)?;
            Ok(std::fs::write(out, dict.pack())?)
        }
        ["pack-speech", path, out] => {
            Ok(std::fs::write(out, speech::pack(&std::fs::read(path)?)?)?)
        }
        ["bench", path] => bench(std::fs::read_to_string(path)?),
        _ => Err(
            "dùng: pinviet [--dict FILE] | import CEDICT [JIEBA] | pack FILE TỆP | pack-speech GỐC TỆP | bench FILE"
                .into(),
        ),
    }
}

fn run_import(cedict: &str, jieba: Option<&str>) -> Result<()> {
    let jieba = jieba
        .map(std::fs::read_to_string)
        .transpose()?
        .unwrap_or_default();
    let (text, skipped) = import::convert(&std::fs::read_to_string(cedict)?, &jieba);
    let n = Dict::parse(text.clone())?.len();
    std::io::stdout().write_all(text.as_bytes())?;
    eprintln!("{n} mục, bỏ qua {skipped} dòng không có pinyin gõ được");
    Ok(())
}

fn repl(dict: Dict) -> Result<()> {
    let mut engine = Engine::new(dict);
    let mut session = Session::default();
    println!("Gõ pinyin rồi Enter. Số để chọn ô. ?từ để tra tiếng Việt. :q để thoát.");
    let mut document = String::new();
    let mut shown = Vec::new();
    for line in std::io::stdin().lock().lines() {
        let line = line?;
        let line = line.trim();
        if line == ":q" {
            break;
        }
        if let Some(q) = line.strip_prefix('?') {
            session.clear();
            shown = engine.lookup(q, 9);
        } else if let Ok(n) = line.parse::<usize>() {
            let Some(c) = n.checked_sub(1).and_then(|i| shown.get(i)).cloned() else {
                continue;
            };
            if let Some(text) = session.select(&mut engine, &c) {
                document.push_str(&text);
            }
            shown = session.candidates(&engine, 9);
        } else {
            for c in line.chars() {
                session.input(c);
            }
            shown = session.candidates(&engine, 9);
        }
        println!("\n{document}[{}]", session.preedit());
        for (i, c) in shown.iter().enumerate() {
            println!(
                "{:>2}. {}  {}  [{}]  {}",
                i + 1,
                c.text,
                c.pinyin,
                c.hanviet,
                c.gloss
            );
        }
        if let Some(t) = shown.first().and_then(|c| session.typing_tip(&engine, c)) {
            println!("    {t}");
        }
        for t in session.tips(&engine, shown.first(), 2) {
            println!(
                "    {} {}. {} Ví dụ: {}",
                if t.fix { "SỬA" } else { "HỌC" },
                t.title,
                t.body,
                t.example
            );
        }
    }
    Ok(())
}

fn bench(text: String) -> Result<()> {
    let t = std::time::Instant::now();
    let dict = Dict::parse(text)?;
    println!("nạp {} mục: {:?}", dict.len(), t.elapsed());
    let engine = Engine::new(dict);
    let keys = "womenmingtianyiqiqubeijingxuexizhongwen";
    let mut worst = std::time::Duration::ZERO;
    let start = std::time::Instant::now();
    for i in 1..=keys.len() {
        let t = std::time::Instant::now();
        std::hint::black_box(engine.candidates(&keys[..i], &[], 50));
        worst = worst.max(t.elapsed());
    }
    println!(
        "câu {} phím: trung bình {:?}, chậm nhất {worst:?}",
        keys.len(),
        start.elapsed() / keys.len() as u32
    );
    let context = engine.read_context("我想喝");
    let t = std::time::Instant::now();
    std::hint::black_box(engine.predict(&context, 9));
    println!("đoán từ kế tiếp: {:?}", t.elapsed());
    Ok(())
}
