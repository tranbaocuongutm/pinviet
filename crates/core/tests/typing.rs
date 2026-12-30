use pinviet_core::{Dict, Engine, Kind, Session};

fn engine() -> Engine {
    Engine::new(Dict::seed())
}
fn texts(e: &Engine, input: &str) -> Vec<String> {
    e.candidates(input, &[], 60)
        .into_iter()
        .map(|c| c.text)
        .collect()
}
fn first(input: &str) -> String {
    texts(&engine(), input).first().cloned().unwrap_or_default()
}
fn typed(s: &mut Session, keys: &str) {
    for c in keys.chars() {
        assert!(s.input(c), "phím {c} bị từ chối");
    }
}

#[test]
fn go_du_am() {
    for (keys, want) in [
        ("nihao", "你好"),
        ("xuesheng", "学生"),
        ("zhongguo", "中国"),
        ("yuenan", "越南"),
        ("nvren", "女人"),
        ("lvyou", "旅游"),
        ("wo", "我"),
        ("xi'an", "西安"),
        ("weishenme", "为什么"),
    ] {
        assert_eq!(first(keys), want, "{keys}");
    }
}

#[test]
fn moi_o_co_du_thong_tin_tieng_viet() {
    let c = &engine().candidates("xuesheng", &[], 9)[0];
    assert_eq!(
        (c.pinyin.as_str(), c.hanviet.as_str()),
        ("xué sheng", "học sinh")
    );
    assert!(c.gloss.contains("sinh viên"));
}

#[test]
fn go_tat_va_go_do() {
    let e = engine();
    assert!(texts(&e, "xs")[..5].contains(&"学生".into()));
    assert!(texts(&e, "zgr").contains(&"中国人".into()));
    assert_eq!(texts(&e, "xueshe")[0], "学生");
    assert!(texts(&e, "zhong")[..6].contains(&"中国".into()));
}

#[test]
fn chap_nhan_lan_z_zh() {
    let mut e = engine();
    assert_eq!(texts(&e, "zongguo")[0], "中国");
    // 老四 đọc đúng là laosi nên đứng đầu, 老师 (laoshi) ngay sau.
    assert!(texts(&e, "laosi")[..2].contains(&"老师".into()));
    e.options.fuzzy = false;
    assert!(!texts(&e, "laosi").contains(&"老师".into()));
}

#[test]
fn lan_am_trong_cau() {
    let e = engine();
    for (typed, want) in [
        ("woshilaosi", "我是老师"),
        ("woquzongguo", "我去中国"),
        ("nihaolaosi", "你好老师"),
        ("woqucifan", "我去吃饭"),
    ] {
        assert_eq!(texts(&e, typed)[0], want, "{typed}");
    }
}

#[test]
fn go_tieng_viet_ra_chu_han() {
    let e = engine();
    let top = |line: &str| {
        let (used, list) = e.from_vietnamese(line, 5);
        (
            used,
            list.first().map(|c| c.text.clone()).unwrap_or_default(),
        )
    };
    assert_eq!(top("cam on"), (6, "谢谢".into()));
    assert_eq!(top("tôi muốn cảm ơn"), (6, "谢谢".into()));
    assert_eq!(top("你好 cà phê "), (7, "咖啡".into()));
    assert_eq!(top("").0, 0);
    assert_eq!(top("qwrt").0, 0);
}

#[test]
fn tach_am_nhap_nhang() {
    let e = engine();
    let xian = texts(&e, "xian");
    assert!(xian.contains(&"先".into()) && xian.contains(&"西安".into()));
    let fangan = texts(&e, "fangan");
    assert!(fangan.contains(&"方案".into()) && fangan.contains(&"反感".into()));
    assert!(!texts(&e, "xi'an").contains(&"先".into()));
}

#[test]
fn ghep_cau_co_nghia_tung_tu() {
    let c = engine().candidates("woaiyuenan", &[], 9).remove(0);
    assert_eq!((c.text.as_str(), c.kind), ("我爱越南", Kind::Sentence));
    assert_eq!(c.gloss, "tôi · yêu · Việt Nam");
    assert_eq!(first("wozaixuexizhongwen"), "我在学习中文");
}

