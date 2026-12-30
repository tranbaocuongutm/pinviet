import AppKit
import Carbon

/// Cài, bật và kiểm tra bộ gõ. Bản bộ gõ nằm sẵn bên trong app này.
@MainActor
final class Installer: ObservableObject {
    enum State: Equatable { case waiting, running, good, bad(String) }
    enum Step: String, CaseIterable, Identifiable {
        case file = "Bộ gõ đã nằm trên máy"
        case fresh = "Đúng phiên bản mới nhất đi kèm app"
        case allowed = "Không bị macOS chặn"
        case dictionary = "Từ điển đầy đủ"
        case words = "Từ riêng viết đúng"
        case registered = "macOS đã nhận ra bộ gõ"
        case enabled = "Có trong danh sách nguồn nhập"
        var id: String { rawValue }
    }

    @Published var steps: [Step: State] = [:]
    @Published var busy = false
    @Published var message = ""
    /// Đã có bản cài hay chưa, để màn Bắt đầu ghi đúng nút.
    @Published var installed = false

    static let packed = Bundle.main.resourceURL!.appendingPathComponent("BoGo/PinViet.app")
    var folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Input Methods")
    /// false khi thử tự động: không đụng tới danh sách nguồn nhập của máy.
    var live = true
    var target: URL { folder.appendingPathComponent("PinViet.app") }
    private let files = FileManager.default

    var ready: Bool { Step.allCases.allSatisfy { steps[$0] == .good } }

    // MARK: Kiểm tra

    /// Chạy lần lượt từng mục. `repair`: mục nào hỏng thì sửa rồi kiểm lại.
    func check(repair: Bool = false) async {
        guard !busy else { return }
        busy = true
        message = ""
        defer { busy = false }
        for s in Step.allCases { steps[s] = .waiting }
        for s in Step.allCases {
            steps[s] = .running
            try? await Task.sleep(nanoseconds: 140_000_000)
            var now = problem(s)
            if repair, now != nil {
                do { try await fix(s); now = problem(s) } catch { now = error.localizedDescription }
            }
            steps[s] = now.map(State.bad) ?? .good
        }
        installed = files.fileExists(atPath: target.path)
    }

    private func problem(_ s: Step) -> String? {
        let there = files.fileExists(atPath: target.path)
        switch s {
        case .file:
            if !there { return "Chưa cài." }
            return Self.intact(target) ? nil : "Tệp bị hỏng hoặc đã bị sửa."
        case .fresh:
            guard there else { return "Chưa cài." }
            return Self.fingerprint(target) == Self.fingerprint(Self.packed) ? nil : "Đang cài bản khác với bản trong app này."
        case .allowed:
            return there && getxattr(target.path, "com.apple.quarantine", nil, 0, 0, 0) >= 0
                ? "macOS còn đánh dấu là tệp tải từ mạng." : nil
        case .dictionary:
            let size = (try? files.attributesOfItem(atPath: target.appendingPathComponent("Contents/Resources/dict.txt").path)[.size] as? Int) ?? 0
            return size > 1_000_000 ? nil : "Thiếu tệp từ điển."
        case .words:
            let bad = Words.broken()
            return bad.isEmpty ? nil : "Dòng viết sai: " + bad.prefix(3).joined(separator: ", ")
        case .registered: return !live || source() != nil ? nil : "macOS chưa thấy PinViet. Đăng xuất rồi đăng nhập lại là được."
        case .enabled: return !live || flag(source(), kTISPropertyInputSourceIsEnabled) ? nil : "Chưa bật trong Cài đặt hệ thống > Bàn phím."
        }
    }

    private func fix(_ s: Step) async throws {
        switch s {
        case .file, .fresh, .dictionary: try place()
        case .allowed: Self.unquarantine(target)
        case .words: Words.dropBroken()
        case .registered:
            TISRegisterInputSource(target as CFURL)
            try? await Task.sleep(nanoseconds: 600_000_000)
        case .enabled:
            if let s = source() { TISEnableInputSource(s) }
            try? await Task.sleep(nanoseconds: 600_000_000)
        }
    }

    // MARK: Cài và gỡ

    func install() async {
        await check(repair: true)
        guard installed else { message = "Chưa cài được. Xem mục báo đỏ bên dưới."; return }
        keepApp()
        if ready, live, let s = source() { TISSelectInputSource(s) }
        message = ready ? "Xong. PinViet đã sẵn sàng, gõ thử ở ô bên dưới." : "Đã cài, còn một bước bên dưới cần bạn làm."
    }

    private func place() throws {
        guard Self.intact(Self.packed) else { throw Trouble("Bộ gõ trong app này bị hỏng. Hãy tải lại PinViet.") }
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        let fresh = folder.appendingPathComponent(".PinViet-moi.app")
        try? files.removeItem(at: fresh)
        try files.copyItem(at: Self.packed, to: fresh)
        Self.unquarantine(fresh)
        // Đổi cả thư mục một lần, nên bản đang chạy không bao giờ thấy tệp dở dang.
        if files.fileExists(atPath: target.path) {
            _ = try files.replaceItemAt(target, withItemAt: fresh)
        } else {
            try files.moveItem(at: fresh, to: target)
        }
        restart()
    }

    /// Bản đang chạy tắt đi, macOS tự mở bản mới khi gõ tiếp.
    private func restart() {
        guard live else { return }
        NSRunningApplication.runningApplications(withBundleIdentifier: Prefs.inputMethod).forEach { $0.forceTerminate() }
    }

