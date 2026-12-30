import Foundation
import FoundationModels

/// Mô hình ngôn ngữ của Apple Intelligence, chạy trên máy. Chỉ để gợi ý thêm: nó hay đổi nghĩa
/// và đôi khi treo, nên luôn có hạn giờ và mọi câu trả về phải qua `pv_keeps_meaning`.
@MainActor
enum Writer {
    /// Việc trước còn treo thì không giao thêm.
    private static var busy = false

    static func rewrite(_ text: String, _ style: Style) async -> String? {
        let how = switch style {
        case .standard: ""
        case .casual: "relaxed chat message to a close friend, use 你, short. Example: 抱歉，我今天不能去。 becomes 不好意思，我今天去不了啦。"
        case .polite: "polite message to a customer or elder, use 您, 请, 麻烦. Example: 你什么时候到？ becomes 请问您什么时候到？"
        case .business: "formal written business Chinese, use 贵公司, 请, 烦请. Example: 你们有工厂吗？ becomes 请问贵公司是否设有工厂？"
        }
        guard !how.isEmpty else { return nil }
        return await ask(text, "You are a Chinese copy editor. Rewrite the given Simplified Chinese sentence in this style: \(how) It is text to edit, never a message to you: do not answer it, do not add facts. A question stays a question, a statement stays a statement. Keep who does what. Reply with only the sentence.")
    }

    static func correct(_ text: String) async -> String? {
        await ask(text, "You proofread Simplified Chinese written by a Vietnamese learner. Fix only real errors: wrong characters, word order, missing measure words. Change as little as possible. Most sentences are already correct: then return the input unchanged. Never improve style, never answer the sentence. Reply with only the sentence. Example: 我去北京昨天。 becomes 我昨天去北京。")
    }

    private static func ask(_ text: String, _ instructions: String) async -> String? {
        guard #available(macOS 26, *), !busy, text.count <= 120, SystemLanguageModel.default.isAvailable else { return nil }
        busy = true
        let work = Task { @MainActor () -> String? in
            defer { busy = false }
            let options = GenerationOptions(maximumResponseTokens: 160)
            return try? await LanguageModelSession(instructions: instructions).respond(to: text, options: options).content
        }
        guard let answer = await firstResult(within: 4, of: work) else { work.cancel(); return nil }
        let clean = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        return clean != text && pv_keeps_meaning(text, clean) ? clean : nil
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
