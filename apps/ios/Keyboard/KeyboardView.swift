import SwiftUI
import UIKit

enum Key { case char(String), delete, space, enter }
enum Action { case lang, fix, translate, undo, prefs, sound, forget }
enum Lang { case chinese, vietnamese }
enum Panel { case keys, matrix, settings }

struct Shown: Equatable {
    var preedit = ""
    var candidates: [Candidate] = []
    var tips = Tips(typing: "", structure: "", tips: [])
}
/// Câu vừa được sửa hoặc dịch, để diễn lại và hoàn tác.
struct Done { let old, new: String; let change: Change; let why: String }

struct Enter: Equatable { let name, icon: String }

final class KeyboardModel: ObservableObject {
    /// `@Published` báo vẽ lại cả khi giá trị không đổi. iOS báo "chữ đổi" dồn dập, nên chỉ gán
    /// khi khác thật.
    func set<T: Equatable>(_ key: ReferenceWritableKeyPath<KeyboardModel, T>, _ value: T) {
        if self[keyPath: key] != value { self[keyPath: key] = value }
    }

    /// Gộp một biến để mỗi phím chỉ vẽ lại một lần.
    @Published var shown = Shown()
    @Published var lang = Lang.chinese
    /// 0 thường, 1 hoa một chữ, 2 khoá hoa.
    @Published var shift = 0
    @Published var panel = Panel.keys
    @Published var fix: Check?
    @Published var done: Done?
    @Published var note = ""
    @Published var canTranslate = false
    @Published var busy = false
    @Published var needsGlobe = true
    @Published var numeric = false
    @Published var direct = false
    @Published var compact = false
    @Published var enter = Enter(name: "Xuống dòng", icon: "return")
    var press: (Key) -> Void = { _ in }
    var pick: (Int) -> Void = { _ in }
    var alternate: (String) -> Void = { _ in }
    var move: (Int) -> Void = { _ in }
    var act: (Action) -> Void = { _ in }
    var globe: (UIButton) -> Void = { _ in }
}

/// Kích thước chung. Bàn phím giữ nguyên một chiều cao: đổi giữa chừng thì ứng dụng không kịp
/// cuộn, ô nhập bị che.
enum Metric {
    static func row(_ compact: Bool) -> CGFloat { ((compact ? 38 : 53) * CGFloat(Prefs.number(.height)) / 100).rounded() }
    static func strip(_ compact: Bool) -> CGFloat { compact ? 54 : 62 }
    static let bar: CGFloat = 34
    static func height(_ compact: Bool) -> CGFloat { bar + strip(compact) + row(compact) * 4 + 8 }
}

private extension Color {
    static func pair(_ light: UIColor, _ dark: UIColor) -> Color { Color(UIColor { $0.userInterfaceStyle == .dark ? dark : light }) }
    static let cap = pair(.white, UIColor(white: 1, alpha: 0.28))
    static let side = pair(UIColor(red: 0.67, green: 0.70, blue: 0.74, alpha: 0.75), UIColor(white: 1, alpha: 0.13))
    static let brand = pair(UIColor(red: 0.05, green: 0.48, blue: 0.35, alpha: 1), UIColor(red: 0.30, green: 0.80, blue: 0.62, alpha: 1))
}

struct KeyboardView: View {
    @ObservedObject var model: KeyboardModel
    /// 0 chữ cái, 1 số, 2 ký hiệu.
    @State private var page = 0
    @State private var lastShift = Date.distantPast
    private var row: CGFloat { Metric.row(model.compact) }

    private static let pages = [["qwertyuiop", "asdfghjkl", "zxcvbnm"], ["1234567890", "-/:;()$&@\"", ".,?!'"], ["[]{}#%^*+=", "_\\|~<>€£¥·", ".,?!'"]]
        .map { $0.map { $0.map(String.init) } }

