import Foundation
import Translation

/// Dịch Việt → Trung bằng bộ dịch có sẵn của macOS 26, chạy ngay trên máy.
/// Mỗi lúc chỉ dịch một câu; gõ tiếp thì bản mới nhất được dịch kế.
@MainActor
final class Translator {
    enum Failure { case missingLanguages, unsupported, failed }

    /// Bản dịch mới nhất và câu gốc của nó.
    private(set) var source = ""
    private(set) var result = ""
    var onChange: () -> Void = {}
    var onFailure: (Failure) -> Void = { _ in }

    private var waiting: String?
    private var running = false
    private var session: Any?
    /// Câu đã dịch, để sửa qua sửa lại không phải chờ.
    private var known: [String: String] = [:]
    private var missing = false
    private var loaded = false

    func reset() {
        source = ""
        result = ""
        waiting = nil
    }

    /// Lần dịch đầu mất vài giây để máy nạp, nên nạp sẵn khi vừa vào kiểu gõ này.
    func warmUp() { if session == nil { request("xin chào") } }

    func request(_ text: String) {
        if let old = known[text] {
            waiting = nil
            source = text
            result = old
            // Báo sau, để nơi gọi dựng khung xong đã.
            DispatchQueue.main.async { [self] in if source == text { onChange() } }
            return
        }
        waiting = text
        if !running { next() }
    }

    private func next() {
        guard let text = waiting else { return }
        waiting = nil
        guard #available(macOS 26, *) else { onFailure(.unsupported); return }
        running = true
        Task {
            // Gom các phím gõ sát nhau thành một lần dịch.
            try? await Task.sleep(nanoseconds: 50_000_000)
            if waiting == nil {
                missing = false
                let work = Task { @MainActor () -> String? in
                    do { return try await translate(text) } catch {
                        missing = TranslationError.notInstalled ~= error
                        return nil
                    }
                }
                // Lần đầu máy phải nạp bộ dịch nên cho lâu hơn.
                if let translated = await firstResult(within: loaded ? 2.5 : 6, of: work) {
                    loaded = true
                    if known.count > 200 { known.removeAll() }
                    known[text] = translated
                    if waiting == nil {
                        source = text
                        result = translated
                        onChange()
                    }
                } else {
                    loaded = true
                    work.cancel()
                    session = nil
                    if waiting == nil { onFailure(missing ? .missingLanguages : .failed) }
                }
            }
            running = false
            next()
        }
    }

    @available(macOS 26, *)
    private func translate(_ text: String) async throws -> String {
        let s = session as? TranslationSession ?? TranslationSession(
            installedSource: Locale.Language(identifier: "vi"), target: Locale.Language(identifier: "zh-Hans"))
        session = s
        return try await s.translate(text).targetText
    }
}
