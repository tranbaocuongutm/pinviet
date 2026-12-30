import AppKit
import SwiftUI

let gridColumns = 5
let pageSize = gridColumns * 2
private let cellWidth: CGFloat = 86
private let pageWidth = cellWidth * CGFloat(gridColumns)

final class PanelModel: ObservableObject {
    @Published var candidates: [Candidate] = []
    @Published var highlighted = 0
    /// Trang đang thấy; phím số chọn trong trang này. nil lúc cuộn chưa dừng ở trang nào.
    @Published var page: Int? = 0
    @Published var tips = Tips(typing: "", structure: "", tips: [])
    /// Lời nhắn thay cho danh sách, ví dụ đang dịch.
    @Published var note = ""
    /// Dòng nhắc nhỏ nằm trên danh sách.
    @Published var caption = ""
    /// Văn phong đang dùng; nil khi không ở câu dịch.
    @Published var style: Style?
    /// Câu đang chấm trong đoạn bôi đen.
    @Published var review: ReviewPage?
    var onStyle: (Style) -> Void = { _ in }
    var onFix: () -> Void = {}
    var onFixAll: () -> Void = {}
    var onUndo: () -> Void = {}
    var onTurn: (Int) -> Void = { _ in }
    /// false: một dòng gợi ý; true: ma trận đầy đủ.
    @Published var expanded = false
    /// Tăng mỗi khi có danh sách mới, để dòng gợi ý cuộn về đầu.
    @Published var revision = 0
    var onPick: (Int) -> Void = { _ in }
    var pages: Int { (candidates.count + pageSize - 1) / pageSize }
}

struct ReviewPage {
    let item: ReviewItem
    let index, total, wrong, times: Int
    /// Khác nil khi vừa sửa xong: các câu đã sửa, để diễn lại và cho hoàn tác.
    var done: [Fixed]?
    /// Chấm lúc đang gõ: Tab để sửa, vì Enter còn dùng để gửi tin.
    var typed = false
    /// Pinyin của câu đang đề nghị.
    var pinyin = ""
}

struct Fixed { let old, new: String; let change: Change; let reason: String }

/// Tô đậm phần khác nhau giữa hai câu.
private func marked(_ text: String, against other: String, _ color: Color, strike: Bool) -> Text {
    let a = Array(text.trimmingCharacters(in: .whitespacesAndNewlines)), b = Array(other)
    var changed = Set<Int>()
    for case let .insert(offset, _, _) in a.difference(from: b) { changed.insert(offset) }
    return a.enumerated().reduce(Text("")) { line, c in
        let piece = Text(String(c.element))
        return line + (changed.contains(c.offset) ? piece.bold().foregroundColor(color).strikethrough(strike) : piece)
    }
}

/// Phóng to cả khung, kể cả chỗ nó chiếm.
private struct Scaled: Layout {
    let by: CGFloat
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let s = subviews[0].sizeThatFits(.unspecified)
        return CGSize(width: s.width * by, height: s.height * by)
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews[0].place(at: b.origin, proposal: .unspecified)
    }
}

extension View {
    @ViewBuilder fileprivate func scaled(_ by: CGFloat) -> some View {
        if by == 1 { self } else { Scaled(by: by) { scaleEffect(by, anchor: .topLeading) } }
    }

    /// Liquid Glass từ macOS 26, máy cũ hơn dùng nền mờ của hệ thống.
    @ViewBuilder func glass(_ radius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if #available(macOS 26, *) {
            glassEffect(.regular, in: shape)
        } else {
            background(.regularMaterial, in: shape)
                .overlay(shape.strokeBorder(.white.opacity(0.25), lineWidth: 0.5))
        }
    }

    /// Cuộn ngang dừng êm ở từng trang.
    @ViewBuilder fileprivate func paged(_ page: Binding<Int?>) -> some View {
        if #available(macOS 14, *) {
            scrollTargetBehavior(.paging).scrollPosition(id: page)
        } else {
            self
        }
    }

    @ViewBuilder fileprivate func pageTargets() -> some View {
        if #available(macOS 14, *) { scrollTargetLayout() } else { self }
    }
}

struct PanelView: View {
    @ObservedObject var model: PanelModel
    @Environment(\.accessibilityReduceMotion) private var still
    @Namespace private var space