    var body: some View {
        VStack(spacing: 0) {
            if let d = model.done {
                finished(d).frame(height: Metric.bar + Metric.strip(model.compact))
            } else {
                bar.frame(height: Metric.bar)
                strip.frame(height: Metric.strip(model.compact))
            }
            Group {
                switch model.panel {
                case .settings: Settings(model: model)
                case .matrix: matrix
                case .keys: if model.numeric { pad } else { letters }
                }
            }
            .frame(height: row * 4)
        }
        .padding(.horizontal, 3).padding(.bottom, 4).padding(.top, 4)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    // MARK: Hàng trên cùng: mẹo khi đang gõ, các nút khi rảnh tay

    @ViewBuilder private var bar: some View {
        if model.lang == .chinese, !model.shown.preedit.isEmpty {
            hint
        } else {
            HStack(spacing: 8) {
                if let f = model.fix {
                    chip("Sửa câu", "wand.and.stars", .orange) { model.act(.fix) }
                    Text(f.reason).font(.system(size: 12)).lineLimit(1).minimumScaleFactor(0.7)
                } else if model.canTranslate {
                    chip(model.busy ? "Đang dịch" : "Dịch sang Trung", "character.bubble", .brand) { model.act(.translate) }.disabled(model.busy)
                }
                if !model.note.isEmpty { Text(model.note).font(.system(size: 12)).lineLimit(1) }
                Spacer(minLength: 0)
                Button { withAnimation(.snappy) { model.panel = model.panel == .settings ? .keys : .settings } } label: {
                    Image(systemName: model.panel == .settings ? "keyboard" : "gearshape").font(.system(size: 17)).frame(width: 40, height: Metric.bar)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel(model.panel == .settings ? "Về bàn phím" : "Cài đặt")
            }
            .padding(.leading, 6)
        }
    }

    private func chip(_ title: String, _ icon: String, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.system(size: 13, weight: .semibold)).foregroundStyle(color)
                .padding(.horizontal, 11).frame(height: 28).background(color.opacity(0.16), in: Capsule())
        }
        .buttonStyle(.plain).fixedSize()
    }

