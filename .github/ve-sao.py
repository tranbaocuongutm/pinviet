#!/usr/bin/env python3
"""Vẽ biểu đồ sao từ các mốc thời gian (mỗi dòng một mốc, đọc từ stdin): ra sao.svg và sao.json."""
import json, math, sys
from datetime import datetime, timezone
from pathlib import Path

out = Path(sys.argv[1] if len(sys.argv) > 1 else ".")
now = datetime.now(timezone.utc).timestamp()
times = sorted(datetime.fromisoformat(x.strip().replace("Z", "+00:00")).timestamp() for x in sys.stdin if x.strip())
n = len(times)
W, H, L, R, T, B = 800, 280, 56, 28, 64, 40  # khung và lề

# Trần của trục: số tròn gần nhất phía trên.
step = next(k * 10**e for e in range(9) for k in (1, 2, 5) if k * 10**e * 4 >= max(n, 4))
top = step * math.ceil(max(n, 4) / step)
start = min(times[0] if n else now, now - 86400)
x = lambda t: round(L + (t - start) / (now - start) * (W - L - R), 1)
y = lambda v: round(H - B - v / top * (H - T - B), 1)
day = lambda t: datetime.fromtimestamp(t, timezone.utc).strftime("%d/%m/%Y")

grid = "".join(
    f'<path class="l" d="M{L} {y(v)}H{W - R}"/><text class="m" x="{L - 10}" y="{y(v) + 4}" text-anchor="end">{v}</text>'
    for v in range(0, top + 1, step)
)
if n:
    keep = [i for i in range(n) if i % max(1, n // 300) == 0 or i == n - 1]  # đủ mịn mà tệp vẫn nhẹ
    line = f"M{x(start)} {y(0)}" + "".join(f"L{x(times[i])} {y(i + 1)}" for i in keep) + f"L{x(now)} {y(n)}"
    body = f'<path class="f" d="{line}V{y(0)}H{x(start)}Z"/><path class="c" d="{line}"/><circle class="d" cx="{x(now)}" cy="{y(n)}" r="5"/>'
else:
    body = f'<text class="t" x="{(L + W - R) / 2}" y="{T + (H - T - B) * 3 / 8 + 5}" text-anchor="middle">Chưa có sao nào. Bạn mở hàng nhé?</text>'

(out / "sao.svg").write_text(f"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W} {H}" role="img" aria-label="PinViet có {n} sao trên GitHub">
<style>text{{font:13px system-ui,sans-serif;fill:#57606a}}.h{{font-size:20px;font-weight:700;fill:#1f2328}}.t{{font-size:16px}}.l{{stroke:#d0d7de}}.c{{fill:none;stroke:#12936A;stroke-width:3;stroke-linejoin:round}}.f{{fill:#12936A;opacity:.14}}.d{{fill:#FFC83D;stroke:#12936A;stroke-width:2}}@media(prefers-color-scheme:dark){{text{{fill:#9198a1}}.h{{fill:#f0f6fc}}.l{{stroke:#3d444d}}.c{{stroke:#3ecf9b}}.f{{fill:#3ecf9b}}}}</style>
<text class="h" x="{L}" y="32">★ {n} sao</text>{grid}{body}
<text x="{L}" y="{H - 14}">{day(start)}</text><text x="{W - R}" y="{H - 14}" text-anchor="end">{day(now)}</text>
</svg>
""", encoding="utf-8")
(out / "sao.json").write_text(json.dumps({"stars": n}) + "\n")
