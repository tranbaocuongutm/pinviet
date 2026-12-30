import Foundation

let chinesePunctuation: [String: String] = [
    ",": "，", ".": "。", "?": "？", "!": "！", ":": "：", ";": "；", "(": "（", ")": "）", "\\": "、",
]

struct Candidate: Decodable, Identifiable {
    let text, pinyin, hanviet, gloss, kind: String
    var id: String { text }
}
struct EngineState: Decodable { let preedit: String; let candidates: [Candidate] }
struct Tip: Decodable { let kind, title, body, example, pinyin: String }
struct Tips: Decodable { let typing, structure: String; let tips: [Tip] }

struct Check: Decodable {
    /// `before`: pinyin của câu gốc, `pinyin`: của câu đã sửa.
    let text, fixed, reason, body, before, pinyin, gloss: String
    var wrong: Bool { text != fixed }
}

/// Câu đã đổi thế nào: chữ nào đi đâu, và từng việc bằng lời.
struct Change: Decodable {
    let map, over, was, now, changes: String
    var from: [Int] { map.split(separator: ",").compactMap { Int($0) } }
    /// Chữ mới thay cho chữ cũ thứ mấy, -1 là không thay chữ nào.
    var replaced: [Int] { over.split(separator: ",").compactMap { Int($0) } }
    /// Pinyin từng chữ của câu cũ và câu mới.
    var pinyin: (old: [String], new: [String]) { (was.components(separatedBy: ","), now.components(separatedBy: ",")) }
    var notes: [String] { changes.split(separator: "\n").map(String.init) }
}

struct Known: Decodable { let text, pinyin, gloss, count: String }

enum Style: Int, CaseIterable {
    case standard, casual, polite, business
    var title: String {
        switch self {
        case .standard: "Chuẩn"
        case .casual: "Thân mật"
        case .polite: "Lịch sự"
        case .business: "Công việc"
        }
    }
}

/// Bọc C ABI của lõi Rust. Tạo ở luồng nào cũng được, sau đó chỉ dùng trên luồng chính.
final class Engine {
    private let raw: OpaquePointer
    /// Nơi có dict.txt; app Tuỳ chỉnh đọc nhờ của bộ gõ nằm bên trong nó.
    static var bundle = Bundle.main
    static let folder: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PinViet")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()
    static let learnedURL = folder.appendingPathComponent("learned.txt")
    /// Từ riêng của người dùng, cùng định dạng với data/seed.txt.
    static let userURL = folder.appendingPathComponent("tu-rieng.txt")

    init() {
        let user = (try? String(contentsOf: Self.userURL, encoding: .utf8)) ?? ""
        raw = Self.bundle.path(forResource: "dict", ofType: "txt").flatMap { pv_open($0, user) }
            ?? pv_new(nil, user)
        if let saved = try? String(contentsOf: Self.learnedURL, encoding: .utf8) {
            pv_import_learned(raw, saved)
        }
    }
    deinit { pv_free(raw) }

    private func take(_ p: UnsafeMutablePointer<CChar>?) -> String? {
        guard let p else { return nil }
        defer { pv_string_free(p) }
        return String(cString: p)
    }
    private func decode<T: Decodable>(_ p: UnsafeMutablePointer<CChar>?) -> T? {
        take(p).flatMap { try? JSONDecoder().decode(T.self, from: Data($0.utf8)) }
    }

    var isComposing: Bool { pv_is_composing(raw) }
    func input(_ c: Unicode.Scalar) -> Bool { pv_input(raw, c.value) }
    func backspace() -> Bool { pv_backspace(raw) }
    func clear() { pv_clear(raw) }
    func setContext(_ s: String) { pv_set_context(raw, s) }
    func state(limit: Int) -> EngineState { decode(pv_state(raw, limit)) ?? EngineState(preedit: "", candidates: []) }
    /// Chú thích câu dịch, kèm các từ tra được từ `query`.
    func annotate(_ chinese: String, variant: String? = nil, query: String?, limit: Int) -> [Candidate] {
        decode(pv_annotate(raw, chinese, variant, query, limit)) ?? []
    }
    func restyle(_ text: String, _ style: Style) -> String { take(pv_restyle(text, style.rawValue)) ?? text }
    /// Bản nháp ghép từ từ điển, khi máy không dịch được.
    func draft(_ vietnamese: String) -> String? { take(pv_draft(raw, vietnamese)) }
    /// Chấm đoạn văn theo từng câu.
    func check(_ text: String) -> [Check] { decode(pv_check(raw, text)) ?? [] }
    func changes(_ old: String, _ new: String) -> Change {
        decode(pv_changes(raw, old, new)) ?? Change(map: "", over: "", was: "", now: "", changes: "")
    }
    func pinyin(_ text: String) -> String { changes(text, text).pinyin.new.filter { !$0.isEmpty }.joined(separator: " ") }
    func setOptions(traditional: Bool, fuzzy: Bool) { pv_set_options(raw, traditional, fuzzy) }
    /// Từ đã gõ nhiều nhất.
    func known(_ limit: Int) -> [Known] { decode(pv_review(raw, limit)) ?? [] }
    /// Học một câu người dùng đã nhận là đúng.
    func learn(_ text: String) {
        pv_learn(raw, text)
        save()
    }
    static let mistakesURL = folder.appendingPathComponent("loi-hay-gap.json")
    /// Số lần gặp mỗi loại lỗi, chỉ lưu trên máy.
    private(set) lazy var mistakes: [String: Int] =
        (try? JSONDecoder().decode([String: Int].self, from: Data(contentsOf: Self.mistakesURL))) ?? [:]
    func noteMistake(_ reason: String) {
        mistakes[reason, default: 0] += 1
        try? JSONEncoder().encode(mistakes).write(to: Self.mistakesURL, options: .atomic)
    }
    func tips(_ i: Int) -> Tips { decode(pv_tips(raw, i, 1)) ?? Tips(typing: "", structure: "", tips: []) }
    func commitRaw() -> String { take(pv_commit_raw(raw)) ?? "" }

    func setExtend(_ on: Bool) { pv_set_extend(raw, on) }
    /// Chữ hiện tại con trỏ khi gõ liền mạch.
    func live(_ i: Int) -> String { take(pv_live(raw, i)) ?? "" }
    func commitLive(_ i: Int) -> String {
        defer { save() }
        return take(pv_commit_live(raw, i)) ?? ""
    }

    func select(_ i: Int) -> String? {
        guard let text = take(pv_select(raw, i)) else { return nil }
        save()
        return text
    }

    private func save() {
        if let learned = take(pv_export_learned(raw)) {
            try? learned.write(to: Self.learnedURL, atomically: true, encoding: .utf8)
        }
    }
}

/// Gõ tiếng Việt kiểu Telex. Chỉ dùng trên luồng chính.
final class Telex {
    private let raw = pv_telex_new()!
    deinit { pv_telex_free(raw) }

    private func take(_ p: UnsafeMutablePointer<CChar>?) -> String {
        guard let p else { return "" }
        defer { pv_string_free(p) }
        return String(cString: p)
    }

    var text: String { take(pv_telex_text(raw)) }
    var keys: String { take(pv_telex_raw(raw)) }
    func input(_ c: Unicode.Scalar) -> Bool { pv_telex_input(raw, c.value) }
    func backspace() -> Bool { pv_telex_backspace(raw) }
    func clear() { pv_telex_clear(raw) }
    func commit() -> String { take(pv_telex_commit(raw)) }
}