    private var hint: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let tip = model.shown.tips.tips.first {
                Text((tip.kind == "fix" ? "Nên sửa: " : "") + tip.title).bold().foregroundStyle(tip.kind == "fix" ? Color.orange : .brand)
                Text(tip.example + (tip.pinyin.isEmpty ? "" : " · " + tip.pinyin)).foregroundStyle(.secondary)
            } else if let c = model.shown.candidates.first {
                Text(c.hanviet.isEmpty ? c.gloss : "Hán Việt: \(c.hanviet)")
                Text(model.shown.tips.typing).foregroundStyle(.secondary)
            }
        }
        .font(.system(size: 12)).lineLimit(1).minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 8)
    }

    private func finished(_ d: Done) -> some View {
        HStack(alignment: .center, spacing: 8) {
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    if d.old.unicodeScalars.contains(where: { $0.value >= 0x2E80 }) {
                        FixView(old: d.old, new: d.new, change: d.change, size: 21)
                    } else {
                        Text(d.new).font(.system(size: 21, weight: .medium))
                        Text(d.change.pinyin.new.filter { !$0.isEmpty }.joined(separator: " ")).font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                    if !d.why.isEmpty { Text(d.why).font(.system(size: 11)).foregroundStyle(.secondary) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            chip("Hoàn tác", "arrow.uturn.backward", .brand) { model.act(.undo) }
        }
        .padding(.horizontal, 8)
    }

    // MARK: Gợi ý

    private var strip: some View {
        HStack(spacing: 4) {
            if model.shown.candidates.isEmpty {
                Text(model.numeric || model.direct ? "" : model.lang == .chinese ? "Gõ pinyin không dấu, ví dụ nihao" : "Gõ tiếng Việt kiểu Telex, chữ Hán hiện ở đây")
                    .font(.system(size: 13)).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                if model.panel == .matrix {
                    // Bảng bên dưới đã có đủ các ô, ở đây chỉ nhắc đang gõ gì.
                    Text(model.shown.preedit.isEmpty ? "Từ kế tiếp" : model.shown.preedit).font(.system(size: 19)).lineLimit(1)
                        .padding(.leading, 12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 4) {
                            ForEach(Array(model.shown.candidates.enumerated()), id: \.offset) { i, c in
                                cell(i, c).frame(minWidth: 62, maxWidth: 230).fixedSize(horizontal: true, vertical: false)
                            }
                        }
                    }
                    .modifier(SharpEdges()).id(model.shown.preedit) // gõ thêm thì quay về ô đầu
                }
                Button { withAnimation(.snappy) { model.panel = model.panel == .matrix ? .keys : .matrix } } label: {
                    Image(systemName: "chevron.down").font(.system(size: 15, weight: .semibold))
                        .rotationEffect(.degrees(model.panel == .matrix ? 180 : 0))
                        .frame(width: 38).frame(maxHeight: .infinity).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel(model.panel == .matrix ? "Thu gọn" : "Xem hết gợi ý")
            }
        }
        .padding(.bottom, 4)
    }

    private func cell(_ i: Int, _ c: Candidate) -> some View {
        let k = CGFloat(Prefs.number(.size)) / 100
        return Button { model.pick(i) } label: {
            VStack(spacing: 0) {
                Text(c.text).font(.system(size: 21 * k)).minimumScaleFactor(0.6)
                Text(c.pinyin).font(.system(size: 11 * k)).foregroundStyle(.secondary)
                Text(c.gloss).font(.system(size: 11 * k)).frame(maxWidth: 210)
            }
            .lineLimit(1).padding(.horizontal, 7)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(i == 0 ? Color.brand.opacity(0.18) : .cap.opacity(0.75), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore).accessibilityLabel("\(c.text), \(c.pinyin), \(c.gloss)").accessibilityAddTraits(.isButton)
    }

    private var matrix: some View {
        ScrollView {
            Grid4(spacing: 4) {
                ForEach(Array(model.shown.candidates.enumerated()), id: \.offset) { i, c in
                    cell(i, c).layoutValue(key: Span.self, value: c.text.count > 6 ? 4 : c.text.count > 3 ? 2 : 1)
                }
            }
        }
        .modifier(SharpEdges())
    }

    // MARK: Hàng phím

    private var letters: some View {
        let rows = Self.pages[page]
        return VStack(spacing: 0) {
            ForEach(0..<3, id: \.self) { r in
                HStack(spacing: 0) {
                    if r == 2 {
                        if page == 0 {
                            KeyCap(name: "Shift", icon: ["shift", "shift.fill", "capslock.fill"][model.shift], side: model.shift == 0, width: 50, height: row, down: shift)
                        } else {
                            KeyCap(name: page == 1 ? "#+=" : "123", side: true, width: 50, height: row) { page = 3 - page }
                        }
                        Spacer(minLength: 0).frame(maxWidth: 8)
                    }
                    ForEach(Array(rows[r].enumerated()), id: \.element) { i, k in
                        let s = page == 0 && model.shift > 0 ? k.uppercased() : k
                        let more = page == 0 && r == 0 ? "\((i + 1) % 10)" : nil
                        KeyCap(name: s, corner: more, bubble: !model.compact, height: row, hold: more.map { m in { model.alternate(m) } }) { model.press(.char(s)) }
                    }
                    if r == 2 {
                        Spacer(minLength: 0).frame(maxWidth: 8)
                        KeyCap(name: "Xoá", icon: "delete.left", side: true, repeats: true, width: 50, height: row) { model.press(.delete) }
                    }
                }
                .padding(.horizontal, r == 1 && page == 0 ? 18 : 0)
                .zIndex(Double(3 - r)) // bóng của phím nổi lên trên hàng kế
            }
            HStack(spacing: 0) {
                KeyCap(name: page == 0 ? "123" : "abc", side: true, width: 48, height: row) { page = page == 0 ? 1 : 0 }
                if model.needsGlobe { Globe(setup: model.globe).frame(width: 42, height: row) }
                if !model.direct {
                    KeyCap(name: model.lang == .chinese ? "中" : "Việt", spoken: model.lang == .chinese ? "Đang gõ tiếng Trung, chạm để gõ tiếng Việt" : "Đang gõ tiếng Việt, chạm để gõ tiếng Trung",
                           side: true, width: 48, height: row) { model.act(.lang) }
                }
                Space(title: model.shown.preedit.isEmpty || model.lang == .vietnamese ? "dấu cách" : "chọn ô đầu", height: row, press: { model.press(.space) }, move: model.move)
                KeyCap(name: model.lang == .chinese ? "，" : ",", height: row) { model.press(.char(",")) }.frame(width: 34)
                KeyCap(name: model.lang == .chinese ? "。" : ".", height: row) { model.press(.char(".")) }.frame(width: 34)
                KeyCap(name: model.enter.name, icon: model.enter.icon, side: true, width: 58, height: row) { model.press(.enter) }
            }
        }
    }

    private func shift() {
        let again = Date().timeIntervalSince(lastShift) < 0.35
        lastShift = Date()
        model.shift = again ? 2 : model.shift == 0 ? 1 : 0
    }

    private var pad: some View {
        VStack(spacing: 0) {
            ForEach([["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"], [".", "0", "Xoá"]], id: \.self) { r in
                HStack(spacing: 0) {
                    ForEach(r, id: \.self) { k in
                        let del = k == "Xoá"
                        KeyCap(name: k, icon: del ? "delete.left" : nil, side: del || k == ".", repeats: del, height: row) { model.press(del ? .delete : .char(k)) }
                    }
                }
            }
        }
    }
}

/// Một phím. Mặc định nhận ngay lúc chạm xuống nên gõ nhanh hai tay không rơi chữ; vùng chạm
/// phủ cả khe giữa các phím.
private struct KeyCap: View {
    let name: String
    var spoken: String?
    var icon: String?
    /// Số in ở góc, ra khi giữ phím.
    var corner: String?
    var side = false
    var bubble = false
    var repeats = false
    var width: CGFloat?
    let height: CGFloat
    var hold: (() -> Void)?
    let down: () -> Void
    @State private var held = false
    @State private var again: Task<Void, Never>?
    @State private var last = Date.distantPast
    @State private var fired = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous).fill(side ? Color.side : .cap)
                .shadow(color: .black.opacity(0.22), radius: 0, y: 1)
                .brightness(held && !bubble ? -0.12 : 0)
            label(name.count > 1 ? 15 : 23)
        }
        .overlay(alignment: .topTrailing) { if let corner { Text(corner).font(.system(size: 9)).foregroundStyle(.secondary).padding(3) } }
        .padding(.horizontal, 2.5).padding(.vertical, height > 45 ? 5 : 3)
        .overlay(alignment: .top) {
            if held && bubble {
                label(34).frame(width: 50, height: 52)
                    .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .shadow(color: .black.opacity(0.3), radius: 4, y: 1)
                    .offset(y: -48).allowsHitTesting(false)
            }
        }
        .zIndex(held ? 1 : 0)
        .frame(width: width).frame(maxWidth: width == nil ? .infinity : nil).frame(height: height)
        .contentShape(Rectangle())
        .overlay { Touch(began: began, ended: ended) }
        .onDisappear { again?.cancel() }
        .accessibilityElement(children: .ignore).accessibilityLabel(spoken ?? name)
        .accessibilityAddTraits(.isKeyboardKey).accessibilityAction { down() }
    }

    private func began() {
        held = true
        // Ngón tay run chạm hai lần liền thì chỉ tính một.
        fired = Date().timeIntervalSince(last) * 1000 < Double(Prefs.number(.bounce))
        last = Date()
        if fired { return }
        if repeats || !Prefs.on(.release) { down() }
        guard repeats || hold != nil else { return }
        again = Task { @MainActor in
            let ms: (Prefs.Key) -> UInt64 = { UInt64(Prefs.number($0)) * 1_000_000 }
            try? await Task.sleep(nanoseconds: ms(.hold))
            guard !Task.isCancelled else { return }
            if let hold { fired = true; return hold() }
            while !Task.isCancelled { down(); try? await Task.sleep(nanoseconds: ms(.again)) }
        }
    }
    private func ended(_ lifted: Bool) {
        held = false
        again?.cancel()
        if lifted, !fired, !repeats, Prefs.on(.release) { down() }
    }

    @ViewBuilder private func label(_ size: CGFloat) -> some View {
        if let icon { Image(systemName: icon).font(.system(size: 18)) } else { Text(name).font(.system(size: size)).lineLimit(1).fixedSize() }
    }
}

