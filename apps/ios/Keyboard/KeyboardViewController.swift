import SwiftUI
import UIKit

/// Bàn phím hệ thống theo chuẩn Custom Keyboard của Apple.
/// iOS không cho bàn phím bên thứ ba vẽ ra ngoài khung của nó, nên ma trận nằm trên
/// hàng phím, còn pinyin đang gõ hiện ngay tại con trỏ bằng marked text.
final class KeyboardViewController: UIInputViewController {
    /// nil trong lúc nạp từ điển; phím gõ sớm được giữ lại trong `early`.
    private var engine: Engine?
    private var early: [Key] = []
    private let model = KeyboardModel()

    override func viewDidLoad() {
        super.viewDidLoad()
        model.press = { [weak self] in self?.press($0) }
        model.pick = { [weak self] in self?.pick($0) }
        model.switchKeyboard = { [weak self] in self?.advanceToNextInputMode() }
        let host = UIHostingController(rootView: KeyboardView(model: model))
        host.view.backgroundColor = .clear
        host.view.translatesAutoresizingMaskIntoConstraints = false
        addChild(host)
        view.addSubview(host.view)
        host.didMove(toParent: self)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        // Giữ nguyên một chiều cao: đổi giữa chừng thì ứng dụng không kịp cuộn, ô nhập bị che.
        let height = view.heightAnchor.constraint(equalToConstant: 340)
        height.priority = .init(999)
        height.isActive = true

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
        refresh()
        let keys = early
        early = []
        keys.forEach(press)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        model.needsGlobe = needsInputModeSwitchKey
        refresh()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if let engine, engine.isComposing { commit(engine.commitRaw()) }
    }

    override func textDidChange(_ textInput: UITextInput?) {
        if engine?.isComposing == false { refresh() }
    }

    private func commit(_ text: String) {
        // Xoá phần gạch chân trước, nếu không pinyin sẽ bị giữ lại cùng chữ Hán.
        textDocumentProxy.setMarkedText("", selectedRange: NSRange(location: 0, length: 0))
        textDocumentProxy.unmarkText()
        textDocumentProxy.insertText(text)
    }

    private func press(_ key: Key) {
        guard let engine else { early.append(key); return }
        switch key {
        case .char(let s):
            if let c = s.unicodeScalars.first, engine.input(c) { break }
            if engine.isComposing { commit(engine.select(0) ?? engine.commitRaw()) }
            textDocumentProxy.insertText(chinesePunctuation[s] ?? s)
        case .delete:
            if !engine.backspace() { textDocumentProxy.deleteBackward() }
        case .space:
            if engine.isComposing { pick(0); return }
            textDocumentProxy.insertText(" ")
        case .enter:
            if engine.isComposing { commit(engine.commitRaw()) } else { textDocumentProxy.insertText("\n") }
        }
        refresh()
    }

    private func pick(_ i: Int) {
        if let text = engine?.select(i) { commit(text) }
        refresh()
    }

    private func refresh() {
        guard let engine else { return }
        if !engine.isComposing { engine.setContext(textDocumentProxy.documentContextBeforeInput ?? "") }
        let state = engine.state(limit: 24)
        if engine.isComposing {
            textDocumentProxy.setMarkedText(
                state.preedit, selectedRange: NSRange(location: state.preedit.utf16.count, length: 0))
        } else if !model.shown.preedit.isEmpty {
            textDocumentProxy.setMarkedText("", selectedRange: NSRange(location: 0, length: 0))
            textDocumentProxy.unmarkText()
        }
        model.shown = Shown(
            preedit: state.preedit, candidates: state.candidates,
            tips: engine.isComposing ? engine.tips(0) : Tips(typing: "", structure: "", tips: []))
    }
}