    private var glide: Animation? { still ? nil : .spring(response: 0.28, dampingFraction: 0.86) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let page = model.review {
                if let done = page.done { fixed(done, page) } else { review(page) }
            } else if !model.note.isEmpty {
                Text(model.note).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 7).padding(.vertical, 3)
            } else if let c = model.candidates.first, c.kind == "translation" {
                if !model.caption.isEmpty {
                    Text(model.caption).font(.system(size: 11, weight: .semibold)).foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 7)
                }
                translation(c)
                if model.candidates.count > 1 { bar }
            } else if model.expanded { matrix } else { bar }
            if model.candidates.indices.contains(model.highlighted) {
                let c = model.candidates[model.highlighted]
                VStack(alignment: .leading, spacing: 3) {
                    grammar(c)
                    if model.expanded { detail(c) }
                }
                .padding(.horizontal, 7).padding(.bottom, 2)
            }
            if let style = model.style, model.review == nil { styles(style) }
        }
        .padding(8)
        .frame(width: pageWidth + 16)
        .glass(20)
        .scaled(CGFloat(Prefs.number(.size)) / 100)
    }

    private func styles(_ chosen: Style) -> some View {
        HStack(spacing: 2) {
            ForEach(Style.allCases, id: \.self) { s in
                Text(s.title).font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(s == chosen ? .white : .primary.opacity(0.75))
                    .padding(.horizontal, 9).padding(.vertical, 3)
                    .background {
                        if s == chosen {
                            Capsule().fill(Color.accentColor.gradient).matchedGeometryEffect(id: "van-phong", in: space)
                        }
                    }
                    .contentShape(Capsule())
                    .onTapGesture { model.onStyle(s) }
            }
            Spacer(minLength: 0)
            Text("↑ ↓ đổi văn phong").font(.system(size: 10.5)).foregroundStyle(.primary.opacity(0.6)).padding(.trailing, 7)
        }
        .animation(glide, value: chosen)
    }

    /// Chấm một câu: chỗ sai gạch đậm, câu sửa bên dưới, lý do in đậm.
    private func review(_ p: ReviewPage) -> some View {
        let c = p.item.check, fixed = p.item.fixed, soft = Color.primary.opacity(0.7)
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Câu \(p.index + 1)/\(p.total)" + (p.wrong > 0 ? " · \(p.wrong) câu nên sửa" : ""))
                Spacer(minLength: 0)
                if p.total > 1 {
                    Button("‹") { model.onTurn(-1) }.disabled(p.index == 0).accessibilityLabel("Câu trước")
                    Button("›") { model.onTurn(1) }.disabled(p.index + 1 == p.total).accessibilityLabel("Câu sau")
                }
            }
            .buttonStyle(.plain).font(.system(size: 11, weight: .semibold)).foregroundStyle(soft)
            if let fixed {
                marked(c.text, against: fixed, .red, strike: true).font(.system(size: 16))
                Text(c.before).font(.system(size: 11)).foregroundStyle(soft)
                marked(fixed, against: c.text, .green, strike: false).font(.system(size: 21, weight: .medium))
                    .contentShape(Rectangle()).onTapGesture { model.onFix() }
            } else {
                Text(c.text.trimmingCharacters(in: .whitespacesAndNewlines)).font(.system(size: 21, weight: .medium))
            }
            Text(p.pinyin).font(.system(size: 11)).foregroundStyle(soft)
            // Nghĩa đi theo câu đã sửa bằng luật, không theo câu AI.
            if c.wrong || fixed == nil {
                Text(c.gloss).font(.system(size: 11)).foregroundStyle(soft)
            }
            Text(c.wrong ? c.reason : fixed != nil ? "AI gợi ý sửa, bạn nên xem lại" : "Chưa thấy lỗi")
                .font(.system(size: 13, weight: .bold))
            if c.wrong {
                Text(c.body + (p.times > 1 ? " Bạn đã gặp lỗi này \(p.times) lần." : "")).font(.system(size: 12))
            }
            if fixed != nil {
                HStack(spacing: 6) {
                    pill("Sửa câu này", p.typed ? "Tab" : "Enter", main: true) { model.onFix() }
                    if p.wrong > 1 { pill("Sửa hết \(p.wrong) câu", "⇧ Enter", main: false) { model.onFixAll() } }
                    Spacer(minLength: 0)
                    Text((p.total > 1 ? "← → câu khác · " : "") + "Esc đóng").font(.system(size: 10.5)).lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(soft)
                }
                .padding(.top, 2)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 7).padding(.vertical, 2)
    }

    private func pill(_ title: String, _ key: String, main: Bool, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            HStack(spacing: 5) {
                Text(title).font(.system(size: 12, weight: .semibold))
                if !key.isEmpty { Text(key).font(.system(size: 10)).opacity(0.75) }
            }
            .foregroundStyle(main ? .white : .primary)
            .padding(.horizontal, 11).padding(.vertical, 5)
            .background { Capsule().fill(main ? AnyShapeStyle(Color.accentColor.gradient) : AnyShapeStyle(.primary.opacity(0.1))) }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .lineLimit(1).fixedSize()
    }

    /// Vừa sửa xong: diễn lại chữ nào đi đâu, rồi ghi từng việc và lý do.
    private func fixed(_ list: [Fixed], _ p: ReviewPage) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.seal.fill").foregroundStyle(.green)
                Text(list.count > 1 ? "Đã sửa \(list.count) câu" : "Đã sửa")
                Spacer(minLength: 0)
                if p.wrong > 0 { Text("Còn \(p.wrong) câu").foregroundStyle(.primary.opacity(0.7)) }
            }
            .font(.system(size: 12, weight: .bold))
            ForEach(Array(list.prefix(4).enumerated()), id: \.offset) { _, f in
                FixView(old: f.old, new: f.new, change: f.change, size: list.count > 1 ? 17 : 21)
                if !f.reason.isEmpty { Text(f.reason).font(.system(size: 12)).foregroundStyle(.primary.opacity(0.75)) }
            }
            if list.count > 4 { Text("và \(list.count - 4) câu nữa").font(.system(size: 11)) }
            HStack(spacing: 6) {
                if p.wrong > 0 { pill("Câu kế", "Enter", main: true) { model.onFix() } }
                pill("Hoàn tác", "", main: false) { model.onUndo() }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 7).padding(.vertical, 2)
    }

    /// Câu dịch: hiện trọn câu, xuống dòng khi dài.
    private func translation(_ c: Candidate) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(c.text).font(.system(size: 21, weight: .medium))
            Text(c.pinyin).font(.system(size: 11)).foregroundStyle(.primary.opacity(0.7))
            Text(c.gloss).font(.system(size: 11)).foregroundStyle(.primary.opacity(0.7))
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 7).padding(.top, 2)
        .contentShape(Rectangle())
        .onTapGesture { model.onPick(0) }
    }

    /// Dòng 1: gợi ý và từ đoán tiếp, mỗi ô rộng vừa chữ, cuộn ngang.
    private var bar: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    ForEach(Array(model.candidates.enumerated()), id: \.offset) { i, c in
                        if i > 0 || c.kind != "translation" { chip(i, c).id(i) }
                    }
                }
                .animation(glide, value: model.highlighted)
            }
            .onChange(of: model.highlighted) { i in withAnimation(glide) { reader.scrollTo(i) } }
            .onChange(of: model.revision) { _ in reader.scrollTo(0, anchor: .leading) }
        }
        .frame(width: pageWidth)
        .fixedSize(horizontal: false, vertical: true)
        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
    }

    private func chip(_ i: Int, _ c: Candidate) -> some View {
        let on = i == model.highlighted
        let soft: Color = on ? .white.opacity(0.85) : .secondary
        // Ô đoán tiếp chỉ ghi phần thêm vào, đỡ lặp lại cả câu.
        let base = c.kind == "extension" ? model.candidates[0].text : ""
        let more = !base.isEmpty && c.text.hasPrefix(base)
        return VStack(spacing: 1) {
            if c.kind == "translation" { Text("Cách viết khác (AI)").font(.system(size: 10)).foregroundStyle(soft) }
            HStack(alignment: .firstTextBaseline, spacing: 1) {
                if i < 9, !["prediction", "lookup"].contains(c.kind) {
                    Text("\(i + 1)").font(.system(size: 9, design: .rounded)).foregroundStyle(soft).padding(.trailing, 3)
                }
                if more { Text("…").foregroundStyle(soft) }
                Text(more ? String(c.text.dropFirst(base.count)) : c.text)
            }
            .font(.system(size: c.kind == "translation" ? 15 : 19))
            Text(c.pinyin).font(.system(size: 10)).foregroundStyle(soft)
            Text(c.gloss).font(.system(size: 10.5)).truncationMode(.tail)
        }
        .lineLimit(1)
        .foregroundStyle(on ? .white : .primary)
        .padding(.horizontal, 9).padding(.vertical, 4)
        .frame(minWidth: 58)
        .frame(maxWidth: c.kind == "translation" ? 420 : i == 0 ? 260 : 130)
        .fixedSize()
        .background {
            if on {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.accentColor.gradient)
                    .matchedGeometryEffect(id: "chon", in: space)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { model.onPick(i) }
    }

    /// Dòng 2: ngữ pháp in đậm. Lỗi trước, rồi cấu trúc đang dùng, không có thì trật tự từ.
    private func grammar(_ c: Candidate) -> some View {
        let tip = model.tips.tips.first, fix = tip?.kind == "fix"
        let title = tip.map { (fix ? "Nên sửa: " : "") + $0.title } ?? model.tips.structure
        return VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title.isEmpty ? c.gloss : title).fontWeight(.bold)
                    .foregroundStyle(fix ? Color.orange : .primary)
                    .layoutPriority(1)
                if let tip { Text(tip.example).foregroundStyle(.primary.opacity(0.75)) }
            }
            if let tip, !tip.pinyin.isEmpty { Text(tip.pinyin).font(.system(size: 11)).foregroundStyle(.primary.opacity(0.7)) }
        }
        .font(.system(size: 12))
        .lineLimit(1)
    }

    private var matrix: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 0) {
                    ForEach(0..<model.pages, id: \.self) { page($0).id($0) }
                }
                .pageTargets()
                .animation(glide, value: model.highlighted)
            }
            .paged($model.page)
            .onChange(of: model.highlighted) { i in
                withAnimation(glide) {
                    model.page = i / pageSize
                    if #unavailable(macOS 14) { reader.scrollTo(i / pageSize, anchor: .leading) }
                }
            }
        }
        .frame(width: pageWidth)
        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
    }

    private func page(_ p: Int) -> some View {
        let from = p * pageSize, to = min(from + pageSize, model.candidates.count)
        return VStack(spacing: 2) {
            ForEach(Array(stride(from: from, to: to, by: gridColumns)), id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(row..<min(row + gridColumns, to), id: \.self) { cell($0, model.candidates[$0]) }
                }
            }
        }
        .frame(width: pageWidth, alignment: .leading)
    }

    private func cell(_ i: Int, _ c: Candidate) -> some View {
        let on = i == model.highlighted
        let soft: Color = on ? .white.opacity(0.85) : .secondary
        return VStack(spacing: 1) {
            Text(c.text).font(.system(size: 19)).minimumScaleFactor(0.5).padding(.horizontal, 8)
            Text(c.pinyin).font(.system(size: 10)).foregroundStyle(soft)
            Text(c.gloss).font(.system(size: 10.5))
        }
        .lineLimit(1)
        .foregroundStyle(on ? .white : .primary)
        .padding(.horizontal, 5).padding(.vertical, 4)
        .frame(width: cellWidth)
        .overlay(alignment: .topLeading) {
            if i % pageSize < 9, c.kind != "prediction" {
                Text("\(i % pageSize + 1)").font(.system(size: 9, design: .rounded))
                    .foregroundStyle(soft).padding(.leading, 7).padding(.top, 5)
            }
        }
        .background {
            if on {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.accentColor.gradient)
                    .matchedGeometryEffect(id: "chon", in: space)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { model.onPick(i) }
    }

    private func detail(_ c: Candidate) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                // Pinyin dài bị cắt trong ô thì ghi đủ ở đây.
                let parts = [c.pinyin.count > 12 ? c.pinyin : "", c.gloss, c.hanviet.isEmpty ? "" : "Hán Việt: \(c.hanviet)", model.tips.typing]
                Text(parts.filter { !$0.isEmpty }.joined(separator: " · "))
                Spacer(minLength: 0)
                if model.pages > 1 { dots }
            }
            if let tip = model.tips.tips.first { Text(tip.body).foregroundStyle(.primary.opacity(0.75)) }
        }
        .font(.system(size: 11))
        .fixedSize(horizontal: false, vertical: true)
    }

    private var dots: some View {
        HStack(spacing: 4) {
            ForEach(0..<model.pages, id: \.self) { p in
                Circle().fill(.primary.opacity(p == model.page ? 0.75 : 0.3)).frame(width: 5, height: 5)
            }
        }
        .animation(glide, value: model.page)
        .accessibilityHidden(true)
    }
}