/// Nhận chạm thẳng từ UIKit: báo ngay và đúng thứ tự, kể cả khi hai ngón chạm sát nhau. Cử chỉ
/// của SwiftUI gộp theo khung hình nên gõ nhanh bị đảo chữ.
private struct Touch: UIViewRepresentable {
    let began: () -> Void
    var moved: (CGFloat) -> Void = { _ in }
    /// `false` khi hệ thống cắt ngang.
    let ended: (Bool) -> Void

    final class Pad: UIView {
        var touch: Touch?
        private var start: CGFloat = 0
        override func touchesBegan(_ t: Set<UITouch>, with e: UIEvent?) { start = t.first?.location(in: nil).x ?? 0; touch?.began() }
        override func touchesMoved(_ t: Set<UITouch>, with e: UIEvent?) { touch?.moved((t.first?.location(in: nil).x ?? start) - start) }
        override func touchesEnded(_ t: Set<UITouch>, with e: UIEvent?) { touch?.ended(true) }
        override func touchesCancelled(_ t: Set<UITouch>, with e: UIEvent?) { touch?.ended(false) }
    }
    func makeUIView(context: Context) -> Pad { Pad() }
    func updateUIView(_ v: Pad, context: Context) { v.touch = self }
}

/// Phím cách: chạm để cách, giữ rồi kéo ngang để dời con trỏ.
private struct Space: View {
    let title: String
    let height: CGFloat
    let press: () -> Void
    let move: (Int) -> Void
    @State private var steps = 0
    @State private var moved = false
    @State private var held = false

