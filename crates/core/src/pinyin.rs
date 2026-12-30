//! Âm tiết pinyin: bảng âm hợp lệ, tách chuỗi gõ, đổi số thanh điệu thành dấu.
//! Bên trong, `ü` luôn được viết là `v`.

/// Mọi âm tiết không dấu.
const SYLLABLES: &str = "a ai an ang ao ba bai ban bang bao bei ben beng bi bian biao bie bin bing bo bu \
ca cai can cang cao ce cen ceng cha chai chan chang chao che chen cheng chi chong chou chu chua chuai chuan chuang chui chun chuo ci cong cou cu cuan cui cun cuo \
da dai dan dang dao de dei den deng di dia dian diao die ding diu dong dou du duan dui dun duo e ei en eng er \
fa fan fang fei fen feng fo fou fu ga gai gan gang gao ge gei gen geng gong gou gu gua guai guan guang gui gun guo \
ha hai han hang hao he hei hen heng hong hou hu hua huai huan huang hui hun huo ji jia jian jiang jiao jie jin jing jiong jiu ju juan jue jun \
ka kai kan kang kao ke ken keng kong kou ku kua kuai kuan kuang kui kun kuo la lai lan lang lao le lei leng li lia lian liang liao lie lin ling liu lo long lou lu luan lun luo lv lve \
ma mai man mang mao me mei men meng mi mian miao mie min ming miu mo mou mu na nai nan nang nao ne nei nen neng ni nian niang niao nie nin ning niu nong nou nu nuan nuo nv nve o ou \
pa pai pan pang pao pei pen peng pi pian piao pie pin ping po pou pu qi qia qian qiang qiao qie qin qing qiong qiu qu quan que qun \
ran rang rao re ren reng ri rong rou ru rua ruan rui run ruo sa sai san sang sao se sen seng sha shai shan shang shao she shei shen sheng shi shou shu shua shuai shuan shuang shui shun shuo si song sou su suan sui sun suo \
ta tai tan tang tao te teng ti tian tiao tie ting tong tou tu tuan tui tun tuo wa wai wan wang wei wen weng wo wu \
xi xia xian xiang xiao xie xin xing xiong xiu xu xuan xue xun ya yan yang yao ye yi yin ying yo yong you yu yuan yue yun \
za zai zan zang zao ze zei zen zeng zha zhai zhan zhang zhao zhe zhei zhen zheng zhi zhong zhou zhu zhua zhuai zhuan zhuang zhui zhun zhuo zi zong zou zu zuan zui zun zuo";

/// Âm tiết hợp lệ dài nhất có 6 chữ (`zhuang`).
const MAX_SYLLABLE: usize = 6;

/// Chi phí của một mẩu chưa thành âm tiết, so với 0 cho âm tiết trọn vẹn.
const PARTIAL_COST: u32 = 1;

fn table() -> &'static std::collections::HashSet<&'static str> {
    static T: std::sync::OnceLock<std::collections::HashSet<&'static str>> =
        std::sync::OnceLock::new();
    T.get_or_init(|| SYLLABLES.split_whitespace().collect())
}

pub fn is_syllable(s: &str) -> bool {
    table().contains(s)
}

fn is_prefix(s: &str) -> bool {
    table().iter().any(|x| x.starts_with(s))
}

/// Kết quả tách tối ưu cho mọi hậu tố của chuỗi gõ.
pub struct Segmentation {
    /// `best[i] = (chi phí, số mẩu, độ dài mẩu đầu)` cho hậu tố bắt đầu ở `i`.
    best: Vec<Option<(u32, u32, usize)>>,
}