    /// Giữ app này trong Ứng dụng, để menu của bộ gõ mở lại được.
    private func keepApp() {
        let here = Bundle.main.bundleURL
        let mine = files.homeDirectoryForCurrentUser.appendingPathComponent("Applications")
        guard live, !here.path.hasPrefix("/Applications/"), !here.path.hasPrefix(mine.path) else { return }
        let place = files.isWritableFile(atPath: "/Applications") ? URL(fileURLWithPath: "/Applications") : mine
        let to = place.appendingPathComponent("PinViet.app")
        // Không đè lên ứng dụng khác trùng tên.
        if files.fileExists(atPath: to.path) {
            guard Bundle(url: to)?.bundleIdentifier == Prefs.app else { return }
            try? files.removeItem(at: to)
        }
        try? files.createDirectory(at: place, withIntermediateDirectories: true)
        if (try? files.copyItem(at: here, to: to)) != nil { Self.unquarantine(to) }
    }

    func uninstall() async {
        if live, let s = source() { TISDisableInputSource(s) }
        restart()
        do { try files.trashItem(at: target, resultingItemURL: nil) } catch { message = error.localizedDescription; return }
        await check()
        message = "Đã gỡ bộ gõ. Từ riêng và dữ liệu đã học vẫn còn."
    }

    // MARK: Công cụ

    private func source() -> TISInputSource? {
        let filter = [kTISPropertyBundleID as String: Prefs.inputMethod] as CFDictionary
        let list = TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource]
        return list?.first { flag($0, kTISPropertyInputSourceIsSelectCapable) } ?? list?.first
    }
    private func flag(_ s: TISInputSource?, _ key: CFString) -> Bool {
        guard let s, let p = TISGetInputSourceProperty(s, key) else { return false }
        return CFBooleanGetValue(Unmanaged<CFBoolean>.fromOpaque(p).takeUnretainedValue())
    }
    private static func intact(_ url: URL) -> Bool {
        var code: SecStaticCode?
        return SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess && code != nil
            && SecStaticCodeCheckValidity(code!, SecCSFlags(rawValue: kSecCSCheckAllArchitectures), nil) == errSecSuccess
    }
    /// Dấu vân tay chữ ký: khác một byte là khác.
    private static func fingerprint(_ url: URL) -> Data? {
        var code: SecStaticCode?, info: CFDictionary?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code,
              SecCodeCopySigningInformation(code, [], &info) == errSecSuccess else { return nil }
        return (info as? [String: Any])?[kSecCodeInfoUnique as String] as? Data
    }
    private static func unquarantine(_ url: URL) {
        removexattr(url.path, "com.apple.quarantine", 0)
        for case let f as URL in FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil) ?? .init() {
            removexattr(f.path, "com.apple.quarantine", XATTR_NOFOLLOW)
        }
    }
}

struct Trouble: LocalizedError {
    let errorDescription: String?
    init(_ s: String) { errorDescription = s }
}

/// Từ riêng trong tu-rieng.txt, cùng định dạng với từ điển.
struct Word: Identifiable, Equatable {
    let text, pinyin, gloss: String
    let line: String
    var id: String { line }
}

enum Words {
    private static var lines: [String] {
        ((try? String(contentsOf: Engine.userURL, encoding: .utf8)) ?? "").components(separatedBy: "\n")
    }
    private static func read(_ line: String) -> Word? {
        let c = line.components(separatedBy: "|")
        let sound = #"^[a-zü:]+[1-5]?( [a-zü:]+[1-5]?)*$"#
        guard c.count >= 7, !c[0].isEmpty, Int(c[4]) != nil, c[5].count == 1,
              c[2].range(of: sound, options: .regularExpression) != nil else { return nil }
        return Word(text: c[0], pinyin: c[2], gloss: c[6...].joined(separator: "|"), line: line)
    }
    private static func isWord(_ l: String) -> Bool { !l.trimmingCharacters(in: .whitespaces).isEmpty && !l.hasPrefix("#") }

    static func all() -> [Word] { lines.filter(isWord).compactMap(read) }
    static func broken() -> [String] { lines.filter { isWord($0) && read($0) == nil } }
    /// Dòng sai được biến thành chú thích, không xoá mất chữ người dùng đã viết.
    static func dropBroken() { try? save(lines.map { isWord($0) && read($0) == nil ? "# " + $0 : $0 }) }

    static func add(_ text: String, _ pinyin: String, _ gloss: String) throws {
        let clean = { (s: String) in s.replacingOccurrences(of: "|", with: "/").replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces) }
        let (t, p, g) = (clean(text), clean(pinyin).lowercased(), clean(gloss))
        guard t.unicodeScalars.contains(where: { (0x3400...0x9FFF).contains($0.value) }) else { throw Trouble("Ô đầu cần có chữ Hán.") }
        guard !g.isEmpty else { throw Trouble("Bạn chưa ghi nghĩa.") }
        let line = "\(t)||\(p)||700|n|\(g)"
        guard read(line) != nil else { throw Trouble("Pinyin viết không dấu, cách nhau từng âm, ví dụ: nai3 cha2") }
        guard p.split(separator: " ").count == t.count else { throw Trouble("Mỗi chữ Hán cần một âm pinyin: \(t.count) chữ, \(p.split(separator: " ").count) âm.") }
        try save(lines.filter { read($0)?.text != t || read($0)?.pinyin != p }.filter { !$0.isEmpty } + [line])
    }
    static func remove(_ w: Word) { try? save(lines.filter { $0 != w.line }) }

    private static func save(_ l: [String]) throws {
        try l.joined(separator: "\n").write(to: Engine.userURL, atomically: true, encoding: .utf8)
        announce()
    }
    /// Báo bộ gõ đang chạy nạp lại.
    static func announce() {
        DistributedNotificationCenter.default().postNotificationName(Prefs.changed, object: nil, userInfo: nil, deliverImmediately: true)
    }
}