    var body: some View {
        Text(moved ? "◀ ▶" : title).font(.system(size: 15)).foregroundStyle(moved ? .secondary : .primary).lineLimit(1)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.cap, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .shadow(color: .black.opacity(0.22), radius: 0, y: 1)
            .brightness(held ? -0.08 : 0)
            .padding(.horizontal, 2.5).padding(.vertical, height > 45 ? 5 : 3)
            .frame(height: height).contentShape(Rectangle())
            .overlay {
                Touch(began: { held = true }, moved: { x in
                    guard moved || abs(x) > 14 else { return }
                    moved = true
                    let n = Int(x / 9 * CGFloat(Prefs.number(.slide)) / 100)
                    if n != steps { move(n - steps); steps = n }
                }, ended: { lifted in
                    if lifted, !moved { press() }
                    held = false
                    moved = false
                    steps = 0
                })
            }
            .accessibilityElement().accessibilityLabel(title).accessibilityAddTraits(.isKeyboardKey).accessibilityAction { press() }
    }
}

/// Quả địa cầu của hệ thống: chạm để đổi, giữ để hiện danh sách bàn phím.
private struct Globe: UIViewRepresentable {
    let setup: (UIButton) -> Void
    func makeUIView(context: Context) -> UIButton {
        let b = UIButton(type: .system)
        b.setImage(UIImage(systemName: "globe"), for: .normal)
        b.tintColor = .label
        b.accessibilityLabel = "Đổi bàn phím"
        setup(b)
        return b
    }
    func updateUIView(_ b: UIButton, context: Context) {}
}