#[test]
fn chon_tung_phan_roi_chen() {
    let (mut e, mut s) = (engine(), Session::default());
    typed(&mut s, "woaini");
    let pick = |s: &Session, e: &Engine, t: &str| {
        s.candidates(e, 60)
            .into_iter()
            .find(|c| c.text == t)
            .unwrap()
    };
    let c = pick(&s, &e, "我");
    assert_eq!(s.select(&mut e, &c), None);
    assert_eq!(s.preedit(), "我ai ni");
    let c = pick(&s, &e, "爱");
    assert_eq!(s.select(&mut e, &c), None);
    let c = pick(&s, &e, "你");
    assert_eq!(s.select(&mut e, &c).as_deref(), Some("我爱你"));
    assert!(s.is_empty());
}

#[test]
fn xoa_lui_hoan_tac_lan_chon() {
    let (mut e, mut s) = (engine(), Session::default());
    typed(&mut s, "wom");
    let c = s
        .candidates(&e, 60)
        .into_iter()
        .find(|c| c.text == "我")
        .unwrap();
    assert_eq!(s.select(&mut e, &c), None);
    assert!(s.backspace());
    assert_eq!(s.preedit(), "wo");
    assert_eq!(e.export_learned(), "");
    s.backspace();
    s.backspace();
    assert!(s.is_empty() && !s.backspace());
}

#[test]
fn hoc_thoi_quen_va_luu_lai() {
    let mut e = engine();
    assert_eq!(texts(&e, "ta")[0], "他");
    e.learn(&[], "她");
    assert_eq!(texts(&e, "ta")[0], "她");
    let mut other = engine();
    other.import_learned(&e.export_learned());
    assert_eq!(texts(&other, "ta")[0], "她");
}

#[test]
fn phon_the() {
    let mut e = engine();
    e.options.traditional = true;
    assert_eq!(texts(&e, "xuesheng")[0], "學生");
}

#[test]
fn khong_vo_voi_dau_vao_la() {
    let e = engine();
    for s in [
        "",
        "'",
        "''",
        "i",
        "uuu",
        "vvvv",
        "ni''hao",
        "nihao'",
        "zhzhzh",
        "qqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqq",
    ] {
        for c in e.candidates(s, &[], 50) {
            assert!(c.consumed > 0 && c.consumed <= s.len());
        }
    }
    let mut s = Session::default();
    assert!(!s.input('1') && !s.input('\'') && !s.input('đ'));
    typed(&mut s, "nihao");
    assert_eq!(s.commit_raw(), "nihao");
}

#[test]
fn moi_am_trong_tu_dien_deu_hop_le() {
    let d = Dict::seed();
    for e in d.entries() {
        for syl in e.pinyin.split(' ') {
            let (base, _) = pinviet_core::pinyin::split_tone(syl);
            assert!(
                pinviet_core::pinyin::is_syllable(&base),
                "{} có âm lạ {syl}",
                e.simplified
            );
        }
        assert_eq!(
            e.pinyin.split(' ').count(),
            e.simplified.chars().count(),
            "{}",
            e.simplified
        );
        assert_eq!(
            e.simplified.chars().count(),
            e.traditional.chars().count(),
            "{}",
            e.simplified
        );
        let hv = e.hanviet.split(' ').count();
        assert_eq!(
            hv,
            e.simplified.chars().count(),
            "Hán Việt của {}",
            e.simplified
        );
    }
    assert!(Dict::parse("a|b").is_err());
}

fn after(context: &str, keys: &str) -> Vec<String> {
    let (e, mut s) = (engine(), Session::default());
    s.set_context(&e, context);
    typed(&mut s, keys);
    s.candidates(&e, 20).into_iter().map(|c| c.text).collect()
}

#[test]
fn ngu_canh_chon_chu_dong_am() {
    // de: 的 / 得 / 地 ; zai: 在 / 再 ; zuo: 坐 / 做 ; ben, zhong...
    assert_eq!(after("我", "de")[0], "的");
    assert_eq!(after("我在", "jia")[0], "家");
    assert_eq!(after("", "zai")[0], "在");
    assert_eq!(after("请", "zuo")[0], "坐");
    assert_eq!(after("一", "ben")[0], "本");
    assert_eq!(first("tashuodehenhao"), "他说得很好");
    assert_eq!(first("wodeshu"), "我的书");
    assert_eq!(first("womenzuofeijiqubeijing"), "我们坐飞机去北京");
    assert_eq!(first("woxiangheyibeikafei"), "我想喝一杯咖啡");
}

