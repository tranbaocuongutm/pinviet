import AppKit
import InputMethodKit

private func makeEngine() -> Engine {
    let e = Engine()
    e.setExtend(Prefs.on(.guess))
    e.setOptions(traditional: Prefs.on(.traditional), fuzzy: Prefs.on(.fuzzy))
    return e
}
private var engine = makeEngine()
/// App Tuỳ chỉnh vừa đổi gì đó: nạp lại từ đĩa, kể cả từ riêng và dữ liệu đã học.
private let watcher = DistributedNotificationCenter.default().addObserver(forName: Prefs.changed, object: nil, queue: .main) { _ in
    PinVietController.reload()
}
private let telex = Telex()
private let candidatePanel = CandidatePanel()
private let badge = ModeBadge()

/// Kiểu gõ dùng chung cho mọi ứng dụng, nhớ qua lần mở máy sau.
private var mode = Mode(rawValue: UserDefaults.standard.integer(forKey: "mode")) ?? .pinyin {
    didSet { UserDefaults.standard.set(mode.rawValue, forKey: "mode") }
}

/// Kiểu gõ dùng ngay trước kiểu này; chạm Shift một lần là về lại.
private var before = Mode.pinyin
private var lastMode: Mode { before != mode ? before : mode == .pinyin ? .telex : .pinyin }

@MainActor private let translator = Translator()
/// Kiểu dịch: phần câu tiếng Việt đã gõ xong, từ đang gõ nằm trong `telex`.
private var draft = ""
/// Văn phong của câu dịch, nhớ qua lần mở máy sau.
private var style = Style(rawValue: UserDefaults.standard.integer(forKey: "style")) ?? .standard {
    didSet { UserDefaults.standard.set(style.rawValue, forKey: "style") }
}
/// Câu đang gõ để dịch, bỏ khoảng trắng hai đầu.
private var sentence: String { (draft + telex.text).trimmingCharacters(in: .whitespaces) }

enum Mode: Int, CaseIterable {
    case pinyin, telex, translate

    var title: String {
        switch self {
        case .pinyin: "Tiếng Trung Pinyin"
        case .telex: "Tiếng Việt Telex"
        case .translate: "Dịch Việt → Trung"
        }
    }
    /// Chữ trên nhãn nhỏ tại con trỏ.
    var short: String {
        switch self {
        case .pinyin: "Trung"
        case .telex: "Việt"
        case .translate: "Dịch"
        }
    }
}

struct ReviewItem {
    let check: Check
    var range: NSRange
    /// Bản sửa AI gợi ý khi luật không thấy lỗi.
    var ai: String?
    var asked = false
    var fixed: String? { check.wrong ? check.fixed : ai }
}

@objc(PinVietController)
final class PinVietController: IMKInputController {
    private var candidates: [Candidate] = []
    private var highlighted = 0
    /// Đã bấm Esc một lần: để nguyên chữ cái, cho từ tiếng Anh.
    private var latin = false
    /// Từ vừa nhận bằng dấu cách từ gợi ý đoán; phím xoá ngay sau đó bỏ cả từ.
    private var accepted: String?
    /// Đã bảo chèn bản dịch nhưng máy chưa dịch xong; phím gõ thêm được giữ lại.
    private var confirming = false
    private var early: [NSEvent] = []
    /// Vừa chèn xong một câu dịch.
    private var sentenceDone = false
    private var lastTap: TimeInterval = 0
    /// Thứ tự các kiểu trong loạt chạm Shift đang dở, và đang đứng ở đâu.
    private var round: [Mode] = []
    private var turnAt = 0
    /// Không dịch được, đang đưa bản ghép từ từ điển cho câu này.
    private var fallback: (source: String, text: String)?
    /// Cách viết khác do AI gợi ý, theo câu và văn phong.
    private var variants: [String: String] = [:]
    /// Các câu đang chấm trong đoạn bôi đen.
    private var review: [ReviewItem] = []
    private var reviewAt = 0
    /// Các chỗ vừa sửa, để hoàn tác.
    private var undo: [(range: NSRange, old: String, new: String)] = []
    private var typedReview = false
    /// Tăng mỗi lần khung chấm đổi, để hẹn giờ cũ không đóng nhầm khung mới.
    private var reviewTurn = 0
    private static var noted = Set<String>()
    private static weak var active: PinVietController?
    private static var mouse: Any?
    /// Lúc Shift được nhấn một mình; nil khi có phím khác chen vào.
    private var shiftDown: TimeInterval?
    private let none = NSRange(location: NSNotFound, length: NSNotFound)