impl Segmentation {
    /// `input` chỉ gồm `a-z` và `'`.
    pub fn new(input: &str) -> Self {
        let n = input.len();
        let bytes = input.as_bytes();
        let mut best = vec![None; n + 1];
        best[n] = Some((0, 0, 0));
        for i in (0..n).rev() {
            if bytes[i] == b'\'' {
                best[i] = best[i + 1].map(|(c, k, _): (u32, u32, usize)| (c, k, 1));
                continue;
            }
            for len in 1..=MAX_SYLLABLE.min(n - i) {
                let piece = &input[i..i + len];
                let Some((c, k, _)) = best[i + len] else {
                    continue;
                };
                let cost = if is_syllable(piece) {
                    0
                } else if is_prefix(piece) {
                    PARTIAL_COST
                } else {
                    continue;
                };
                let cand = (c + cost, k + 1, len);
                // Hoà thì ưu tiên mẩu đầu dài hơn, giống thói quen đọc pinyin.
                if best[i].is_none_or(|(bc, bk, _)| (cand.0, cand.1) <= (bc, bk)) {
                    best[i] = Some(cand);
                }
            }
        }
        Self { best }
    }

    /// Chi phí tách phần còn lại từ vị trí `at`; `None` nếu không đọc được.
    pub fn cost_from(&self, at: usize) -> Option<u32> {
        self.best[at].map(|b| b.0)
    }

    /// Độ dài phần đầu gồm toàn âm trọn vẹn, khi nhiều nhất một âm cuối còn gõ dở.
    /// `None`: có chỗ gõ tắt hoặc không phải pinyin (`hello`, `nh`).
    pub fn settled(&self, input: &str) -> Option<usize> {
        let mut i = 0;
        while i < input.len() {
            let len = self.best[i]?.2;
            let piece = &input[i..i + len];
            if piece != "'" && !is_syllable(piece) {
                return (i > 0 && i + len == input.len()).then_some(i);
            }
            i += len;
        }
        Some(i)
    }

    /// Chuỗi gõ đã tách âm để hiển thị: `woaini` → `wo ai ni`.
    pub fn display(&self, input: &str) -> String {
        let mut out: Vec<&str> = Vec::new();
        let mut i = 0;
        while i < input.len() {
            match self.best[i] {
                Some((_, _, len)) => {
                    let piece = &input[i..i + len];
                    if piece != "'" {
                        out.push(piece);
                    }
                    i += len;
                }
                None => {
                    out.push(&input[i..]);
                    break;
                }
            }
        }
        out.join(" ")
    }
}

/// `lu:4` / `lü4` / `LV4` → `("lv", 4)`. Thiếu số thì là thanh nhẹ (5).
pub fn split_tone(raw: &str) -> (String, u8) {
    let s = raw.to_lowercase().replace("u:", "v").replace('ü', "v");
    match s.chars().last().and_then(|c| c.to_digit(10)) {
        Some(d @ 1..=5) => (s[..s.len() - 1].to_string(), d as u8),
        _ => (s, 5),
    }
}

/// `("hao", 3)` → `hǎo`.
pub fn mark_tone(base: &str, tone: u8) -> String {
    let chars: Vec<char> = base.chars().collect();
    // Quy tắc đặt dấu: a/e trước, rồi `ou`, còn lại là nguyên âm cuối.
    let pos = chars
        .iter()
        .position(|c| matches!(c, 'a' | 'e'))
        .or_else(|| base.find("ou"))
        .or_else(|| {
            chars
                .iter()
                .rposition(|c| matches!(c, 'i' | 'o' | 'u' | 'v'))
        });
    chars
        .iter()
        .enumerate()
        .map(|(i, &c)| {
            let t = if Some(i) == pos { tone } else { 5 };
            let row = match c {
                'a' => "āáǎàa",
                'e' => "ēéěèe",
                'i' => "īíǐìi",
                'o' => "ōóǒòo",
                'u' => "ūúǔùu",
                'v' => "ǖǘǚǜü",
                _ => return c,
            };
            row.chars().nth(usize::from(t.clamp(1, 5)) - 1).unwrap_or(c)
        })
        .collect()
}

/// `hǎo` → `hao`, `lǜ` → `lv`.
pub fn unmark(syllable: &str) -> String {
    const ROWS: [(char, &str); 6] = [
        ('a', "āáǎà"),
        ('e', "ēéěè"),
        ('i', "īíǐì"),
        ('o', "ōóǒò"),
        ('u', "ūúǔù"),
        ('v', "ǖǘǚǜü"),
    ];
    syllable
        .chars()
        .map(|c| {
            ROWS.iter()
                .find(|(_, r)| r.contains(c))
                .map_or(c, |(b, _)| *b)
        })
        .collect()
}
