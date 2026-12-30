import AudioToolbox
import SwiftUI
import UIKit

/// Có lớp này thì hệ thống mới phát tiếng phím.
private final class ClickView: UIInputView, UIInputViewAudioFeedback {
    var enableInputClicksWhenVisible: Bool { true }
}

/// Bàn phím hệ thống theo chuẩn Custom Keyboard của Apple. Không xin truy cập đầy đủ.
/// iOS không cho bàn phím bên thứ ba vẽ ra ngoài khung của nó, nên ma trận nằm trong bàn
/// phím, còn phần đang gõ hiện ngay tại con trỏ bằng marked text.
/// Nút micro của iPhone nằm dưới bàn phím và nghe theo `primaryLanguage`, nên đổi kiểu gõ là
/// đổi luôn tiếng để đọc chính tả.
final class KeyboardViewController: UIInputViewController {
    /// nil trong lúc nạp từ điển; phím gõ sớm được giữ lại trong `early`.
    private var engine: Engine?
    private var early: [Key] = []
    private let model = KeyboardModel()
    private let telex = Telex()
    private let translator = Translator()
    /// Chữ trước con trỏ, không kể phần đang gõ.
    private var before = ""
    /// Chữ sau con trỏ lúc bắt đầu từ này.
    private var after = ""
    /// Đang có phần gạch chân tại con trỏ.
    private var marked = false
    /// Những gì đã gạch chân từ đầu từ này, để nhận ra ô nào tự chốt mất chúng.
    private var sent: [String] = []
    /// Lần cuối gửi chữ cho ô, ô đã đáp chưa, và lần đáp chậm nhất.
    private var asked = Date.distantPast, answered = true, lag = 0.0
    /// Khác nil khi ô không giữ được gạch chân: phần đang gõ nằm đó như chữ thường.
    private var plain: String?
    /// Đoạn chữ phải có giữa hai phần cũ của ô, và những gì phải biến mất. Giữ tới khi thấy ô
    /// đúng như vậy.
    private struct Due { var front, back, want: String; var junk: [String] }
    private var due: Due?
    private var settling = false
    private var pending = false
    /// Tiếng đã báo cho iOS để đọc chính tả.
    private var spoken = ""
    /// Số ký tự tiếng Việt sẽ được thay khi chọn một ô.
    private var used = 0
    private var height: NSLayoutConstraint?
    private var proxy: UITextDocumentProxy { textDocumentProxy }
    private var composing: Bool { engine?.isComposing == true || !telex.text.isEmpty }

