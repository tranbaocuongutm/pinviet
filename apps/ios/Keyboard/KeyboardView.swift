import SwiftUI
import UIKit

enum Key { case char(String), delete, space, enter }

struct Shown {
    var preedit = ""
    var candidates: [Candidate] = []
    var tips = Tips(typing: "", structure: "", tips: [])
}

final class KeyboardModel: ObservableObject {
    /// Gộp một biến để mỗi phím chỉ vẽ lại một lần.
    @Published var shown = Shown()
    @Published var needsGlobe = true
    var press: (Key) -> Void = { _ in }
    var pick: (Int) -> Void = { _ in }
    var switchKeyboard: () -> Void = {}
}

struct KeyboardView: View {
    @ObservedObject var model: KeyboardModel
    @State private var symbols = false

    private var rows: [[String]] {
        (symbols ? ["1234567890", ",.?!:;\"'", "()-+=%@"] : ["qwertyuiop", "asdfghjkl", "zxcvbnm"])
            .map { $0.map(String.init) }
    }

    var body: some View {
        VStack(spacing: 7) {
            if !model.shown.preedit.isEmpty { hint.frame(height: 30) }
            if model.shown.preedit.isEmpty && model.shown.candidates.isEmpty {
                Text("Gõ pinyin không dấu, ví dụ nihao. Gõ tắt nh cũng được.")
                    .font(.system(size: 14)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                grid.frame(maxHeight: .infinity)
            }
            ForEach(0..<3, id: \.self) { r in
                HStack(spacing: 5) {
                    ForEach(rows[r], id: \.self) { k in key(k) { model.press(.char(k)) } }
                    if r == 2 { special("Xoá", icon: "delete.left", width: 54) { model.press(.delete) } }
                }
                .padding(.horizontal, r == 1 ? 18 : 0)
            }
            HStack(spacing: 5) {
                special(symbols ? "abc" : "123", width: 50) { symbols.toggle() }
                if model.needsGlobe { special("Đổi bàn phím", icon: "globe", width: 44) { model.switchKeyboard() } }
                key(model.shown.preedit.isEmpty ? "dấu cách" : "chọn ô đầu", size: 15) { model.press(.space) }
                special("Enter", icon: "return", width: 64) { model.press(.enter) }
            }
        }
        .padding(.horizontal, 4).padding(.vertical, 4)
    }

    @ViewBuilder private var hint: some View {
        let tip = model.shown.tips.tips.first
        VStack(alignment: .leading, spacing: 0) {
            if let tip {
                Text((tip.kind == "fix" ? "Nên sửa: " : "") + tip.title).bold()
                    .foregroundStyle(tip.kind == "fix" ? Color.orange : Color.accentColor)
                Text(tip.example + (tip.pinyin.isEmpty ? "" : " · " + tip.pinyin)).foregroundStyle(.secondary)
            } else if let c = model.shown.candidates.first, !model.shown.preedit.isEmpty {
                Text(c.hanviet.isEmpty ? c.gloss : "Hán Việt: \(c.hanviet)")
                Text(model.shown.tips.typing).foregroundStyle(.secondary)
            }
        }
        .font(.system(size: 12)).lineLimit(1).minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 8)
    }

    private var grid: some View {
        ScrollView {
            Flow(spacing: 4, columns: 4) {
                ForEach(Array(model.shown.candidates.enumerated()), id: \.offset) { i, c in
                    Button { model.pick(i) } label: {
                        VStack(spacing: 0) {
                            Text(c.text).font(.system(size: 21)).minimumScaleFactor(0.6)
                            Text(c.pinyin).font(.system(size: 11)).foregroundStyle(.secondary)
                            Text(c.gloss).font(.system(size: 11))
                        }
                        .lineLimit(1).padding(.horizontal, 3)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color(.systemBackground).opacity(0.8), in: RoundedRectangle(cornerRadius: 7))
                    }
                    .buttonStyle(.plain)
                    .layoutValue(key: Span.self, value: c.text.count > 6 ? 4 : c.text.count > 3 ? 2 : 1)
                }
            }
        }
        .modifier(SharpEdges())
        .id(model.shown.preedit) // gõ thêm thì quay về hàng đầu
    }

    private func key(_ label: String, size: CGFloat = 21, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).font(.system(size: size)).frame(maxWidth: .infinity).frame(height: 40)
                .background(Color(.systemBackground).opacity(0.9), in: RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
    }

    private func special(_ label: String, icon: String? = nil, width: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group { if let icon { Image(systemName: icon) } else { Text(label) } }
                .font(.system(size: 16)).frame(width: width, height: 40)
                .background(Color(.systemGray3), in: RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain).accessibilityLabel(label)
    }
}

/// iOS 26 làm mờ mép trên vùng cuộn, che mất chữ của hàng đầu.
private struct SharpEdges: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, *) { content.scrollEdgeEffectHidden() } else { content }
    }
}

private struct Span: LayoutValueKey { static let defaultValue = 1 }

/// Lưới đều cột, từ dài chiếm nhiều cột.
private struct Flow: Layout {
    let spacing: CGFloat
    let columns: Int
    private let height: CGFloat = 58

    private func place(_ subviews: Subviews, _ width: CGFloat) -> (frames: [CGRect], height: CGFloat) {
        let unit = (width - spacing * CGFloat(columns - 1)) / CGFloat(columns)
        var col = 0, row = 0
        let frames = subviews.map { v -> CGRect in
            let span = v[Span.self]
            if col + span > columns { col = 0; row += 1 }
            defer { col += span }
            return CGRect(x: CGFloat(col) * (unit + spacing), y: CGFloat(row) * (height + spacing),
                          width: unit * CGFloat(span) + spacing * CGFloat(span - 1), height: height)
        }
        return (frames, frames.last?.maxY ?? 0)
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 320
        return CGSize(width: width, height: place(subviews, width).height)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (v, f) in zip(subviews, place(subviews, bounds.width).frames) {
            v.place(at: CGPoint(x: bounds.minX + f.minX, y: bounds.minY + f.minY), proposal: ProposedViewSize(f.size))
        }
    }
}