fn guesses(context: &str) -> Vec<String> {
    let (e, mut s) = (engine(), Session::default());
    s.set_context(&e, context);
    s.candidates(&e, 8).into_iter().map(|c| c.text).collect()
}

#[test]
fn doan_tu_ke_tiep() {
    assert!(guesses("我想喝")[..5].contains(&"咖啡".into()));
    assert!(guesses("太贵").contains(&"了".into()));
    assert!(guesses("因为我很忙，").contains(&"所以".into()));
    assert!(guesses("").is_empty());
    // Dấu chấm mở câu mới, không đoán theo câu cũ.
    assert!(guesses("我想喝。").is_empty());
}

fn tip_titles(sentence: &str) -> Vec<(&'static str, bool)> {
    let e = engine();
    e.tips(&e.read_context(sentence), 3)
        .into_iter()
        .map(|t| (t.title, t.fix))
        .collect()
}

#[test]
fn sua_loi_nguoi_viet_hay_mac() {
    for (wrong, title) in [
        ("我不有钱", "Dùng 没有, không dùng 不有"),
        ("二个人", "Trước lượng từ dùng 两"),
        ("三书", "Thiếu lượng từ"),
        ("朋友的我", "Người sở hữu đứng trước 的"),
        ("我是很高兴", "Bỏ 是 trước tính từ"),
        ("我学习中文在越南", "Nơi chốn đứng trước động từ"),
        ("我去北京明天", "Thời gian thường đứng trước động từ"),
        ("你吃什么吗", "Bỏ 吗"),
        ("书这", "这/那 đứng trước danh từ"),
    ] {
        assert_eq!(tip_titles(wrong).first(), Some(&(title, true)), "{wrong}");
    }
    for right in [
        "我没有钱",
        "两个人",
        "三本书",
        "我的朋友",
        "我很高兴",
        "我在越南学习中文",
        "我明天去北京",
        "你吃什么",
        "这本书",
        "他比我高",
        "今天天气很好",
        "我是学生",
        "你好吗",
        "我们一起去吃饭吧",
    ] {
        assert!(
            tip_titles(right).iter().all(|t| !t.1),
            "báo nhầm: {right} {:?}",
            tip_titles(right)
        );
    }
}

#[test]
fn tra_nguoc_tieng_viet() {
    let e = engine();
    let hit = |q: &str| {
        e.lookup(q, 5)
            .into_iter()
            .map(|c| c.text)
            .collect::<Vec<_>>()
    };
    assert_eq!(hit("cảm ơn")[0], "谢谢");
    assert_eq!(hit("cam on")[0], "谢谢");
    assert_eq!(hit("cà phê")[0], "咖啡");
    assert!(hit("học sinh").contains(&"学生".into()));
    assert!(hit("mua").contains(&"买".into()));
    assert!(hit("  ").is_empty());
}

#[test]
fn mach_cach_go() {
    let e = engine();
    let tip = |keys: &str, i: usize| {
        let c = &e.candidates(keys, &[], 9)[i];
        e.typing_tip(keys, c)
    };
    assert_eq!(
        tip("zongguo", 0).as_deref(),
        Some("Âm chuẩn là zhōng guó (zhong guo)")
    );
    assert_eq!(tip("xuesheng", 0).as_deref(), Some("Gõ tắt: xs"));
    assert_eq!(tip("wo", 0), None);
    let c = &e.lookup("cảm ơn", 1)[0];
    assert_eq!(e.typing_tip("", c).as_deref(), Some("Gõ: xiexie"));
}

#[test]
fn hoc_cap_tu_va_on_tap() {
    let (mut e, mut s) = (engine(), Session::default());
    for _ in 0..3 {
        s.set_context(&e, "我喝");
        typed(&mut s, "pijiu");
        let c = s.candidates(&e, 1).remove(0);
        assert_eq!(s.select(&mut e, &c).as_deref(), Some("啤酒"));
    }
    s.set_context(&e, "我喝");
    assert_eq!(s.candidates(&e, 1)[0].text, "啤酒");
    assert_eq!(e.review(5)[0].0.simplified, "啤酒");
}

