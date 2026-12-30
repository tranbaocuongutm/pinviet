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

/// Nhấc chữ bay vòng cung lên trên các chữ khác khi đổi chỗ.
private struct Hop: GeometryEffect {
    var progress: CGFloat
    let height: CGFloat
    var animatableData: CGFloat { get { progress } set { progress = newValue } }
    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: 0, y: -height * sin(min(max(progress, 0), 1) * .pi)))
    }
}

/// Diễn lại việc sửa. Chữ sai sáng đỏ, rồi: chữ hoán vị bay vòng cung về chỗ mới; chữ bị thay
/// cuộn lên nhường chỗ cho chữ mới và ở lại phía trên, gạch đỏ; chữ bị bỏ tan đi; chữ thêm
/// được điền vào từng chữ một. Dưới mỗi chữ có pinyin.
struct FixView: View {
    let old, new: String
    let change: Change
    var size: CGFloat = 21
    @State private var step = 0
    @Environment(\.accessibilityReduceMotion) private var still

    private struct Glyph: Identifiable {
        let id: Int
        let text, pinyin: String
        /// Thứ tự điền vào, tính bằng giây.
        var delay = 0.0
        /// Chữ cũ mà chữ này thay chỗ.
        var instead: String?
        var hot = false, fresh = false, moved = false
    }
    private var motion: Int { still ? 0 : Prefs.number(.motion) }

    /// Chữ giữ nguyên số hiệu qua hai câu, nên SwiftUI tự đưa nó từ chỗ cũ sang chỗ mới.
    /// Chữ thay thế mang số hiệu của chữ nó thay, nên đứng đúng chỗ đó.
    private var glyphs: [Glyph] {
        let from = change.from, over = change.replaced, kept = stays(from)
        let a = old.unicodeScalars.map { String($0) }, py = change.pinyin
        let read = { (list: [String], i: Int) in list.indices.contains(i) ? list[i] : "" }
        var added = 0.0
        if step < 2 {
            return a.enumerated().map { i, c in
                Glyph(id: i, text: c, pinyin: read(py.old, i), hot: step == 1 && !kept.contains(i), moved: from.contains(i) && !kept.contains(i))
            }
        }
        return new.unicodeScalars.enumerated().map { j, c in
            let i = from.indices.contains(j) ? from[j] : -1, o = over.indices.contains(j) ? over[j] : -1
            if i >= 0 { return Glyph(id: i, text: String(c), pinyin: read(py.new, j), fresh: !kept.contains(i), moved: !kept.contains(i)) }
            if o < 0 { added += 0.22 }
            return Glyph(id: o >= 0 ? o : 100_000 + j, text: String(c), pinyin: read(py.new, j), delay: added, instead: a.indices.contains(o) ? a[o] : nil, fresh: true)
        }
    }

    /// Có chữ hoán vị hoặc bị thay.
    private var lively: Bool {
        change.replaced.contains { $0 >= 0 } || stays(change.from).count < change.from.filter { $0 >= 0 }.count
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
                ForEach(glyphs) { glyph($0) }
            }
            // Chừa chỗ cho chữ bay qua và chữ cũ bị gạch.
            .padding(.top, lively ? size * 0.6 : 0)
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

    private func glyph(_ g: Glyph) -> some View {
        VStack(spacing: 0) {
            han(g)
            Text(g.pinyin.isEmpty ? " " : g.pinyin).font(.system(size: max(10, size * 0.46))).fixedSize()
                .foregroundStyle(g.hot ? Color.red : g.fresh ? Color.green : .primary.opacity(0.7))
        }
        .padding(.horizontal, 1.5)
        .background { RoundedRectangle(cornerRadius: 6).fill((g.hot ? Color.red : .green).opacity(g.hot || g.fresh ? 0.16 : 0)) }
        .overlay(alignment: .top) {
            if let o = g.instead {
                Text(o).font(.system(size: size * 0.55, weight: .bold)).strikethrough().foregroundStyle(.red).fixedSize()
                    .offset(y: -size * 0.68)
                    .transition(motion == 0 ? .identity : .opacity)
            }
        }
        .scaleEffect(g.hot && motion == 2 ? 1.12 : 1)
        .modifier(Hop(progress: g.moved && step >= 2 ? 1 : 0, height: motion == 0 ? 0 : size * (motion == 2 ? 1.1 : 0.6)))
        .zIndex(g.moved || g.fresh ? 1 : 0)
        .transition(motion == 0 ? .identity : .asymmetric(
            insertion: .scale(scale: 0.2).combined(with: .offset(y: -size)).combined(with: .opacity)
                .animation(.spring(response: 0.45, dampingFraction: 0.65).delay(g.delay)),
            removal: .scale(scale: 0.2).combined(with: .offset(y: size * 0.8)).combined(with: .opacity)))
    }

    private func han(_ g: Glyph) -> some View {
        ZStack {
            // Đổi chữ tại chỗ: chữ cũ cuộn lên, chữ mới cuộn vào từ dưới.
            Text(g.text).font(.system(size: size, weight: g.hot || g.fresh ? .bold : .medium))
                .foregroundStyle(g.hot ? Color.red : g.fresh ? Color.green : .primary)
                .id(g.text)
                .transition(motion == 0 ? .identity : .asymmetric(
                    insertion: .offset(y: size * 0.9).combined(with: .opacity), removal: .offset(y: -size * 0.9).combined(with: .opacity)))
        }
    }

    private func play() async {
        guard motion > 0 else { step = 3; return }
        let spring = motion == 2 ? Animation.spring(response: 0.62, dampingFraction: 0.74) : .easeInOut(duration: 0.28)
        let beat: UInt64 = motion == 2 ? 1 : 2 // nhẹ thì các nhịp ngắn hơn
        step = 0
        for (next, wait) in [(1, 60), (2, 520), (3, 560)] {
            try? await Task.sleep(nanoseconds: UInt64(wait) * 1_000_000 / beat)
            guard !Task.isCancelled else { return }
            withAnimation(next == 1 ? .easeOut(duration: 0.16) : spring) { step = next }
        }
    }
}
