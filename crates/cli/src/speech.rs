//! Đổi mô hình TinyASR (`.tzf`) sang dạng TZF8 của PinViet: trọng số xếp sẵn đúng thứ tự CPU nhân,
//! nên app dùng thẳng trên tệp thay vì chép vào RAM. Mô hình tiếng Trung bỏ thêm bộ chữ phồn thể.

use std::collections::BTreeSet;

type Result<T> = std::result::Result<T, &'static str>;
const BAD: &str = "tệp mô hình hỏng hoặc khác dạng đã biết";

struct Reader<'a> {
    b: &'a [u8],
    at: usize,
}

impl<'a> Reader<'a> {
    fn take(&mut self, n: usize) -> Result<&'a [u8]> {
        let end = self.at.checked_add(n).ok_or(BAD)?;
        let part = self.b.get(self.at..end).ok_or(BAD)?;
        self.at = end;
        Ok(part)
    }
    fn u8(&mut self) -> Result<u8> {
        Ok(self.take(1)?[0])
    }
    fn u32(&mut self) -> Result<usize> {
        let b = self.take(4)?;
        Ok(u32::from_le_bytes([b[0], b[1], b[2], b[3]]) as usize)
    }
    fn str(&mut self) -> Result<String> {
        let n = self.take(2)?;
        let n = usize::from(u16::from_le_bytes([n[0], n[1]]));
        String::from_utf8(self.take(n)?.to_vec()).map_err(|_| BAD)
    }
    fn align(&mut self) -> Result<()> {
        self.take(self.at.wrapping_neg() % 4).map(drop)
    }
}

enum Data {
    F32(Vec<f32>),
    /// Mã nguyên theo hàng, mỗi mã một byte; `scale` là byte gốc, `half` là số thực 16 bit.
    Int {
        bits: u8,
        group: usize,
        row: usize,
        codes: Vec<i8>,
        half: bool,
        scale: Vec<u8>,
    },
}

struct Tensor {
    name: String,
    dims: Vec<usize>,
    data: Data,
}

impl Tensor {
    fn read(r: &mut Reader) -> Result<Self> {
        let name = r.str()?;
        let int = r.u8()? == 1;
        let nd = r.u8()?;
        let dims = (0..nd).map(|_| r.u32()).collect::<Result<Vec<_>>>()?;
        let n: usize = dims.iter().product();
        if !int {
            r.align()?;
            let raw = r.take(n * 4)?.as_chunks().0.iter();
            let data = Data::F32(raw.map(|b| f32::from_le_bytes(*b)).collect());
            return Ok(Self { name, dims, data });
        }
        let (bits, group, half) = (r.u8()?, r.u32()?, r.u8()? == 1);
        if n == 0 || group == 0 {
            return Err(BAD);
        }
        r.align()?;
        let row = (n / dims[0]).next_multiple_of(group);
        let total = row * dims[0];
        let codes = match bits {
            8 => r.take(total)?.iter().map(|&b| b as i8).collect(),
            4 => {
                let raw = r.take(total.div_ceil(2))?;
                let nibble = |i: usize| raw[i / 2] >> (i % 2 * 4) & 15;
                (0..total).map(|i| nibble(i) as i8 - 8).collect()
            }
            _ => return Err(BAD),
        };
        r.align()?;
        let scale = r.take(total / group * if half { 2 } else { 4 })?.to_vec();
        let data = Data::Int {
            bits,
            group,
            row,
            codes,
            half,
            scale,
        };
        Ok(Self { name, dims, data })
    }

    /// Chỉ giữ `rows` hàng đầu.
    fn cut(&mut self, rows: usize) {
        match &mut self.data {
            Data::F32(v) => v.truncate(v.len() / self.dims[0] * rows),
            Data::Int { codes, scale, .. } => {
                codes.truncate(codes.len() / self.dims[0] * rows);
                scale.truncate(scale.len() / self.dims[0] * rows);
            }
        }
        self.dims[0] = rows;
    }

    /// Khối nối giữa các tầng còn để số thực: ép về 8 bit, mỗi 64 số một thang.
    fn squeeze(&mut self) {
        const GROUP: usize = 64;
        let Data::F32(v) = &self.data else { return };
        if !self.name.ends_with(".proj.weight") {
            return;
        }
        let row = v.len() / self.dims[0];
        if !row.is_multiple_of(GROUP) {
            return;
        }
        let (mut codes, mut scale) = (Vec::with_capacity(v.len()), Vec::new());
        for g in v.as_chunks::<GROUP>().0 {
            let s = g.iter().fold(0f32, |m, x| m.max(x.abs())) / 127.0;
            scale.extend(s.to_le_bytes());
            codes.extend(
                g.iter()
                    .map(|x| if s > 0.0 { (x / s).round() as i8 } else { 0 }),
            );
        }
        self.data = Data::Int {
            bits: 8,
            group: GROUP,
            row,
            codes,
            half: false,
            scale,
        };
    }