#[test]
fn tu_rieng_de_len_tu_dien_nen() {
    let extra =
        "你好||ni3 hao3|nhĩ hảo|999|x|chào nhé\ndòng hỏng\n奶茶||nai3 cha2|nãi trà|700|n|trà sữa\n";
    let e = Engine::new(Dict::with_extra(pinviet_core::SEED, extra).unwrap());
    assert_eq!(e.dict().len(), Dict::seed().len() + 1);
    assert_eq!(e.candidates("nihao", &[], 1)[0].gloss, "chào nhé");
    assert_eq!(e.candidates("naicha", &[], 1)[0].text, "奶茶");
}

#[test]
fn doan_dau_cau_de_sua_giua_chung() {
    let (mut e, mut s) = (engine(), Session::default());
    typed(&mut s, "woxianghecha");
    let list = s.candidates(&e, 9);
    let texts: Vec<&str> = list.iter().map(|c| c.text.as_str()).collect();
    assert_eq!(texts[..4], ["我想喝茶", "我想喝", "我想", "我"]);
    assert_eq!(s.select(&mut e, &list[2]), None);
    assert_eq!(s.preedit(), "我想he cha");
}

fn live(s: &Session, e: &Engine) -> String {
    s.live(e, &s.candidates(e, 20), 0)
}

#[test]
fn chu_han_hien_thang_khi_go() {
    let mut e = engine();
    for (keys, want) in [
        ("woxianghe", "我想喝"),
        ("woxiangh", "我想h"),
        ("woaiyuenan", "我爱越南"),
        ("w", "w"),
        ("nh", "n h"),
        ("hello", "he l lo"),
    ] {
        let mut s = Session::default();
        typed(&mut s, keys);
        let shown = live(&s, &e);
        if keys != "hello" {
            assert_eq!(shown, want, "{keys}");
        } else {
            assert!(shown.is_ascii(), "{shown}");
        }
        let list = s.candidates(&e, 20);
        let text = s.commit_live(&mut e, &list, 0);
        // Chữ lẻ ở cuối (我想h) thì chèn ô đang chọn.
        let want = match keys {
            "woxiangh" => "我想喝".to_string(),
            _ => shown.replace(' ', ""),
        };
        assert_eq!(text, want, "{keys}");
        assert!(s.is_empty());
    }
}

#[test]
fn doan_tiep_ngay_trong_luc_go() {
    let mut e = engine();
    let mut s = Session::default();
    s.extend = true;
    typed(&mut s, "woxianghe");
    let list = s.candidates(&e, 20);
    assert_eq!(list[0].text, "我想喝");
    assert_eq!(
        (list[1].text.as_str(), list[1].kind),
        ("我想喝茶", Kind::Extension)
    );
    assert!(list[1].gloss.contains("trà"));
    assert_eq!(s.live(&e, &list, 1), "我想喝茶");
    assert!(e
        .structure(&s.sentence(Some(&list[0])))
        .starts_with("我 đại từ + 想"));
    assert_eq!(s.commit_live(&mut e, &list, 1), "我想喝茶");
}

#[test]
fn tu_cuoi_go_do_van_ra_chu() {
    for (keys, want) in [
        ("woxianghekafe", "我想喝咖啡"),
        ("woxianghekaf", "我想喝咖啡"),
        ("kafe", "咖啡"),
        ("woaiyuena", "我爱越南"),
        ("woshixueshe", "我是学生"),
    ] {
        let mut e = engine();
        let mut s = Session::default();
        s.extend = true;
        typed(&mut s, keys);
        let list = s.candidates(&e, 20);
        assert_eq!(list[0].text, want, "{keys}");
        assert_eq!(s.commit_live(&mut e, &list, 0), want, "{keys}");
    }
}

