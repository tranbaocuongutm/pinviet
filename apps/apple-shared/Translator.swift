import Foundation
import Translation

/// Dịch Việt → Trung bằng bộ dịch có sẵn của macOS 26 và iOS 26, chạy ngay trên máy.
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
    private var rest: Task<Void, Never>?

    func reset() {
        source = ""
        result = ""
        waiting = nil
        restSoon()
    }

    /// Một phút không dịch gì thì trả bộ dịch cho máy. Không trả ngay vì lần nạp lại mất vài giây.
    private func restSoon() {
        rest?.cancel()
        guard session != nil else { return }
        rest = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 60_000_000_000)
            guard !Task.isCancelled, let self else { return }
            guard !running else { return restSoon() }
            session = nil
            loaded = false
            known.removeAll()
        }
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

    /// Dịch một câu rồi trả về, `nil` nếu máy không dịch được.
    func once(_ text: String) async -> String? {
        if let old = known[text] { return old }
        guard #available(macOS 26, iOS 26, *) else { return nil }
        let done = await firstResult(within: 8, of: Task { @MainActor in try? await translate(text) })
        if let done { known[text] = done } else { session = nil }
        return done
    }

    private func next() {
        guard let text = waiting else { return }
        waiting = nil
        guard #available(macOS 26, iOS 26, *) else { onFailure(.unsupported); return }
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

    @available(macOS 26, iOS 26, *)
    private func translate(_ text: String) async throws -> String {
        let s = session as? TranslationSession ?? TranslationSession(
            installedSource: Locale.Language(identifier: "vi"), target: Locale.Language(identifier: "zh-Hans"))
        session = s
        restSoon()
        return try await s.translate(text).targetText
    }
}

/// Đợi tối đa `seconds`. Không chờ việc đã bị huỷ dừng hẳn, vì có việc không chịu dừng.
@MainActor
func firstResult<T: Sendable>(within seconds: Double, of work: Task<T?, Never>) async -> T? {
    await withCheckedContinuation { done in
        var open = true
        func finish(_ value: T?) {
            guard open else { return }
            open = false
            done.resume(returning: value)
        }
        Task { @MainActor in finish(await work.value) }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9))
            finish(nil)
        }
    }
}
