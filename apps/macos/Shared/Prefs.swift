import Foundation

/// Tuỳ chỉnh dùng chung: app Tuỳ chỉnh ghi, bộ gõ đọc.
enum Prefs {
    static let inputMethod = "org.pinviet.inputmethod.PinViet", app = "org.pinviet.PinViet"
    static let changed = Notification.Name("org.pinviet.tuy-chinh")
    static let store = Bundle.main.bundleIdentifier == app ? UserDefaults(suiteName: inputMethod)! : .standard

    enum Key: String {
        case mode, style
        /// Đoán từ kế tiếp; bỏ qua lẫn z/zh, c/ch, s/sh; chữ phồn thể.
        case guess, fuzzy, traditional
        /// Chấm khi bôi đen; chấm ngay khi gõ xong câu; gợi ý của Apple Intelligence.
        case reviewSelection, reviewTyped, ai
        /// Hoạt ảnh: 0 tắt, 1 nhẹ, 2 mạnh.
        case motion
        /// Cỡ khung gợi ý, phần trăm.
        case size
    }

    static let defaults: [String: Any] = [
        "guess": true, "fuzzy": true, "traditional": false, "reviewSelection": true, "reviewTyped": true,
        "ai": true, "motion": 2, "size": 100,
    ]
    static func on(_ k: Key) -> Bool { store.object(forKey: k.rawValue) as? Bool ?? defaults[k.rawValue] as? Bool ?? false }
    static func number(_ k: Key) -> Int { store.object(forKey: k.rawValue) as? Int ?? defaults[k.rawValue] as? Int ?? 0 }
}
