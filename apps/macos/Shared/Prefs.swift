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
        /// Bàn phím ảo. `sound`: 0 tắt, 1 hệ thống, 2 êm, 3 cơ. `release`: nhả tay mới nhận chữ.
        /// `hold`, `again`, `bounce` tính bằng mili giây: giữ phím, xoá liên tục, bỏ qua chạm đúp.
        /// `slide`: tốc độ dời con trỏ, `height`: chiều cao, phần trăm.
        case sound, release, hold, again, bounce, slide, height
    }

    static let defaults: [String: Any] = [
        "guess": true, "fuzzy": true, "traditional": false, "reviewSelection": true, "reviewTyped": true,
        "ai": true, "motion": 2, "size": 100,
        "sound": 1, "release": false, "hold": 400, "again": 75, "bounce": 0, "slide": 100, "height": 100,
    ]
    static func on(_ k: Key) -> Bool { store.object(forKey: k.rawValue) as? Bool ?? defaults[k.rawValue] as? Bool ?? false }
    static func number(_ k: Key) -> Int { store.object(forKey: k.rawValue) as? Int ?? defaults[k.rawValue] as? Int ?? 0 }
}