/// Nhận cú bấm đầu tiên dù ứng dụng khác đang ở trước.
private final class ClickableView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Cửa sổ nổi không giành con trỏ của ứng dụng đang gõ.
class FloatingPanel: NSPanel {
    private var caret = NSRect.zero

    init(_ view: some View) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        level = .popUpMenu
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        contentView = ClickableView(rootView: view)
    }

    func show(near caret: NSRect) {
        self.caret = caret
        place()
        // Nội dung mới có thể dàn xong ở vòng sau; đặt lại để khung luôn nở lên trên.
        DispatchQueue.main.async { [weak self] in self?.place() }
        guard !isVisible else { return }
        alphaValue = 0
        orderFrontRegardless()
        NSAnimationContext.runAnimationGroup {
            $0.duration = 0.12
            animator().alphaValue = 1
        }
    }

    /// Tính lại cỡ khung theo nội dung, giữ nguyên chỗ con trỏ.
    func place() {
        guard let view = contentView else { return }
        view.layoutSubtreeIfNeeded()
        let size = view.fittingSize
        let screen = NSScreen.screens.first { $0.frame.contains(caret.origin) } ?? NSScreen.main
        let area = screen?.visibleFrame ?? .zero
        // Nằm ngay trên con trỏ; sát mép trên màn hình thì chuyển xuống dưới.
        var y = caret.maxY + 6
        if y + size.height > area.maxY { y = caret.minY - size.height - 6 }
        let x = max(area.minX, min(caret.minX, area.maxX - size.width))
        setFrame(NSRect(origin: NSPoint(x: x, y: y), size: size), display: true)
    }
}

