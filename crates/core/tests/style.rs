use pinviet_core::{keeps_meaning, restyle, Dict, Engine, Style};

#[test]
fn doi_van_phong() {
    use Style::*;
    for (text, style, want) in [
        (
            "你好，你在香港有公司吗？",
            Standard,
            "你好，你在香港有公司吗？",
        ),
        (
            "你好，你在香港有公司吗？",
            Polite,
            "您好，请问您在香港有公司吗？",
        ),
        (
            "你好，你们公司在香港吗？",
            Business,
            "您好，请问贵公司在香港吗？",
        ),
        (
            "请在星期五之前把报价发给我。",
            Polite,
            "麻烦您在星期五之前把报价发给我。",
        ),
        (
            "请在星期五之前把报价发给我。",
            Business,
            "烦请您在星期五之前把报价发给我。",
        ),
        (
            "抱歉，货物延迟了两天，希望您能谅解。",
            Casual,
            "不好意思，货物延迟了两天，希望你能理解。",
        ),
        ("我想喝咖啡。", Business, "我想喝咖啡。"),
        ("我们一起吃饭好吗？", Polite, "我们一起吃饭好吗？"),
        ("谢谢你。", Business, "感谢您。"),
    ] {
        assert_eq!(restyle(text, style), want);
    }
}

/// Các câu AI đã viết sai thật lúc đo.
#[test]
fn chan_ban_viet_lai_sai_nghia() {
    for (a, b) in [
        ("我想喝咖啡。", "请问您想喝咖啡吗？"),
        ("我想喝咖啡。", "请问贵公司是否需要咖啡？"),
        (
            "谢谢你的帮助，我们下周再联系。",
            "敬请接受贵公司的帮助，贵方下周再联系。",
        ),
        ("请在星期五之前把报价发给我。", "星期五之前把报价发给我哈？"),
        ("我想买三书。", "我买了三个书。」} 3.jpeg"),
        ("这款咖啡机保修多久？", "这款咖啡机的保修期为2年。"),
        ("你好，你在香港有公司吗？", "您好，我们没有在香港的公司。"),
    ] {
        assert!(!keeps_meaning(a, b), "{b}");
    }
    for (a, b) in [
        ("你好，你在香港有公司吗？", "请问贵公司是否在香港设有公司？"),
        (
            "请在星期五之前把报价发给我。",
            "麻烦您在星期五之前把报价发给我，谢谢。",
        ),
        ("你明天几点到？", "你明天几点到呀？"),
    ] {
        assert!(keeps_meaning(a, b), "giữ ý: {a} → {b}");
    }
}

#[test]
fn dich_du_phong_va_hoc_cau() {
    let mut e = Engine::new(Dict::seed());
    let draft = e.draft("tôi muốn uống cà phê").unwrap();
    assert!(
        draft.starts_with('我') && draft.ends_with("喝咖啡"),
        "{draft}"
    );
    assert_eq!(e.draft("xyz abc def"), None);
    e.learn_sentence("我在家吃饭。");
    assert!(e.export_learned().contains("吃饭"));
}