    static func reload() {
        active?.commitComposition(active?.client())
        active?.closeReview()
        engine = makeEngine()
        mode = Mode(rawValue: UserDefaults.standard.integer(forKey: "mode")) ?? .pinyin
        style = Style(rawValue: UserDefaults.standard.integer(forKey: "style")) ?? .standard
    }

    override func activateServer(_ sender: Any!) {
        _ = watcher
        engine.clear()
        telex.clear()
        shiftDown = nil
        latin = false
        accepted = nil
        sentenceDone = false
        endDraft()
        closeReview()
        candidatePanel.orderOut(nil)
        Self.active = self
        // Bộ gõ không được báo khi người dùng bôi đen, nên xem lại vùng chọn mỗi lần nhả chuột.
        if Self.mouse == nil {
            Self.mouse = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { _ in Self.active?.selectionMayChange() }
            // Nạp sẵn bộ dịch, để lần đầu vào kiểu Dịch không phải chờ.
            MainActor.assumeIsolated { translator.warmUp() }
        }
    }

    override func deactivateServer(_ sender: Any!) {
        commitComposition(sender)
        closeReview()
        badge.orderOut(nil)
        if Self.active === self { Self.active = nil }
    }

    /// Hệ thống gọi khi người dùng bấm chuột ra chỗ khác hoặc đổi bộ gõ.
    override func commitComposition(_ sender: Any!) {
        if engine.isComposing { insert(latin ? engine.commitRaw() : engine.commitLive(highlighted), sender) }
        latin = false
        let original = sentence
        let word = draft + telex.commit()
        if !word.isEmpty {
            let ready = mode == .translate && MainActor.assumeIsolated { translator.source == original }
            insert(ready ? engine.restyle(MainActor.assumeIsolated { translator.result }, style) : word, sender)
        }
        endDraft()
        candidatePanel.orderOut(nil)
    }

    override func recognizedEvents(_ sender: Any!) -> Int {
        Int(NSEvent.EventTypeMask([.keyDown, .flagsChanged]).rawValue)
    }