final class CandidatePanel: FloatingPanel {
    let model: PanelModel

    init() {
        let model = PanelModel()
        self.model = model
        super.init(PanelView(model: model))
    }
}

final class BadgeModel: ObservableObject {
    @Published var mode = Mode.pinyin
    var onPick: (Mode) -> Void = { _ in }
}

struct BadgeView: View {
    @ObservedObject var model: BadgeModel
    @Environment(\.accessibilityReduceMotion) private var still
    @Namespace private var space

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Mode.allCases, id: \.self) { m in
                Button { model.onPick(m) } label: { tag(m.short, m == model.mode) }.buttonStyle(.plain).accessibilityLabel(m.title)
            }
        }
        .padding(3)
        .glass(14)
        .fixedSize()
        .animation(still ? nil : .spring(response: 0.3, dampingFraction: 0.8), value: model.mode)
    }

    private func tag(_ text: String, _ on: Bool) -> some View {
        Text(text).font(.system(size: 12, weight: .semibold, design: .rounded))
            .foregroundStyle(on ? .white : .secondary)
            .padding(.horizontal, 10).frame(height: 24)
            .contentShape(Capsule())
            .background {
                if on { Capsule().fill(Color.accentColor.gradient).matchedGeometryEffect(id: "chon", in: space) }
            }
    }
}

/// Nhãn ba kiểu gõ tại con trỏ, hiện chốc lát khi đổi kiểu; bấm vào để chọn.
final class ModeBadge: FloatingPanel {
    private let model: BadgeModel
    private var hide: DispatchWorkItem?
    static let shown = 1.8

    init() {
        let model = BadgeModel()
        self.model = model
        super.init(BadgeView(model: model))
    }

    func show(_ mode: Mode, near caret: NSRect, onPick: @escaping (Mode) -> Void) {
        model.onPick = onPick
        // Ứng dụng không báo vị trí con trỏ thì thôi, khỏi hiện nhãn ở góc màn hình.
        guard caret != .zero else { return }
        // Nhãn còn giữ kiểu cũ; hiện rồi mới trượt sang kiểu mới.
        show(near: caret)
        DispatchQueue.main.async { [model] in model.mode = mode }
        hide?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.orderOut(nil) }
        hide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.shown, execute: work)
    }
}