/// Cài đặt nằm ngay trong bàn phím: không xin truy cập đầy đủ nên app không gửi sang được.
private struct Settings: View {
    @ObservedObject var model: KeyboardModel
    @State private var forgot = false
    @State private var round = 0

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                title("Âm thanh")
                choice(.sound, "Tiếng phím", [(0, "Tắt"), (1, "Hệ thống"), (2, "Êm"), (3, "Phím cơ")], .sound)
                title("Độ nhạy")
                toggle(.release, "Nhả tay mới nhận chữ")
                slider(.bounce, "Bỏ qua chạm đúp", 0...150, 10, "ms")
                slider(.slide, "Tốc độ dời con trỏ", 50...200, 10, "%")
                title("Độ dừng")
                slider(.hold, "Giữ phím bao lâu", 200...800, 50, "ms")
                slider(.again, "Nhịp xoá liên tục", 30...160, 10, "ms")
                title("Khung bàn phím")
                slider(.height, "Chiều cao phím", 85...120, 5, "%")
                choice(.size, "Cỡ chữ gợi ý", [(100, "Vừa"), (115, "Lớn")])
                title("Gõ và dịch")
                toggle(.guess, "Đoán từ kế tiếp")
                toggle(.fuzzy, "Bỏ qua lẫn z/zh, c/ch, s/sh")
                toggle(.traditional, "Ra chữ phồn thể")
                choice(.style, "Giọng văn khi dịch", Style.allCases.map { ($0.rawValue, $0.title) })
                choice(.motion, "Hoạt ảnh sửa câu", [(0, "Tắt"), (1, "Nhẹ"), (2, "Mạnh")])
                Button("Trả về mặc định") {
                    for k in Prefs.defaults.keys { Prefs.store.removeObject(forKey: k) }
                    round += 1
                    model.act(.prefs)
                }
                .font(.system(size: 15)).frame(maxWidth: .infinity, minHeight: 44).tint(.brand)
                Divider()
                Button(forgot ? "Đã quên thói quen gõ" : "Quên thói quen gõ", role: .destructive) { forgot = true; model.act(.forget) }
                    .disabled(forgot).font(.system(size: 15)).frame(maxWidth: .infinity, minHeight: 44)
            }
            .id(round)
            .padding(.horizontal, 14)
            .background(Color.cap.opacity(0.7), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .padding(.horizontal, 5)
        }
    }

    private func toggle(_ k: Prefs.Key, _ title: String) -> some View { Switch(key: k, title: title) { model.act(.prefs) } }
    private func choice(_ k: Prefs.Key, _ title: String, _ list: [(Int, String)], _ then: Action = .prefs) -> some View {
        Choice(key: k, title: title, list: list, value: Prefs.number(k)) { model.act(then) }
    }
    private func slider(_ k: Prefs.Key, _ title: String, _ range: ClosedRange<Double>, _ step: Double, _ unit: String) -> some View {
        Slide(key: k, title: title, range: range, step: step, unit: unit, value: Double(Prefs.number(k))) { model.act(.prefs) }
    }
    private func title(_ s: String) -> some View {
        Text(s).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.brand)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 14).accessibilityAddTraits(.isHeader)
    }

    private struct Slide: View {
        let key: Prefs.Key, title: String, range: ClosedRange<Double>, step: Double, unit: String
        @State var value: Double
        let changed: () -> Void
        var body: some View {
            VStack(spacing: 2) {
                HStack {
                    Text(title)
                    Spacer()
                    Text(value == 0 ? "Tắt" : "\(Int(value)) \(unit)").monospacedDigit().foregroundStyle(.secondary)
                }
                .font(.system(size: 15))
                // Thả tay mới áp dụng, để bàn phím không giật khi đang kéo.
                Slider(value: $value, in: range, step: step) { Text(title) } onEditingChanged: { on in
                    guard !on else { return }
                    Prefs.store.set(Int(value), forKey: key.rawValue)
                    changed()
                }
                .tint(.brand)
            }
            .padding(.vertical, 6)
            Divider()
        }
    }

    private struct Switch: View {
        let key: Prefs.Key, title: String, changed: () -> Void
        @State private var on = false
        var body: some View {
            Toggle(title, isOn: Binding { on } set: { on = $0; Prefs.store.set($0, forKey: key.rawValue); changed() })
                .font(.system(size: 15)).frame(minHeight: 44).tint(.brand).onAppear { on = Prefs.on(key) }
            Divider()
        }
    }
    private struct Choice: View {
        let key: Prefs.Key, title: String, list: [(Int, String)]
        @State var value: Int
        let changed: () -> Void
        var body: some View {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.system(size: 15))
                Picker(title, selection: Binding { value } set: { value = $0; Prefs.store.set($0, forKey: key.rawValue); changed() }) {
                    ForEach(list, id: \.0) { Text($0.1).tag($0.0) }
                }
                .pickerStyle(.segmented)
            }
            .padding(.vertical, 8)
            Divider()
        }
    }
}

/// iOS 26 làm mờ mép trên vùng cuộn, che mất chữ của hàng đầu.
private struct SharpEdges: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, *) { content.scrollEdgeEffectHidden() } else { content }
    }
}

private struct Span: LayoutValueKey { static let defaultValue = 1 }

/// Lưới bốn cột đều nhau, từ dài chiếm nhiều cột.
private struct Grid4: Layout {
    let spacing: CGFloat
    private let height: CGFloat = 58, columns = 4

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