    fn write(&self, out: &mut Vec<u8>) {
        text(out, &self.name);
        out.push(u8::from(matches!(self.data, Data::Int { .. })));
        out.push(self.dims.len() as u8);
        self.dims.iter().for_each(|&d| number(out, d));
        let align = |out: &mut Vec<u8>| out.resize(out.len().next_multiple_of(4), 0);
        match &self.data {
            Data::F32(v) => {
                align(out);
                v.iter().for_each(|x| out.extend(x.to_le_bytes()));
            }
            Data::Int {
                bits,
                group,
                row,
                codes,
                half,
                scale,
            } => {
                // Bảng tra từ và phép chập được đọc theo hàng, nên để nguyên.
                let ready = self.dims.len() == 2
                    && group % 16 == 0
                    && !matches!(
                        &self.name[..],
                        "decoder.embedding.weight" | "encoder_embed.out.weight"
                    );
                out.push(if ready { bits | 64 } else { *bits });
                number(out, *group);
                out.push(u8::from(*half));
                align(out);
                out.extend(match (ready, bits) {
                    (true, _) => panels(codes, *row, *bits == 4),
                    (false, 4) => codes
                        .chunks(2)
                        .map(|c| (c[0] + 8) as u8 | (c.get(1).map_or(0, |x| x + 8) as u8) << 4)
                        .collect(),
                    (false, _) => codes.iter().map(|&c| c as u8).collect(),
                });
                align(out);
                out.extend(scale);
            }
        }
    }
}

/// Từng cụm 8 hàng, đúng thứ tự `kernels::place` của TinyASR cho lệnh `sdot`.
fn panels(codes: &[i8], row: usize, int4: bool) -> Vec<u8> {
    let size = row * 8 / if int4 { 2 } else { 1 };
    let mut out = Vec::new();
    for rows in codes.chunks(row * 8) {
        let mut p = vec![0u8; size];
        for (i, &c) in rows.iter().enumerate() {
            let (o, k) = (i / row, i % row);
            let lane = o / 4 * 16 + o % 4 * 4 + k % 4;
            if int4 {
                p[k / 8 * 32 + lane] |= (c as u8 & 15) << (k / 4 % 2 * 4);
            } else {
                p[k / 4 * 32 + lane] = c as u8;
            }
        }
        out.extend(p);
    }
    out
}

fn number(out: &mut Vec<u8>, n: usize) {
    out.extend((n as u32).to_le_bytes());
}

fn text(out: &mut Vec<u8>, s: &str) {
    out.extend((s.len() as u16).to_le_bytes());
    out.extend(s.as_bytes());
}

pub fn pack(file: &[u8]) -> Result<Vec<u8>> {
    let mut r = Reader { b: file, at: 0 };
    if !matches!(r.take(4)?, b"TZF3" | b"TZF4" | b"TZF5" | b"TZF6" | b"TZF7") {
        return Err(BAD);
    }
    let mut settings = (0..r.u32()?)
        .map(|_| Ok((r.str()?, r.u32()?)))
        .collect::<Result<Vec<_>>>()?;
    let mut texts = (0..r.u32()?)
        .map(|_| Ok((r.str()?, r.str()?)))
        .collect::<Result<Vec<_>>>()?;
    let mut tensors = (0..r.u32()?)
        .map(|_| Tensor::read(&mut r))
        .collect::<Result<Vec<_>>>()?;
    let mut pieces = (0..r.u32()?).map(|_| r.str()).collect::<Result<Vec<_>>>()?;
    let rest = &file[r.at..];

    let own = |k: &str| texts.iter().find(|t| t.0 == k).map_or("", |t| &t.1);
    if own("lang.0") == "zh-Hans" && own("lang.1") == "zh-Hant" {
        let mine: BTreeSet<char> = own("lang.0.own").chars().collect();
        let theirs: BTreeSet<char> = own("lang.1.own")
            .chars()
            .filter(|c| !mine.contains(c))
            .collect();
        let setting = |k: &str| settings.iter().find(|s| s.0 == k).map(|s| s.1).ok_or(BAD);
        let keep = setting("shared")? + setting("lang_size")?;
        pieces.truncate(keep);
        for t in &mut tensors {
            if matches!(
                &t.name[..],
                "decoder.embedding.weight"
                    | "joiner.output_linear.weight"
                    | "joiner.output_linear.bias"
            ) {
                t.cut(keep);
            }
            // Chữ chỉ có trong phồn thể vốn bị thư viện loại; giờ không còn danh sách đó thì
            // hạ điểm của chúng xuống đáy.
            if let ("joiner.output_linear.bias", Data::F32(v)) = (&t.name[..], &mut t.data) {
                for (x, p) in v.iter_mut().zip(&pieces) {
                    if p.chars().any(|c| theirs.contains(&c)) {
                        *x = -1e4;
                    }
                }
            }
        }
        settings.iter_mut().for_each(|(k, v)| match &k[..] {
            "n_langs" => *v = 1,
            "vocab" => *v = keep,
            _ => {}
        });
        texts.retain(|t| !t.0.starts_with("lang.1"));
    }

    let mut out = b"TZF8".to_vec();
    number(&mut out, settings.len());
    for (k, v) in &settings {
        text(&mut out, k);
        number(&mut out, *v);
    }
    number(&mut out, texts.len());
    for (k, v) in &texts {
        text(&mut out, k);
        text(&mut out, v);
    }
    number(&mut out, tensors.len());
    for t in &mut tensors {
        t.squeeze();
        t.write(&mut out);
    }
    number(&mut out, pieces.len());
    pieces.iter().for_each(|p| text(&mut out, p));
    out.extend(rest);
    Ok(out)
}
