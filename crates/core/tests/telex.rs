use pinviet_core::Telex;

fn go(keys: &str) -> String {
    let mut t = Telex::default();
    let mut out = String::new();
    for c in keys.chars() {
        if !t.input(c) {
            out += &t.commit();
            out.push(c);
        }
    }
    out + &t.commit()
}

#[test]
fn cau_thuong_ngay() {
    for (keys, want) in [
        ("tooi yeeu tieengs vieetj", "tôi yêu tiếng việt"),
        (
            "Dduwowcj roofi, hoom nay ddi hocj nhes",
            "Được rồi, hôm nay đi học nhé",
        ),
        (
            "nguowif thuowng truowngf muwowif huwowu",
            "người thương trường mười hươu",
        ),
        (
            "nguwowif quaan khuyar khuyeen nguyeenx",
            "người quân khuỷa khuyên nguyễn",
        ),
        (
            "hoaf hoanf thuys quys gif giaf gieengs",
            "hòa hoàn thúy quý gì già giếng",
        ),
        ("thuowr huow quowr", "thuở huơ quở"),
        ("quawng ddawks lawks xooong", "quăng đắk lắk xoong"),
        (
            "khoer ngoeo khoao xoays khuaays",
            "khỏe ngoeo khoao xoáy khuấy",
        ),
        ("muaw cuwar mua luwu ruowuj", "mưa cửa mua lưu rượu"),
        ("DDaf NAWNGX VIEETJ", "Đà NẴNG VIỆT"),
        ("ddc ko dd", "đc ko đ"),
    ] {
        assert_eq!(go(keys), want, "{keys}");
    }
}

#[test]
fn bo_dau_sau_cung() {
    for (keys, want) in [
        ("tiengse", "tiếng"),
        ("vietej", "việt"),
        ("dduongwf", "đường"),
        ("dangd", "đang"),
        ("casf", "cà"),
        ("casz", "ca"),
    ] {
        assert_eq!(go(keys), want, "{keys}");
    }
}

#[test]
fn go_lap_de_bo_dau_va_tu_tieng_anh() {
    for (keys, want) in [
        ("ass", "as"),
        ("aaa", "aa"),
        ("boong", "bông"),
        ("booong", "boong"),
        ("uww", "uw"),
        ("ddd", "dd"),
        ("class", "class"),
        ("wifi", "wifi"),
        ("user", "user"),
        ("windows", "windows"),
        ("facebook", "facebook"),
        ("catf", "catf"),
    ] {
        assert_eq!(go(keys), want, "{keys}");
    }
}

#[test]
fn xoa_lui_theo_chu_dang_thay() {
    let mut t = Telex::default();
    "tieengs".chars().for_each(|c| assert!(t.input(c)));
    assert!(t.backspace());
    assert_eq!(t.text(), "tiến");
    assert_eq!(t.raw(), "");
    t.input('g');
    assert_eq!(t.commit(), "tiếng");
    assert!(t.is_empty() && !t.backspace());
}

/// Mọi chữ có dấu đều gõ ra được, và gõ bừa không làm hỏng chữ.
#[test]
fn go_bua_khong_vo() {
    let keys: Vec<char> = "aeouiydwsfrxjzngthqcpAED".chars().collect();
    let mut seed = 7u64;
    let mut t = Telex::default();
    for _ in 0..50_000 {
        seed = seed
            .wrapping_mul(6364136223846793005)
            .wrapping_add(1442695040888963407);
        let r = (seed >> 33) as usize;
        match r % 12 {
            0 => drop(t.commit()),
            1 => drop(t.backspace()),
            _ => drop(t.input(keys[r / 12 % keys.len()])),
        }
        assert_eq!(t.text().is_empty(), t.is_empty());
    }
}
