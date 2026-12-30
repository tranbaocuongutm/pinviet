//! Chấm câu viết sẵn. Bắt sót còn hơn báo nhầm: câu đúng tuyệt đối không được sửa.
use pinviet_core::{sentences, Dict, Engine};

fn engines() -> Vec<Engine> {
    let mut list = vec![Engine::new(Dict::seed())];
    let full = concat!(env!("CARGO_MANIFEST_DIR"), "/../../data/dict.txt");
    if let Ok(text) = std::fs::read_to_string(full) {
        list.push(Engine::new(Dict::parse(text).unwrap()));
    }
    list
}

#[test]
fn sua_dung_loi() {
    let e = engines().pop().unwrap();
    let mut bad = Vec::new();
    for (wrong, right) in [
        ("我是很高兴。", "我很高兴。"),
        ("我去学校昨天。", "我昨天去学校。"),
        ("他不有钱。", "他没有钱。"),
        ("我想买三书。", "我想买三本书。"),
        ("我有二个朋友。", "我有两个朋友。"),
        ("我比他很高。", "我比他高。"),
        ("我昨天不去公司。", "我昨天没去公司。"),
        ("你是越南人吗呢？", "你是越南人吗？"),
        ("我吃饭在家。", "我在家吃饭。"),
        ("我门明天见。", "我们明天见。"),
        ("他说的很好。", "他说得很好。"),
        ("你为什么学习中文吗？", "你为什么学习中文？"),
        ("你好，我是很高兴！", "你好，我很高兴！"),
    ] {
        let c = e.check(wrong);
        if c.fixed != right || c.reasons.is_empty() {
            bad.push(format!("{wrong} → {}, cần {right}", c.fixed));
        }
    }
    assert!(bad.is_empty(), "{bad:#?}");
}

#[test]
fn khong_bao_nham_cau_dung() {
    let right = "我在学习中文因为我喜欢中国。你好，你在香港有公司吗？我想喝咖啡。请在星期五之前把报价发给我。\
这家店很好吃，但价格有点贵。我们一起吃饭吧。他昨天没来。今天天气太好了！这个多少钱？她是我的老师。我已经到了。\
麻烦您把文件发给我，谢谢。他是很好的人。你知道他是谁吗？他做的很好吃。昨天的会议不重要。我有十二个苹果。\
我明天不去公司。他说的很对。第三人称。我住在河内。我把书放在桌子上。你有什么事吗？你昨天不是在家吗？\
我是学生。他比我高。我家有三口人。我昨天不想去。他写的书很好。我在家吃饭。一人一个。我喜欢今天。三人行必有我师。";
    let mut bad = Vec::new();
    for e in engines() {
        for s in sentences(right) {
            let c = e.check(&s);
            if c.fixed != s {
                bad.push(format!("{s} → {}", c.fixed));
            }
        }
    }
    assert!(bad.is_empty(), "{bad:#?}");
}

#[test]
fn tach_cau_giu_nguyen_van() {
    let text = "你好！  我是越南人。\n“真的吗？”他问。没有";
    let list = sentences(text);
    assert_eq!(list.concat(), text);
    assert_eq!(list.len(), 5, "{list:?}");
}
