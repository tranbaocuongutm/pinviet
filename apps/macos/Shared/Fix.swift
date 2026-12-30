import SwiftUI

/// Xếp chữ từ trái sang phải, hết chỗ thì xuống dòng.
struct Flow: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        place(subviews, proposal.width ?? .infinity).size
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (v, p) in zip(subviews, place(subviews, b.width).at) {
            v.place(at: CGPoint(x: b.minX + p.x, y: b.minY + p.y), proposal: .unspecified)
        }
    }
    private func place(_ views: Subviews, _ width: CGFloat) -> (at: [CGPoint], size: CGSize) {
        var at: [CGPoint] = [], x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for v in views {
            let s = v.sizeThatFits(.unspecified)
            if x > 0, x + s.width > width + 0.5 { x = 0; y += line; line = 0 }
            at.append(CGPoint(x: x, y: y))
            x += s.width
            line = max(line, s.height)
            widest = max(widest, x)
        }
        return (at, CGSize(width: widest, height: y + line))
    }
}

/// Diễn lại việc sửa: chữ sai sáng lên, chữ bị bỏ tan đi, chữ đổi chỗ chạy về nhà mới,
/// chữ thêm nảy vào. Xong thì liệt kê từng việc.
struct FixView: View {
    let old, new: String
    let change: Change
    var size: CGFloat = 21
    @State private var step = 0
    @Environment(\.accessibilityReduceMotion) private var still

    private struct Glyph: Identifiable { let id: Int; let text: String; let hot, fresh: Bool }
    private var motion: Int { still ? 0 : Prefs.number(.motion) }

    /// Chữ giữ nguyên số hiệu qua hai câu, nên SwiftUI tự đưa nó từ chỗ cũ sang chỗ mới.
    private var glyphs: [Glyph] {
        let from = change.from
        let kept = stays(from)
        if step < 2 {
            return old.unicodeScalars.enumerated().map { i, c in
                Glyph(id: i, text: String(c), hot: step == 1 && !kept.contains(i), fresh: false)
            }
        }
        return new.unicodeScalars.enumerated().map { j, c in
            let i = from.indices.contains(j) ? from[j] : -1
            return Glyph(id: i < 0 ? 100_000 + j : i, text: String(c), hot: false, fresh: i < 0 || !kept.contains(i))
        }
    }

    /// Các chữ đứng yên: dãy tăng dài nhất của `from`.
    private func stays(_ from: [Int]) -> Set<Int> {
        var best = Array(repeating: 1, count: from.count), prev = Array(repeating: -1, count: from.count)
        for j in from.indices where from[j] >= 0 {
            for k in 0..<j where from[k] >= 0 && from[k] < from[j] && best[k] + 1 > best[j] { best[j] = best[k] + 1; prev[j] = k }
        }
        var at = from.indices.filter { from[$0] >= 0 }.max { best[$0] < best[$1] } ?? -1, out = Set<Int>()
        while at >= 0 { out.insert(from[at]); at = prev[at] }
        return out
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Flow {
                ForEach(glyphs) { g in
                    Text(g.text).font(.system(size: size, weight: g.hot || g.fresh ? .bold : .medium))
                        .foregroundStyle(g.hot ? Color.red : g.fresh ? Color.green : .primary)
                        .background {
                            RoundedRectangle(cornerRadius: 6).fill((g.hot ? Color.red : .green).opacity(g.hot || g.fresh ? 0.16 : 0))
                        }
                        .scaleEffect(g.hot && motion == 2 ? 1.12 : 1)
                        .zIndex(g.fresh ? 1 : 0)
                        .transition(motion == 0 ? .identity : .scale(scale: 0.2).combined(with: .opacity))
                }
            }
            .accessibilityElement().accessibilityLabel(new)
            ForEach(Array(change.notes.enumerated()), id: \.offset) { i, note in
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    Text(note).fontWeight(.semibold)
                }
                .font(.system(size: 12.5))
                .opacity(step == 3 ? 1 : 0)
                .offset(x: step == 3 || motion == 0 ? 0 : -10)
                .animation(motion == 0 ? nil : .easeOut(duration: 0.22).delay(Double(i) * 0.09), value: step)
            }
        }
        .task(id: old + new) { await play() }
    }

    private func play() async {
        guard motion > 0 else { step = 3; return }
        let spring = motion == 2 ? Animation.spring(response: 0.5, dampingFraction: 0.62) : .easeInOut(duration: 0.28)
        let beat: UInt64 = motion == 2 ? 1 : 2 // nhẹ thì các nhịp ngắn hơn
        step = 0
        for (next, wait) in [(1, 60), (2, 380), (3, 420)] {
            try? await Task.sleep(nanoseconds: UInt64(wait) * 1_000_000 / beat)
            guard !Task.isCancelled else { return }
            withAnimation(next == 1 ? .easeOut(duration: 0.16) : spring) { step = next }
        }
    }
}