    override func loadView() {
        let v = ClickView(frame: .zero, inputViewStyle: .keyboard)
        v.allowsSelfSizing = true
        inputView = v
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        model.press = { [weak self] in self?.press($0) }
        model.pick = { [weak self] in self?.pick($0) }
        model.alternate = { [weak self] in self?.alternate($0) }
        model.move = { [weak self] in self?.move($0) }
        model.act = { [weak self] in self?.act($0) }
        model.globe = { [weak self] b in
            b.addTarget(self, action: #selector(self?.handleInputModeList(from:with:)), for: .allTouchEvents)
        }
        model.lang = Prefs.number(.mode) == 1 ? .vietnamese : .chinese
        let host = UIHostingController(rootView: KeyboardView(model: model))
        host.view.backgroundColor = .clear
        host.view.translatesAutoresizingMaskIntoConstraints = false
        addChild(host)
        view.addSubview(host.view)
        host.didMove(toParent: self)
        let h = view.heightAnchor.constraint(equalToConstant: Metric.height(false))
        h.priority = .init(999)
        height = h
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            h,
        ])
        Self.load { [weak self] in self?.start($0) }
    }

    /// iOS tạo controller mới mỗi lần mở bàn phím nhưng giữ nguyên tiến trình, nên cả
    /// tiến trình dùng chung một bộ máy, tránh nạp từ điển nhiều lần.
    private static var shared: Engine?
    private static var waiting: [(Engine) -> Void] = []

    private static func load(_ done: @escaping (Engine) -> Void) {
        if let shared { return done(shared) }
        waiting.append(done)
        guard waiting.count == 1 else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            let loaded = Engine()
            DispatchQueue.main.async {
                shared = loaded
                waiting.forEach { $0(loaded) }
                waiting = []
            }
        }
    }

    private func start(_ loaded: Engine) {
        engine = loaded
        loaded.clear()
        applyPrefs()
        let keys = early
        early = []
        keys.forEach(press)
    }

    private func applyPrefs() {
        engine?.setExtend(Prefs.on(.guess))
        engine?.setOptions(traditional: Prefs.on(.traditional), fuzzy: Prefs.on(.fuzzy))
        refresh()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        adopt()
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        let compact = traitCollection.verticalSizeClass == .compact
        height?.constant = Metric.height(compact)
        if model.compact != compact { model.compact = compact }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        finish()
    }

    override func textDidChange(_ textInput: UITextInput?) {
        let quiet = Date().timeIntervalSince(asked)
        if !answered { (answered, lag) = (true, max(lag, min(quiet, 3))) }
        guard composing else {
            // iOS hay báo cả chục lần liền, gộp lại làm một.
            guard !pending else { return }
            pending = true
            return DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [weak self] in
                guard let self else { return }
                pending = false
                if !composing { adopt() }
            }
        }
        recover()
        // Ô đổi trong khi PinViet không gửi gì, lại trống trơn: app vừa tự xoá ô, như khi gửi tin.
        // Chỉ `hasText` thì chưa đủ, vì iOS có lúc không tính chữ gạch chân.
        guard !proxy.hasText, quiet > max(0.6, lag * 2) else { return }
        engine?.clear()
        telex.clear()
        (marked, plain, due, sent) = (false, nil, nil, [])
        adopt()
    }

    /// Có ô tự chốt luôn chữ gạch chân, làm chữ sau chèn thêm thay vì thay thế. Lúc gạch chân còn sống, iOS không kể nó vào chữ quanh con
    /// trỏ, nên thấy nó ở đó là biết đã mất. Từ lúc ấy PinViet tự thay chữ thường.
    private func recover() {
        guard marked, plain == nil, let now = sent.last else { return }
        let (front, back) = around
        guard sent.contains(where: { front == before + $0 || (front == before && back == $0 + after) }) else { return }
        proxy.setMarkedText("", selectedRange: NSRange(location: 0, length: 0))
        proxy.unmarkText()
        proxy.insertText(now)
        (marked, plain) = (false, now)
        due = Due(front: before, back: after, want: now, junk: sent)
        settle()
    }

    private var around: (String, String) {
        ((proxy.documentContextBeforeInput ?? "").precomposedStringWithCanonicalMapping,
         (proxy.documentContextAfterInput ?? "").precomposedStringWithCanonicalMapping)
    }

    /// Lệnh gửi cho ô chạy trễ và lệnh xoá có khi bị bỏ, nên đợi chữ trong ô đứng yên rồi so
    /// với đoạn phải có. Chỉ dọn phần PinViet định xoá và chèn lại phần bị nuốt, không đụng chữ khác.
    private func settle(_ tries: Int = 15, last: String? = nil) {
        settling = tries > 0 && due != nil
        guard settling else { return due = nil }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            guard let self else { return }
            guard let due else { settling = false; return }
            let (front, back) = around, now = "\(front)\u{0}\(back)\u{0}\(due.want)"
            // Đang có chữ gạch chân thì lệnh xoá sẽ ăn vào nó, để chèn xong từ rồi soát tiếp.
            guard !marked else { return settling = false }
            guard now == last else { return settle(tries - 1, last: now) }
            let there = String(front.dropFirst(due.front.count)), extra = String(back.dropLast(due.back.count))
            let text = there + extra
            // Trống trơn là app vừa tự xoá ô (gửi tin xong), không phải mất chữ.
            guard front.hasPrefix(due.front), back.hasSuffix(due.back), !text.isEmpty, text != due.want else {
                (self.due, settling) = (nil, false)
                return refresh()
            }
            // Chữ cần có đã tới mà còn sót chữ cũ ở đâu đó, hoặc chỉ có chữ cũ vì lệnh chèn bị nuốt.
            guard Self.leftovers(text, due.want).contains(where: { left in due.junk.contains { $0.hasPrefix(left) } })
            else { return settle(tries - 1, last: now) }
            if !extra.isEmpty { proxy.adjustTextPosition(byCharacterOffset: extra.count) }
            for _ in text { proxy.deleteBackward() }
            proxy.insertText(due.want)
            settle(tries - 1)
        }
    }

    /// Đoạn thừa trong `text` so với `want`. Có hai cách căn khi chữ thừa giống chữ bên cạnh.
    private static func leftovers(_ text: String, _ want: String) -> [String] {
        let extra = text.count - want.count
        guard extra > 0 else { return [text] }
        let head = zip(text, want).prefix { $0 == $1 }.count
        let tail = zip(text.reversed(), want.reversed()).prefix { $0 == $1 }.count
        guard head + tail >= want.count else { return [text] }
        return [head, want.count - tail].map { String(text.dropFirst($0).prefix(extra)) }
    }

    /// Theo ô đang gõ: phím số, phím Enter, và ô chỉ nhận chữ Latin như email hay địa chỉ web.
    private func adopt() {
        model.set(\.needsGlobe, needsInputModeSwitchKey)
        let type = proxy.keyboardType ?? .default
        model.set(\.numeric, [.numberPad, .decimalPad, .phonePad, .asciiCapableNumberPad].contains(type))
        model.set(\.direct, [.emailAddress, .URL, .asciiCapable].contains(type))
        let enter = switch proxy.returnKeyType ?? .default {
        case .search, .google, .yahoo: Enter(name: "Tìm", icon: "magnifyingglass")
        case .send: Enter(name: "Gửi", icon: "arrow.up")
        case .go, .next, .continue, .join, .route: Enter(name: "Tiếp", icon: "arrow.right")
        case .done: Enter(name: "Xong", icon: "checkmark")
        default: Enter(name: "Xuống dòng", icon: "return")
        }
        model.set(\.enter, enter)
        // Gán lại cùng một giá trị cũng làm iOS báo chữ đổi, thành vòng lặp.
        let language = model.lang == .chinese ? "zh-Hans" : "vi-VN"
        if spoken != language { (spoken, primaryLanguage) = (language, language) }
        refresh()
    }

    // MARK: Chèn chữ

    private func mark(_ text: String) {
        // Ô trống thì gõ chữ thường ngay từ đầu, vì ô nhiều dòng của SwiftUI không giữ được gạch chân.
        if plain == nil, !marked, !text.isEmpty, before.isEmpty, after.isEmpty { plain = "" }
        if let old = plain {
            asked = Date()
            let same = zip(old, text).prefix { $0 == $1 }.count
            for _ in 0..<(old.count - same) { proxy.deleteBackward() }
            if same < text.count { proxy.insertText(String(text.dropFirst(same))) }
            if let want = due?.want { due?.want = want.dropLast(old.count) + text }
            plain = text.isEmpty ? nil : text
            if text.isEmpty { sent = [] }
            return
        }
        guard marked || !text.isEmpty else { return }
        (asked, answered) = (Date(), false)
        sent = text.isEmpty ? [] : sent + [text]
        proxy.setMarkedText(text, selectedRange: NSRange(location: text.utf16.count, length: 0))
        marked = !text.isEmpty
        if !marked { proxy.unmarkText() }
    }

    private func insert(_ text: String) {
        // Xoá phần gạch chân trước, nếu không pinyin sẽ bị giữ lại cùng chữ Hán. Có ô vẫn giữ,
        // nên nhớ những gì đã gạch chân để soát lại.
        let typed = plain.map { [$0] } ?? sent
        mark("")
        if !typed.isEmpty {
            if due == nil { due = Due(front: before, back: after, want: "", junk: []) }
            due?.junk += typed
        }
        proxy.insertText(text)
        due?.want += text
        before += text
        if due != nil, !settling { settle() }
    }

    private func erase(_ n: Int) {
        guard n > 0 else { return }
        var d = due ?? Due(front: before, back: after, want: "", junk: [])
        d.junk.append(String((d.front + d.want).suffix(n)))
        d.front = String(d.front.dropLast(max(0, n - d.want.count)))
        d.want = String(d.want.dropLast(n))
        due = d
        for _ in 0..<n { proxy.deleteBackward() }
        before = String(before.dropLast(n))
    }

    /// Chốt phần đang gõ dở đúng như người dùng thấy.
    private func finish() {
        if let engine, engine.isComposing { insert(engine.commitRaw()) }
        if !telex.text.isEmpty { insert(telex.commit()) }
    }

    private func press(_ key: Key) {
        guard let engine else { early.append(key); return }
        click()
        model.done = nil
        switch key {
        case .char(let s): type(s, engine)
        case .delete:
            if telex.backspace() || engine.backspace() { break }
            due = nil
            proxy.deleteBackward()
        case .space:
            if engine.isComposing, !model.shown.candidates.isEmpty { return pick(0) }
            finish() // không có gợi ý (github) thì giữ nguyên chữ đã gõ
            insert(" ")
        case .enter:
            if composing { finish(); if model.lang == .vietnamese { insert("\n") } } else { insert("\n") }
        }
        refresh()
    }

    /// Giữ phím chữ: đổi chữ vừa ra thành số in ở góc phím.
    private func alternate(_ s: String) {
        if !Prefs.on(.release) { press(.delete) }
        finish()
        insert(s)
        refresh()
    }

    private static let speaker = DispatchQueue(label: "tieng-go", qos: .userInteractive)
    private static let sounds: [SystemSoundID] = ["em", "co"].map {
        var id: SystemSoundID = 0
        if let url = Bundle.main.url(forResource: $0, withExtension: "wav") { AudioServicesCreateSystemSoundID(url as CFURL, &id) }
        return id
    }
    private func click() {
        switch Prefs.number(.sound) {
        case 0: break
        case 1: UIDevice.current.playInputClick()
        // Lần đầu phải nối với máy chủ âm thanh, có khi lâu, nên không để nó giữ phím.
        case let n: Self.speaker.async { AudioServicesPlaySystemSound(Self.sounds[min(n, 3) - 2]) }
        }
    }

    private func type(_ s: String, _ engine: Engine) {
        let c = s.unicodeScalars.first!, latin = s.first!.isASCII && s.first!.isLetter
        if model.shift == 1, latin { model.shift = 0 }
        if model.direct { return insert(s) }
        if model.lang == .vietnamese {
            if latin, telex.input(c) { return }
            if !telex.text.isEmpty { insert(telex.commit()) }
            return insert(s)
        }
        // Chữ hoa đi thẳng, để gõ tên riêng.
        if !(latin && s == s.uppercased()), engine.input(c) { return }
        if engine.isComposing { insert(engine.select(0) ?? engine.commitRaw()) }
        insert(chinesePunctuation[s] ?? s)
    }

    private func pick(_ i: Int) {
        guard model.shown.candidates.indices.contains(i) else { return }
        if model.lang == .vietnamese {
            let typing = telex.text.count
            telex.clear()
            mark("")
            erase(used - typing)
            insert(model.shown.candidates[i].text)
        } else if let text = engine?.select(i) { insert(text) }
        model.panel = .keys
        refresh()
    }

    private func move(_ n: Int) {
        finish()
        proxy.adjustTextPosition(byCharacterOffset: n)
    }

    // MARK: Các nút trên bàn phím

    private func act(_ a: Action) {
        switch a {
        case .lang:
            finish()
            // Chữ hoa đầu câu là của tiếng Việt, mang sang pinyin thì chữ đầu bị chèn thẳng.
            model.shift = 0
            model.lang = model.lang == .chinese ? .vietnamese : .chinese
            Prefs.store.set(model.lang == .vietnamese ? 1 : 0, forKey: Prefs.Key.mode.rawValue)
            adopt()
        case .fix:
            guard let c = model.fix, let engine else { return }
            engine.noteMistake(c.reason)
            replace(c.text, c.fixed, why: c.reason)
        case .translate: translate()
        case .undo:
            guard let d = model.done, before.hasSuffix(d.new) else { return model.done = nil }
            erase(d.new.count)
            insert(d.old)
            model.done = nil
            refresh()
        case .prefs:
            applyPrefs()
            view.setNeedsLayout()
        case .sound: click()
        case .forget:
            engine?.forget()
            refresh()
        }
    }

    private func replace(_ old: String, _ new: String, why: String) {
        guard let engine, before.hasSuffix(old) else { return refresh() }
        erase(old.count)
        insert(new)
        model.done = Done(old: old, new: new, change: engine.changes(old, new), why: why)
        refresh()
    }

    /// Câu tiếng Việt ngay trước con trỏ, gõ tay hay đọc chính tả đều được.
    private var vietnamese: String {
        let line = before.split(separator: "\n", omittingEmptySubsequences: false).last.map(String.init) ?? ""
        let tail = String(line.reversed().prefix { !$0.isHan }.reversed()).drop { !$0.isLetter }
        return tail.contains(where: \.isLetter) ? String(tail) : ""
    }

    private func translate() {
        finish()
        let old = vietnamese
        guard !old.isEmpty, !model.busy else { return }
        model.busy = true
        Task {
            let real = await translator.once(old), new = real ?? engine?.draft(old)
            model.busy = false
            guard let new else { return model.note = "Chưa dịch được câu này." }
            replace(old, engine?.restyle(new, Style(rawValue: Prefs.number(.style)) ?? .standard) ?? new,
                    why: real == nil ? "Bản nháp ghép từ từ điển. Tải tiếng Việt và tiếng Trung trong app Dịch của iPhone để dịch đúng câu." : "")
        }
    }

    // MARK: Vẽ lại

    private func refresh() {
        guard let engine else { return }
        if !composing {
            (before, after) = around
            if let due { (before, after) = (due.front + due.want, due.back) }
        }
        var s = Shown()
        used = 0
        if model.direct || model.numeric {
            model.set(\.fix, nil)
        } else if model.lang == .vietnamese {
            s.preedit = telex.text
            (used, s.candidates) = engine.fromVietnamese(before + s.preedit, limit: 12)
        } else {
            if !engine.isComposing { engine.setContext(before) }
            let state = engine.state(limit: 24)
            (s.preedit, s.candidates) = (state.preedit, state.candidates)
            if engine.isComposing {
                s.tips = engine.tips(0)
            } else if s.candidates.isEmpty, before.last.map({ "。！？\n".contains($0) }) ?? true {
                s.candidates = engine.starters(12)
            }
        }
        mark(s.preedit)
        model.set(\.note, "")
        if !composing, !model.direct {
            // Chỉ chấm câu cuối, là câu vừa gõ xong hoặc vừa đọc.
            let last = before.contains(where: \.isHan) ? engine.check(before).last { !$0.text.isEmpty } : nil
            model.set(\.fix, last.flatMap { $0.wrong && before.hasSuffix($0.text) ? $0 : nil })
            if model.lang == .vietnamese, model.shift == 0, proxy.autocapitalizationType != UITextAutocapitalizationType.none,
               before.isEmpty || before.hasSuffix("\n") || before.hasSuffix(". ") || before.hasSuffix("? ") || before.hasSuffix("! ") { model.shift = 1 }
        }
        model.set(\.canTranslate, model.lang == .vietnamese && !model.direct && (!vietnamese.isEmpty || !telex.text.isEmpty))
        model.set(\.shown, s)
    }
}

private extension Character {
    var isHan: Bool { unicodeScalars.first.map { $0.value >= 0x2E80 } ?? false }
}