/// Câu thường ngày với từ điển đầy đủ; mỗi dòng của cau.txt là `phím chữ`.
#[test]
fn cau_thuong_ngay_voi_tu_dien_day_du() {
    let root = concat!(env!("CARGO_MANIFEST_DIR"), "/../../data/dict.txt");
    let Ok(text) = std::fs::read_to_string(root) else {
        return; // Chưa nạp từ điển.
    };
    let e = Engine::new(Dict::parse(text).unwrap());
    let wrong: Vec<String> = include_str!("cau.txt")
        .lines()
        .filter_map(|l| {
            let (keys, want) = l.split_once(' ')?;
            let got = &e.candidates(keys, &[], 5)[0].text;
            (got != want).then(|| format!("{keys}: {got}, cần {want}"))
        })
        .collect();
    assert!(wrong.is_empty(), "{wrong:#?}");
}

#[test]
fn chu_thich_cau_dich_san() {
    let e = engine();
    let c = e.describe("我想喝咖啡，谢谢！");
    assert_eq!(c.text, "我想喝咖啡，谢谢！");
    assert_eq!(c.pinyin, "wǒ xiǎng hē kā fēi xiè xie");
    assert!(c.gloss.contains("cà phê"), "{}", c.gloss);
    assert_eq!(c.words.len(), 5);
}

/// Gõ và chèn từng từ của một câu, như người dùng thật.
fn type_words(e: &mut Engine, before: &str, words: &[(&str, &str)]) {
    let mut s = Session::default();
    s.set_context(e, before);
    for (keys, want) in words {
        keys.chars().for_each(|c| assert!(s.input(c)));
        let c = s.candidates(e, 60).into_iter().find(|c| c.text == *want);
        s.select(e, &c.unwrap_or_else(|| panic!("không thấy {want}")));
    }
}

fn next_word(e: &Engine, before: &str) -> String {
    let mut s = Session::default();
    s.set_context(e, before);
    s.candidates(e, 1).remove(0).text
}

/// Từ ngay trước giống hệt nhau (喝), chỉ khác từ đứng xa hơn. Đếm cặp từ không làm được.
#[test]
fn rotrix_nho_theo_ngu_canh() {
    let mut e = engine();
    for _ in 0..3 {
        type_words(&mut e, "早上我喝", &[("kafei", "咖啡")]);
        type_words(&mut e, "晚上我喝", &[("cha", "茶")]);
    }
    assert_eq!(next_word(&e, "早上我喝"), "咖啡");
    assert_eq!(next_word(&e, "晚上我喝"), "茶");
}

#[test]
fn rotrix_luu_va_quen() {
    let dir = std::env::temp_dir().join(format!("pinviet-{}", std::process::id()));
    std::fs::create_dir_all(&dir).unwrap();
    let open = || {
        let mut e = engine();
        e.open_memory(&dir);
        e
    };
    let mut e = open();
    for _ in 0..3 {
        type_words(&mut e, "早上我喝", &[("kafei", "咖啡")]);
        type_words(&mut e, "晚上我喝", &[("cha", "茶")]);
    }
    let counts = e.export_learned();
    let mut again = open();
    assert_eq!(again.export_learned(), counts);
    assert_eq!(next_word(&again, "早上我喝"), "咖啡");
    // Ô mật khẩu, cửa sổ ẩn danh: không để lại gì.
    again.private = true;
    type_words(&mut again, "", &[("cha", "茶")]);
    assert_eq!(open().export_learned(), counts);
    // Nhật ký dài quá thì tự dồn lại mà không đếm trùng.
    let log = dir.join("rotrix.log");
    let line = "我 喝\t茶\n".repeat(pinviet_core::rotrix::SLOTS * 2);
    std::fs::write(&log, std::fs::read_to_string(&log).unwrap() + &line).unwrap();
    let full = open().export_learned();
    assert!(std::fs::read_to_string(&log).unwrap().lines().count() < line.lines().count());
    assert_eq!(open().export_learned(), full);
    again.forget();
    assert_eq!(open().export_learned(), "");
    std::fs::remove_dir_all(&dir).unwrap();
}