    override func menu() -> NSMenu! {
        let menu = NSMenu()
        menu.addItem(withTitle: "Tuỳ chỉnh PinViet…", action: #selector(openApp(_:)), keyEquivalent: "")
        menu.addItem(.separator())
        for m in Mode.allCases {
            let item = NSMenuItem(title: m.title, action: #selector(chooseMode(_:)), keyEquivalent: "")
            item.tag = m.rawValue
            item.state = m == mode ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        for s in Style.allCases {
            let item = NSMenuItem(title: "Văn phong dịch: \(s.title)", action: #selector(chooseStyle(_:)), keyEquivalent: "")
            item.tag = s.rawValue
            item.state = s == style ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Chạm Shift trái: Telex ↔ Pinyin", action: nil, keyEquivalent: "")
        menu.addItem(withTitle: "Chạm Shift phải: Dịch", action: nil, keyEquivalent: "")
        menu.addItem(withTitle: "Bôi đen chữ Hán: chấm từng câu", action: nil, keyEquivalent: "")
        return menu
    }

    /// Hệ thống gửi mục đã chọn trong từ điển thông tin của lệnh.
    private func tag(_ sender: Any?) -> Int? {
        ((sender as? [String: Any])?[kIMKCommandMenuItemName] as? NSMenuItem ?? sender as? NSMenuItem)?.tag
    }
    @objc private func openApp(_ sender: Any?) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Prefs.app) else {
            NSWorkspace.shared.open(URL(string: "https://ceestudio.app/vi/pinviet/")!)
            return
        }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }
    @objc private func chooseMode(_ sender: Any?) {
        if let m = tag(sender).flatMap(Mode.init) { switchMode(to: m, client()) }
    }
    @objc private func chooseStyle(_ sender: Any?) {
        if let s = tag(sender).flatMap(Style.init) { style = s }
    }

    /// Đổi kiểu gõ. Đang gõ dở một từ thì mang phím đã gõ sang kiểu mới, khỏi gõ lại.
    private func change(to next: Mode, _ sender: Any!) {
        var keys = ""
        if engine.isComposing {
            keys = engine.commitRaw()
            // Đã chọn một phần chữ Hán, hoặc có dấu tách âm: chèn luôn.
            if !keys.unicodeScalars.allSatisfy({ ("a"..."z").contains($0) }) { insert(keys, sender); keys = "" }
        } else if draft.isEmpty {
            keys = telex.keys
            if next == .pinyin, keys != keys.lowercased() { keys = "" }
        }
        if keys.isEmpty { commitComposition(sender) }
        telex.clear()
        engine.clear()
        latin = false
        candidatePanel.orderOut(nil)
        mode = next
        if next == .pinyin {
            if !keys.isEmpty {
                readContext(sender)
                for c in keys.unicodeScalars { _ = engine.input(c) }
                refresh(sender)
            }
        } else {
            for c in keys.unicodeScalars { _ = telex.input(c) }
            if next == .translate {
                MainActor.assumeIsolated { translator.warmUp() }
                if !keys.isEmpty { refreshDraft(sender) }
            } else if !keys.isEmpty {
                mark(telex.text, sender)
            }
        }
        // Khung ứng viên đã nằm tại con trỏ thì không cần thêm nhãn.
        if candidatePanel.isVisible { badge.orderOut(nil) } else { badge.show(mode, near: caretRect(sender)) { [weak self] in self?.switchMode(to: $0, sender) } }
    }

    private func switchMode(to next: Mode, _ sender: Any!) {
        if next != mode { before = mode }
        change(to: next, sender)
    }

    /// Nhấn rồi nhả nhanh Shift, không kèm phím nào.
    private func shiftTapped(_ event: NSEvent) -> Bool {
        let held = event.modifierFlags.intersection([.shift, .command, .control, .option])
        defer { shiftDown = held == .shift && [56, 60].contains(event.keyCode) ? event.timestamp : nil }
        guard held.isEmpty, let down = shiftDown else { return false }
        return event.timestamp - down < 0.3
    }

    override func handle(_ event: NSEvent!, client sender: Any!) -> Bool {
        guard let event else { return false }
        if event.type == .flagsChanged {
            if shiftTapped(event) {
                if event.keyCode == 60 {
                    lastTap = 0
                    switchMode(to: mode == .translate ? lastMode : .translate, sender)
                    return false
                }
                // Chạm một lần: về kiểu vừa dùng trước đó. Chạm tiếp khi nhãn còn hiện: sang kiểu còn lại.
                if event.timestamp - lastTap < ModeBadge.shown, round.count == Mode.allCases.count {
                    turnAt = (turnAt + 1) % round.count
                } else {
                    round = [mode, lastMode]
                    round += Mode.allCases.filter { !round.contains($0) }
                    turnAt = 1
                }
                lastTap = event.timestamp
                before = round[0]
                change(to: round[turnAt], sender)
            } else if event.modifierFlags.intersection([.shift, .command, .control, .option]).isEmpty {
                // Vừa nhả Shift + mũi tên hoặc Cmd + A.
                selectionMayChange()
            }
            return false
        }
        shiftDown = nil
        guard event.type == .keyDown else { return false }
        if !review.isEmpty || !undo.isEmpty, reviewKey(event, sender) { return true }
        badge.orderOut(nil)
        let shortcut = !event.modifierFlags.intersection([.command, .control, .option]).isEmpty
        lastTap = 0
        if mode == .telex { return handleTelex(event, shortcut, sender) }
        if mode == .translate { return handleTranslate(event, shortcut, sender) }
        guard !shortcut else { return false }
        let predicting = !engine.isComposing && candidatePanel.isVisible
        let last = accepted
        accepted = nil
        if event.keyCode == 51, !engine.isComposing, let last, removeBeforeCaret(last, sender) { return true }
        // Tiếng Trung không có dấu cách, nên dấu cách nhận luôn từ đang đoán.
        if predicting, event.keyCode == 48 || event.keyCode == 49 {
            accepted = candidates.indices.contains(highlighted) ? candidates[highlighted].text : nil
            return pick(highlighted, sender)
        }
        guard engine.isComposing else { return start(event, sender) }

        switch event.keyCode {
        case 51: _ = engine.backspace()
        case 53:
            if latin { engine.clear() } else { latin = true }
        case 36, 76:
            commitComposition(sender)
            return true
        case 49, 48: return pick(highlighted, sender)
        case 123: return move(-1, sender)
        case 124: return move(1, sender)
        case 125: return down(sender)
        case 126: return up(sender)
        default:
            guard let s = event.characters, let c = s.unicodeScalars.first else { return true }
            if let n = Int(s), n >= 1 {
                let model = candidatePanel.model
                return pick((model.expanded ? (model.page ?? 0) * pageSize : 0) + n - 1, sender)
            }
            if !engine.input(c) {
                // Dấu câu: chèn ô đang chọn rồi tới dấu.
                commitComposition(sender)
                insert(chinesePunctuation[s] ?? s, sender)
                candidatePanel.orderOut(nil)
                if ".?!".contains(s) { reviewTyped(sender) }
                return true
            }
        }
        refresh(sender)
        return true
    }

    private func handleTelex(_ event: NSEvent, _ shortcut: Bool, _ sender: Any!) -> Bool {
        if !shortcut {
            if event.keyCode == 51, telex.backspace() { mark(telex.text, sender); return true }
            if let c = event.characters?.unicodeScalars.first, telex.input(c) { mark(telex.text, sender); return true }
        }
        // Phím khác thì chốt từ, rồi để ứng dụng tự xử lý phím đó.
        commitComposition(sender)
        return false
    }

    /// Gõ tiếng Việt cả câu, chữ Hán hiện ngay phía trên; Enter hoặc dấu cuối câu để chèn.
    private func handleTranslate(_ event: NSEvent, _ shortcut: Bool, _ sender: Any!) -> Bool {
        if confirming {
            // Esc lúc đang chờ: thôi dịch, trả lại câu tiếng Việt.
            if event.keyCode == 53 { insertVietnamese(sender) } else { early.append(event) }
            return true
        }
        let empty = draft.isEmpty && telex.text.isEmpty
        guard !shortcut else { commitComposition(sender); return false }
        let s = event.characters ?? ""
        let first = s.unicodeScalars.first
        // Chữ Hán không cần dấu cách giữa hai câu.
        let gap = sentenceDone && s == " "
        sentenceDone = false
        if let first, telex.input(first) { refreshDraft(sender); return true }
        if empty { return gap }
        switch event.keyCode {
        case 51:
            if !telex.backspace() { draft.removeLast() }
        case 53:
            insertVietnamese(sender)
            return true
        case 36, 76, 48:
            confirm(sender)
            return true
        case 123: return candidates.isEmpty || move(-1, sender)
        case 124: return candidates.isEmpty || move(1, sender)
        case 125, 126:
            let n = Style.allCases.count
            choose(Style.allCases[(style.rawValue + (event.keyCode == 125 ? 1 : n - 1)) % n], sender)
            return true
        default:
            guard let first, first.value >= 32, first.value < 0xF700 else { return true }
            draft += telex.commit()
            // "3.5" và "10.000" thì chưa phải hết câu.
            let ends = "?!".contains(s) || s == "." && draft.last?.isNumber != true
            draft += s
            if ends { confirm(sender); return true }
        }
        refreshDraft(sender)
        return true
    }

    private func endDraft() {
        draft = ""
        telex.clear()
        confirming = false
        early = []
        fallback = nil
        candidatePanel.model.note = ""
        candidatePanel.model.caption = ""
        candidatePanel.model.style = nil
        MainActor.assumeIsolated { translator.reset() }
    }

    private func insertVietnamese(_ sender: Any!) {
        insert(draft + telex.commit(), sender)
        finishDraft(sender, chinese: false)
    }

    /// Xong một câu: dọn khung, rồi xử lý tiếp các phím đã gõ trong lúc chờ.
    private func finishDraft(_ sender: Any!, chinese: Bool = true) {
        let queued = early
        endDraft()
        sentenceDone = chinese
        candidatePanel.orderOut(nil)
        for e in queued where !handle(e, client: sender) {
            if e.keyCode == 36 || e.keyCode == 76 { insert("\n", sender) } else if let s = e.characters,
                s.unicodeScalars.allSatisfy({ $0.value >= 32 && $0.value < 0xF700 && $0.value != 127 }) { insert(s, sender) }
        }
    }

    private func confirm(_ sender: Any!) {
        if highlighted > 0, let text = engine.select(highlighted) {
            insert(text, sender)
            return finishDraft(sender)
        }
        if let fallback, fallback.source == sentence {
            insert(fallback.text, sender)
            return finishDraft(sender)
        }
        confirming = true
        MainActor.assumeIsolated {
            if translator.source == sentence { showTranslation(sender) } else { refreshDraft(sender) }
        }
    }

    private func refreshDraft(_ sender: Any!) {
        let text = draft + telex.text
        mark(text, sender)
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else {
            endDraft()
            candidatePanel.orderOut(nil)
            return
        }
        let model = candidatePanel.model
        MainActor.assumeIsolated {
            translator.onChange = { [weak self] in self?.showTranslation(sender) }
            translator.onFailure = { [weak self] in self?.translationFailed($0, sender) }
            translator.request(sentence)
        }
        if candidates.isEmpty || !candidatePanel.isVisible {
            candidates = []
            model.candidates = []
            model.caption = ""
            model.note = "Đang dịch…"
        }
        // Dịch lâu thì đưa tạm bản ghép từ từ điển, khỏi nhìn khung trống.
        let now = sentence
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
            guard let self, mode == .translate, sentence == now, !confirming, candidates.isEmpty,
                  MainActor.assumeIsolated({ translator.source }) != now, let text = engine.draft(now) else { return }
            show(engine.annotate(text, query: nil, limit: 0), sender)
            candidatePanel.model.caption = "Đang dịch, tạm ghép từ từ điển"
            candidatePanel.place()
        }
        candidatePanel.show(near: caretRect(sender))
    }

    private func showTranslation(_ sender: Any!) {
        let (source, result) = MainActor.assumeIsolated { (translator.source, translator.result) }
        guard mode == .translate, !source.isEmpty, source == sentence else { return }
        // Từ hoặc cụm ngắn thì kèm các cách nói khác trong từ điển.
        let short = source.split(separator: " ").count <= 3 && !confirming
        let text = engine.restyle(result, style), key = "\(style.rawValue)\(result)"
        fallback = nil
        show(engine.annotate(text, variant: confirming || variants[key] == text ? nil : variants[key],
                             query: short ? source : nil, limit: 6), sender)
        candidatePanel.model.style = style
        candidatePanel.model.onStyle = { [weak self] in self?.choose($0, sender) }
        candidatePanel.place()
        guard confirming else { suggest(result, key, short, sender); return }
        if let text = engine.select(0) { insert(text, sender) }
        finishDraft(sender)
    }

    private func translationFailed(_ why: Translator.Failure, _ sender: Any!) {
        guard mode == .translate, !sentence.isEmpty else { return }
        // Đã gõ tiếp câu sau: giữ câu tiếng Việt, đừng làm mất chữ nào.
        if confirming, !early.isEmpty { return insertVietnamese(sender) }
        confirming = false
        if let text = engine.draft(sentence) {
            fallback = (sentence, text)
            show(engine.annotate(text, query: nil, limit: 0), sender)
            candidatePanel.model.caption = (why == .missingLanguages ? "Chưa có gói dịch" : "Máy chưa dịch được")
                + ", đây là bản ghép từ từ điển, chưa chuẩn ngữ pháp. Enter để dùng, Esc giữ tiếng Việt."
            candidatePanel.place()
            return
        }
        candidates = []
        candidatePanel.model.caption = ""
        candidatePanel.model.candidates = []
        candidatePanel.model.note = switch why {
        case .missingLanguages:
            "Chưa có gói dịch. Vào Cài đặt hệ thống > Cài đặt chung > Ngôn ngữ & Vùng > Ngôn ngữ dịch, tải tiếng Việt và tiếng Trung."
        case .unsupported: "Kiểu gõ dịch cần macOS 26 trở lên. Bấm Esc để giữ câu tiếng Việt."
        case .failed: "Chưa dịch được câu này. Gõ tiếp để thử lại, hoặc bấm Esc để giữ câu tiếng Việt."
        }
        candidatePanel.show(near: caretRect(sender))
    }

    private func choose(_ next: Style, _ sender: Any!) {
        style = next
        showTranslation(sender)
    }

    /// Ngừng gõ một lúc thì hỏi AI thêm một cách viết. Câu chính không đổi, chỉ thêm lựa chọn.
    private func suggest(_ result: String, _ key: String, _ short: Bool, _ sender: Any!) {
        guard Prefs.on(.ai), style != .standard, !short, variants[key] == nil else { return }
        let source = sentence, chosen = style
        MainActor.assumeIsolated {
            _ = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 500_000_000)
                guard let self, sentence == source, style == chosen, !confirming else { return }
                guard let text = await Writer.rewrite(result, chosen) else { return }
                if variants.count > 100 { variants.removeAll() }
                variants[key] = text
                // Đang xem ô khác hoặc đã gõ tiếp thì đừng xáo danh sách.
                if sentence == source, style == chosen, !confirming, highlighted == 0 { showTranslation(sender) }
            }
        }
    }