/// `cargo test --release -- --ignored --nocapture rotrix_toc_do`
#[test]
#[ignore]
fn rotrix_toc_do() {
    use pinviet_core::rotrix::{Rotrix, SLOTS};
    let e = engine();
    let mut r = Rotrix::default();
    let words = [
        "我", "你", "他", "想", "喝", "茶", "咖啡", "去", "学校", "看",
    ];
    let line = |i: usize| {
        (0..4)
            .map(|k| words[(i / 10usize.pow(k)) % 10])
            .collect::<String>()
    };
    for i in 0..SLOTS {
        r.remember(&e.read_context(&line(i)), words[i % 7]);
    }
    let q = e.read_context("早上我想喝");
    let t = std::time::Instant::now();
    for _ in 0..1000 {
        std::hint::black_box(r.attend(std::hint::black_box(&q)));
    }
    println!("{} ô nhớ: {:?} mỗi lần hỏi", r.len(), t.elapsed() / 1000);
}

/// Hai từ hay gặp phải thắng một từ hiếm đọc giống hệt, mà từ có sẵn vẫn giữ nghĩa của nó.
#[test]
fn cum_quen_thang_tu_hiem() {
    let rare = "尼斯||ni2 si1||383|n|Nice (thành phố ở Pháp)\n卧室|臥室|wo4 shi4||479|n|phòng ngủ\n号码|號碼|hao4 ma3||516|n|số\n踏实|踏實|ta1 shi5||468|a|cơ sở vững chắc; ổn định; vững vàng";
    let engine = Engine::new(Dict::parse(format!("{}\n{rare}", pinviet_core::SEED)).unwrap());
    for (typed, text) in [
        ("woshi", "我是"),
        ("nishi", "你是"),
        ("tashi", "他是"),
        ("haoma", "好吗"),
        ("xianzai", "现在"),
    ] {
        assert_eq!(engine.candidates(typed, &[], 5)[0].text, text, "{typed}");
    }
    let hello = &engine.candidates("nihao", &[], 5)[0];
    assert_eq!(
        (hello.text.as_str(), hello.gloss.as_str()),
        ("你好", "xin chào")
    );
}

#[test]
fn go_tat_ca_cau_bang_chu_cai_dau() {
    let mut e = engine();
    // Nhiều câu trọn vẹn để chọn, câu nào cũng dùng hết phần đã gõ.
    let whole = |e: &Engine| {
        let list = e.candidates("wxhkf", &[], 9);
        list.into_iter()
            .filter(|c| c.consumed == 5)
            .map(|c| c.text)
            .collect::<Vec<_>>()
    };
    assert!(whole(&e).len() > 1, "{:?}", whole(&e));
    // Đã viết câu nào thì gõ tắt ra ngay câu đó.
    for (text, keys) in [("我想喝咖啡", "wxhkf"), ("我爱越南", "wayn")] {
        let words = e.read_context(text);
        for i in 0..words.len() {
            e.learn(&words[..i], &words[i].text);
        }
        let list = texts(&e, keys);
        assert!(list.iter().take(3).any(|t| t == text), "{keys}: {list:?}");
    }
    assert_eq!(whole(&e)[0], "我想喝咖啡");
    let c = &e.candidates("woxianghekafei", &[], 1)[0];
    assert_eq!(
        e.typing_tip("woxianghekafei", c).as_deref(),
        Some("Gõ tắt: wxhkf")
    );
}

#[test]
fn tu_dien_lap_san_giong_ban_chu() {
    let plain = Dict::seed();
    let file: &'static [u8] = plain.pack().leak();
    let ready = Dict::open(file).unwrap();
    assert!(plain.entries().eq(ready.entries()));
    assert_eq!(plain.find("你好"), ready.find("你好"));
    let ready = ready.extended("奶茶|奶茶|nai3 cha2|nãi trà|700|n|trà sữa riêng");
    assert_eq!(ready.find("奶茶").unwrap().gloss, "trà sữa riêng");
    assert_eq!(
        Engine::new(ready).candidates("nihao", &[], 1)[0].text,
        "你好"
    );
    // Tệp cụt hay không đúng dạng thì từ chối, không sập.
    for n in [0, 3, 50, 200, file.len() - 1] {
        assert!(Dict::open(&file[..n]).is_none(), "{n}");
    }
    assert!(Dict::open("你|你|ni3||1|r|bạn".as_bytes()).is_none());
}