    // MARK: Chấm đoạn bôi đen

    private func selectionMayChange() {
        // Ứng dụng cần một nhịp để cập nhật vùng chọn.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            guard let self, Self.active === self, Prefs.on(.reviewSelection) else { return }
            reviewSelection(client())
        }
    }

    func reviewSelection(_ sender: Any!) {
        guard !engine.isComposing, telex.text.isEmpty, draft.isEmpty, let client = sender as? IMKTextInput else { return }
        let range = client.selectedRange()
        guard range.location != NSNotFound, (2...3000).contains(range.length),
              let text = client.attributedSubstring(from: range)?.string, text.utf16.count == range.length,
              text.unicodeScalars.lazy.filter({ (0x4E00...0x9FFF).contains($0.value) }).prefix(2).count == 2
        else { return closeReview() }
        var at = range.location
        review = engine.check(text).compactMap { c in
            defer { at += c.text.utf16.count }
            // Bỏ câu không có chữ Hán.
            return c.pinyin.isEmpty ? nil : ReviewItem(check: c, range: NSRange(location: at, length: c.text.utf16.count))
        }
        guard !review.isEmpty else { return closeReview() }
        typedReview = false
        noteMistakes()
        showReview(review.firstIndex { $0.fixed != nil } ?? 0, client)
    }

    private func noteMistakes() {
        for c in review.map(\.check) where c.wrong && Self.noted.insert(c.text).inserted {
            c.reason.components(separatedBy: "; ").forEach(engine.noteMistake)
        }
    }

    /// Vừa gõ xong một câu: chấm đúng câu đó, chỉ hiện khung khi có lỗi chắc chắn.
    private func reviewTyped(_ sender: Any!) {
        guard Prefs.on(.reviewTyped), let client = sender as? IMKTextInput else { return }
        // Chờ ứng dụng nhận xong chữ vừa chèn.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self, !engine.isComposing, review.isEmpty, mode == .pinyin else { return }
            let caret = client.selectedRange()
            guard caret.location != NSNotFound, caret.location > 1, caret.length == 0 else { return }
            let from = max(0, caret.location - 120)
            guard let text = client.attributedSubstring(from: NSRange(location: from, length: caret.location - from))?.string,
                  text.utf16.count == caret.location - from, let c = engine.check(text).last, c.wrong else { return }
            let n = c.text.utf16.count
            review = [ReviewItem(check: c, range: NSRange(location: caret.location - n, length: n))]
            typedReview = true
            noteMistakes()
            showReview(0, client)
        }
    }

    private func showReview(_ i: Int, _ client: IMKTextInput) {
        reviewAt = i
        let item = review[i], model = candidatePanel.model
        let times = item.check.reason.components(separatedBy: "; ").compactMap { engine.mistakes[$0] }.max() ?? 0
        candidates = []
        model.candidates = []
        model.note = ""
        model.caption = ""
        model.review = ReviewPage(item: item, index: i, total: review.count,
                                  wrong: review.filter { $0.fixed != nil }.count, times: times, typed: typedReview,
                                  pinyin: engine.pinyin(item.fixed ?? item.check.text))
        reviewTurn += 1
        undo = []
        model.onFix = { [weak self] in self?.applyFix(client) }
        model.onFixAll = { [weak self] in self?.applyFix(client, all: true) }
        model.onTurn = { [weak self] in self?.turn($0, client) }
        var place = NSRect.zero
        var actual = NSRange()
        place = client.firstRect(forCharacterRange: item.range, actualRange: &actual)
        if place == .zero { place = caretRect(client) }
        guard place != .zero else { return closeReview() }
        candidatePanel.show(near: place)
        guard Prefs.on(.ai), item.fixed == nil, !item.asked else { return }
        review[i].asked = true
        let text = item.check.text.trimmingCharacters(in: .whitespacesAndNewlines)
        MainActor.assumeIsolated {
            _ = Task { @MainActor [weak self] in
                guard let better = await Writer.correct(text), let self, review.indices.contains(i),
                      review[i].range == item.range, review[i].check.text == item.check.text else { return }
                review[i].ai = item.check.text.replacingOccurrences(of: text, with: better)
                if reviewAt == i { showReview(i, client) }
            }
        }
    }

    private func turn(_ d: Int, _ client: IMKTextInput) {
        if review.indices.contains(reviewAt + d) { showReview(reviewAt + d, client) }
    }

    private func closeReview() {
        guard !review.isEmpty || !undo.isEmpty else { return }
        reviewTurn += 1
        learnFixed()
        review = []
        candidatePanel.model.review = nil
        candidatePanel.orderOut(nil)
    }

    private func reviewKey(_ event: NSEvent, _ sender: Any!) -> Bool {
        let held = event.modifierFlags.intersection([.command, .control, .option, .shift])
        if let client = sender as? IMKTextInput, held.isEmpty || held == .shift {
            let enter = event.keyCode == 36 || event.keyCode == 76
            if !undo.isEmpty {
                // Đang xem kết quả: Enter sang câu kế, phím khác thì đóng khung và gõ tiếp như thường.
                if event.keyCode == 53 { closeReview(); return true }
                if enter, held.isEmpty, nextWrong() != nil { advance(client); return true }
            } else if review.indices.contains(reviewAt) {
                let fixable = review[reviewAt].fixed != nil
                switch event.keyCode {
                case 53 where held.isEmpty: closeReview(); return true
                case 48 where held.isEmpty && fixable: applyFix(client); return true
                case _ where enter && fixable && !typedReview:
                    applyFix(client, all: held == .shift)
                    return true
                case 123 where held.isEmpty && review.count > 1: turn(-1, client); return true
                case 124 where held.isEmpty && review.count > 1: turn(1, client); return true
                default: break
                }
            }
        }
        closeReview()
        return false
    }

    /// Câu còn cần sửa, tính từ chỗ đang đứng rồi vòng lại đầu.
    private func nextWrong() -> Int? {
        review.indices.first { $0 >= reviewAt && review[$0].fixed != nil } ?? review.firstIndex { $0.fixed != nil }
    }

    private func advance(_ client: IMKTextInput) {
        guard let next = nextWrong() else { return closeReview() }
        learnFixed()
        showReview(next, client)
    }

    /// Chỉ học câu đã sửa khi người dùng không hoàn tác.
    private func learnFixed() {
        undo.forEach { engine.learn($0.new) }
        undo = []
    }

    /// Thay câu đang xem (hoặc mọi câu sai), rồi cho thấy đã đổi những gì.
    private func applyFix(_ client: IMKTextInput, all: Bool = false) {
        if !undo.isEmpty { return advance(client) }
        guard review.indices.contains(reviewAt) else { return }
        let first = review[reviewAt].range
        var done: [Fixed] = []
        for i in all ? Array(review.indices) : [reviewAt] {
            guard let fixed = review[i].fixed else { continue }
            let item = review[i]
            // Văn bản đã đổi từ lúc chấm thì không thay bừa.
            guard client.attributedSubstring(from: item.range)?.string == item.check.text else { break }
            client.insertText(fixed, replacementRange: item.range)
            let n = fixed.utf16.count
            undo.append((NSRange(location: item.range.location, length: n), item.check.text, fixed))
            for j in review.indices where j > i { review[j].range.location += n - item.range.length }
            let old = item.check.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let new = fixed.trimmingCharacters(in: .whitespacesAndNewlines)
            done.append(Fixed(old: old, new: new, change: engine.changes(old, new),
                              reason: item.check.wrong ? item.check.body : "AI gợi ý, bạn nên xem lại."))
        }
        guard !done.isEmpty else { return closeReview() }
        if all { review.removeAll { $0.fixed != nil } } else { review.remove(at: reviewAt) }
        let left = review.filter { $0.fixed != nil }.count, model = candidatePanel.model
        let shown = ReviewItem(check: Check(text: "", fixed: "", reason: "", body: "", before: "", pinyin: "", gloss: ""), range: first)
        model.review = ReviewPage(item: shown, index: 0, total: review.count, wrong: left, times: 0, done: done)
        model.onUndo = { [weak self] in self?.undoFix(client) }
        candidatePanel.place()
        DispatchQueue.main.async { candidatePanel.place() }
        // Đủ lâu để đọc, rồi tự sang câu kế hoặc tự đóng.
        reviewTurn += 1
        let turn = reviewTurn
        DispatchQueue.main.asyncAfter(deadline: .now() + (left > 0 ? 3.5 : 6)) { [weak self] in
            if let self, reviewTurn == turn, !undo.isEmpty { advance(client) }
        }
    }

    private func undoFix(_ client: IMKTextInput) {
        // Từ cuối lên đầu để vị trí các câu trước không xê dịch.
        for u in undo.reversed() where client.attributedSubstring(from: u.range)?.string == u.new {
            client.insertText(u.old, replacementRange: u.range)
        }
        undo = []
        review = []
        reviewTurn += 1
        candidatePanel.model.review = nil
        candidatePanel.orderOut(nil)
    }

    private func start(_ event: NSEvent, _ sender: Any!) -> Bool {
        candidatePanel.orderOut(nil)
        guard let s = event.characters, let c = s.unicodeScalars.first else { return false }
        if let mark = chinesePunctuation[s] {
            insert(mark, sender)
            if ".?!".contains(s) { reviewTyped(sender) }
            return true
        }
        // Chữ hoa đi thẳng, để gõ tên riêng Latin.
        guard ("a"..."z").contains(c) else { return false }
        readContext(sender)
        guard engine.input(c) else { return false }
        refresh(sender)
        return true
    }

    private func readContext(_ sender: Any!) {
        guard let client = sender as? IMKTextInput else { return }
        let caret = client.selectedRange().location
        guard caret != NSNotFound, caret > 0 else { engine.setContext(""); return }
        let start = max(0, caret - 40)
        let before = client.attributedSubstring(from: NSRange(location: start, length: caret - start))
        engine.setContext(before?.string ?? "")
    }

    private func pick(_ i: Int, _ sender: Any!) -> Bool {
        guard candidates.indices.contains(i) else { return true }
        if let text = engine.select(i) { insert(text, sender) }
        refresh(sender)
        return true
    }

    /// ↓ mở ma trận đầy đủ, ↑ ở hàng đầu thì thu về một dòng.
    private func down(_ sender: Any!) -> Bool {
        guard !candidatePanel.model.expanded else { return move(gridColumns, sender) }
        candidatePanel.model.page = highlighted / pageSize
        candidatePanel.model.expanded = true
        candidatePanel.place()
        return true
    }

    private func up(_ sender: Any!) -> Bool {
        guard candidatePanel.model.expanded, highlighted < gridColumns else {
            return candidatePanel.model.expanded ? move(-gridColumns, sender) : true
        }
        candidatePanel.model.expanded = false
        candidatePanel.place()
        return true
    }

    /// Xoá `text` ngay trước con trỏ nếu ứng dụng cho biết đúng là nó nằm ở đó.
    private func removeBeforeCaret(_ text: String, _ sender: Any!) -> Bool {
        guard let client = sender as? IMKTextInput else { return false }
        let caret = client.selectedRange(), n = text.utf16.count
        guard caret.location != NSNotFound, caret.length == 0, caret.location >= n else { return false }
        let range = NSRange(location: caret.location - n, length: n)
        guard client.attributedSubstring(from: range)?.string == text else { return false }
        client.insertText("", replacementRange: range)
        candidatePanel.orderOut(nil)
        return true
    }

    private func move(_ d: Int, _ sender: Any!) -> Bool {
        let next = highlighted + d
        guard candidates.indices.contains(next) else { return true }
        highlighted = next
        candidatePanel.model.highlighted = next
        candidatePanel.model.tips = engine.tips(next)
        latin = false
        if mode == .pinyin { mark(engine.live(next), sender) }
        candidatePanel.place()
        return true
    }

    private func insert(_ text: String, _ sender: Any!) {
        (sender as? IMKTextInput)?.insertText(text, replacementRange: none)
    }

    /// Vẽ lại phần gạch chân (chữ Hán hiện thẳng khi đã chắc) và bảng ứng viên. Khi vừa chèn xong, bảng hiện từ đoán tiếp.
    private func refresh(_ sender: Any!) {
        let state = engine.state(limit: engine.isComposing ? pageSize * 4 : gridColumns)
        if !engine.isComposing { latin = false }
        mark(latin || !engine.isComposing ? state.preedit : engine.live(0), sender)
        show(state.candidates, sender)
    }

    private func show(_ list: [Candidate], _ sender: Any!) {
        candidates = list
        highlighted = 0
        guard !list.isEmpty else { candidatePanel.orderOut(nil); return }
        candidatePanel.model.note = ""
        candidatePanel.model.caption = ""
        candidatePanel.model.style = nil
        candidatePanel.model.candidates = candidates
        candidatePanel.model.highlighted = 0
        candidatePanel.model.tips = engine.tips(0)
        candidatePanel.model.onPick = { [weak self] i in
            guard let self else { return }
            guard mode == .translate else { _ = pick(i, sender); return }
            highlighted = i
            confirm(sender)
        }
        candidatePanel.model.page = 0
        candidatePanel.model.expanded = false
        candidatePanel.model.revision += 1
        candidatePanel.show(near: caretRect(sender))
    }

    private func mark(_ text: String, _ sender: Any!) {
        (sender as? IMKTextInput)?.setMarkedText(
            NSAttributedString(string: text, attributes: [.underlineStyle: NSUnderlineStyle.single.rawValue]),
            selectionRange: NSRange(location: text.utf16.count, length: 0), replacementRange: none)
    }

    private func caretRect(_ sender: Any!) -> NSRect {
        var caret = NSRect.zero
        (sender as? IMKTextInput)?.attributes(forCharacterIndex: 0, lineHeightRectangle: &caret)
        return caret
    }
}
