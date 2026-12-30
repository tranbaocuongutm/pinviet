// Bộ gõ theo chuẩn Text Services Framework: nhận phím, quản lý phần đang soạn,
// đặt ma trận trên con trỏ.
#include "window.h"
#include <fstream>
#include <iterator>
#include <new>
#include <shlobj.h>

using Edit = std::function<HRESULT(TfEditCookie)>;

/// Một lượt sửa văn bản. TSF chỉ cho đọc, ghi bên trong DoEditSession.
class EditSession : public ITfEditSession {
public:
    explicit EditSession(Edit f) : f_(std::move(f)) {}
    STDMETHODIMP QueryInterface(REFIID iid, void **out) override {
        if (!out) return E_POINTER;
        if (IsEqualIID(iid, IID_IUnknown) || IsEqualIID(iid, IID_ITfEditSession)) {
            *out = this;
            AddRef();
            return S_OK;
        }
        *out = nullptr;
        return E_NOINTERFACE;
    }
    STDMETHODIMP_(ULONG) AddRef() override { return InterlockedIncrement(&refs_); }
    STDMETHODIMP_(ULONG) Release() override {
        LONG n = InterlockedDecrement(&refs_);
        if (!n) delete this;
        return n;
    }
    STDMETHODIMP DoEditSession(TfEditCookie ec) override { return f_(ec); }

private:
    virtual ~EditSession() = default;
    LONG refs_ = 1;
    Edit f_;
};

static std::string read_file(const std::wstring &path) {
    std::ifstream f(path.c_str(), std::ios::binary);
    return {std::istreambuf_iterator<char>(f), {}};
}

static const wchar_t *chinese_mark(wchar_t c) {
    switch (c) {
    case L',': return L"，";
    case L'.': return L"。";
    case L'?': return L"？";
    case L'!': return L"！";
    case L':': return L"：";
    case L';': return L"；";
    case L'(': return L"（";
    case L')': return L"）";
    case L'\\': return L"、";
    default: return nullptr;
    }
}

class Service : public ITfTextInputProcessorEx, public ITfKeyEventSink, public ITfCompositionSink, public ITfThreadMgrEventSink {
public:
    Service() { InterlockedIncrement(&g_refs); }

    // --- IUnknown
    STDMETHODIMP QueryInterface(REFIID iid, void **out) override {
        if (!out) return E_POINTER;
        *out = nullptr;
        if (IsEqualIID(iid, IID_IUnknown) || IsEqualIID(iid, IID_ITfTextInputProcessor) || IsEqualIID(iid, IID_ITfTextInputProcessorEx))
            *out = static_cast<ITfTextInputProcessorEx *>(this);
        else if (IsEqualIID(iid, IID_ITfKeyEventSink)) *out = static_cast<ITfKeyEventSink *>(this);
        else if (IsEqualIID(iid, IID_ITfCompositionSink)) *out = static_cast<ITfCompositionSink *>(this);
        else if (IsEqualIID(iid, IID_ITfThreadMgrEventSink)) *out = static_cast<ITfThreadMgrEventSink *>(this);
        if (!*out) return E_NOINTERFACE;
        AddRef();
        return S_OK;
    }
    STDMETHODIMP_(ULONG) AddRef() override { return InterlockedIncrement(&refs_); }
    STDMETHODIMP_(ULONG) Release() override {
        LONG n = InterlockedDecrement(&refs_);
        if (!n) delete this;
        return n;
    }

    // --- Bật, tắt
    STDMETHODIMP Activate(ITfThreadMgr *mgr, TfClientId id) override { return ActivateEx(mgr, id, 0); }
    STDMETHODIMP ActivateEx(ITfThreadMgr *mgr, TfClientId id, DWORD) override {
        mgr_ = mgr;
        mgr_->AddRef();
        client_ = id;
        load_engine();
        window_.on_pick = [this](int i) { if (context_) pick(context_, i); };
        ITfKeystrokeMgr *keys = nullptr;
        HRESULT hr = mgr_->QueryInterface(IID_ITfKeystrokeMgr, (void **)&keys);
        if (SUCCEEDED(hr)) {
            hr = keys->AdviseKeyEventSink(client_, static_cast<ITfKeyEventSink *>(this), TRUE);
            keys->Release();
        }
        ITfSource *source = nullptr;
        if (SUCCEEDED(hr) && SUCCEEDED(mgr_->QueryInterface(IID_ITfSource, (void **)&source))) {
            source->AdviseSink(IID_ITfThreadMgrEventSink, static_cast<ITfThreadMgrEventSink *>(this), &cookie_);
            source->Release();
        }
        if (FAILED(hr)) Deactivate();
        return hr;
    }
    STDMETHODIMP Deactivate() override {
        window_.hide();
        if (composition_ && context_) commit(context_, take(pv_commit_raw(engine_)));
        drop_composition();
        set_context(nullptr);
        if (mgr_) {
            ITfKeystrokeMgr *keys = nullptr;
            if (SUCCEEDED(mgr_->QueryInterface(IID_ITfKeystrokeMgr, (void **)&keys))) {
                keys->UnadviseKeyEventSink(client_);
                keys->Release();
            }
            ITfSource *source = nullptr;
            if (cookie_ != TF_INVALID_COOKIE && SUCCEEDED(mgr_->QueryInterface(IID_ITfSource, (void **)&source))) {
                source->UnadviseSink(cookie_);
                source->Release();
            }
            cookie_ = TF_INVALID_COOKIE;
            mgr_->Release();
            mgr_ = nullptr;
        }
        pv_free(engine_);
        engine_ = nullptr;
        return S_OK;
    }

    // --- Phím
    STDMETHODIMP OnSetFocus(BOOL) override { return S_OK; }
    STDMETHODIMP OnTestKeyDown(ITfContext *ctx, WPARAM key, LPARAM scan, BOOL *eaten) override {
        if (!eaten) return E_POINTER;
        *eaten = wants(ctx, key, scan);
        return S_OK;
    }
    STDMETHODIMP OnKeyDown(ITfContext *ctx, WPARAM key, LPARAM scan, BOOL *eaten) override {
        if (!eaten) return E_POINTER;
        *eaten = wants(ctx, key, scan);
        if (*eaten) press(ctx, key, to_char(key, scan));
        else window_.hide();
        return S_OK;
    }
    STDMETHODIMP OnTestKeyUp(ITfContext *, WPARAM, LPARAM, BOOL *eaten) override { return *eaten = FALSE, S_OK; }
    STDMETHODIMP OnKeyUp(ITfContext *, WPARAM, LPARAM, BOOL *eaten) override { return *eaten = FALSE, S_OK; }
    STDMETHODIMP OnPreservedKey(ITfContext *, REFGUID, BOOL *eaten) override { return *eaten = FALSE, S_OK; }

    /// Ứng dụng tự kết thúc phần đang soạn, ví dụ khi bấm chuột ra chỗ khác.
    STDMETHODIMP OnCompositionTerminated(TfEditCookie, ITfComposition *) override {
        drop_composition();
        if (engine_) pv_clear(engine_);
        window_.hide();
        return S_OK;
    }

    STDMETHODIMP OnInitDocumentMgr(ITfDocumentMgr *) override { return S_OK; }
    STDMETHODIMP OnUninitDocumentMgr(ITfDocumentMgr *) override { return S_OK; }
    STDMETHODIMP OnSetFocus(ITfDocumentMgr *, ITfDocumentMgr *) override {
        window_.hide();
        return S_OK;
    }
    STDMETHODIMP OnPushContext(ITfContext *) override { return S_OK; }
    STDMETHODIMP OnPopContext(ITfContext *) override { return S_OK; }

private:
    virtual ~Service() { InterlockedDecrement(&g_refs); }

    static const int ROWS = 3;
    LONG refs_ = 1;
    ITfThreadMgr *mgr_ = nullptr;
    TfClientId client_ = 0;
    DWORD cookie_ = TF_INVALID_COOKIE;
    PvEngine *engine_ = nullptr;
    std::wstring learned_;
    ITfContext *context_ = nullptr;
    ITfComposition *composition_ = nullptr;
    CandidateWindow window_;
    std::vector<Cell> cells_;
    int selected_ = 0;

    void load_engine() {
        wchar_t path[MAX_PATH] = L"";
        GetModuleFileNameW(g_module, path, MAX_PATH);
        std::wstring dir = path;
        dir.resize(dir.find_last_of(L'\\') + 1);
        std::wstring data;
        wchar_t roaming[MAX_PATH];
        if (SUCCEEDED(SHGetFolderPathW(nullptr, CSIDL_APPDATA, nullptr, 0, roaming))) {
            data = std::wstring(roaming) + L"\\PinViet";
            CreateDirectoryW(data.c_str(), nullptr);
        }
        learned_ = data + L"\\learned.txt";
        std::string dict = read_file(dir + L"dict.txt"), mine = read_file(data + L"\\tu-rieng.txt");
        engine_ = pv_new(dict.empty() ? nullptr : dict.c_str(), mine.c_str());
        if (!engine_) engine_ = pv_new(nullptr, mine.c_str());
        pv_import_learned(engine_, read_file(learned_).c_str());
    }

    void set_context(ITfContext *ctx) {
        if (ctx) ctx->AddRef();
        if (context_) context_->Release();
        context_ = ctx;
    }
    void drop_composition() {
        if (composition_) composition_->Release();
        composition_ = nullptr;
    }

    static wchar_t to_char(WPARAM key, LPARAM scan) {
        BYTE state[256];
        wchar_t out[4] = {};
        if (!GetKeyboardState(state)) return 0;
        // Cờ 4: không làm thay đổi trạng thái phím chết của hệ thống (Windows 10 1607 trở lên).
        return ToUnicode((UINT)key, (scan >> 16) & 0xff, state, out, 4, 4) == 1 ? out[0] : 0;
    }
    static bool down(int vk) { return GetKeyState(vk) & 0x8000; }

    /// Ô mật khẩu và ô chỉ đọc tắt bộ gõ qua hai compartment này.
    bool blocked(ITfContext *ctx) {
        static const GUID DISABLED = {0x71a5b253, 0x1951, 0x466b, {0x9f, 0xbc, 0x9c, 0x88, 0x08, 0xfa, 0x84, 0xf2}};
        static const GUID EMPTY = {0xd7487dbf, 0x804e, 0x41c5, {0x89, 0x4d, 0xad, 0x96, 0xfd, 0x4e, 0xea, 0x13}};
        ITfCompartmentMgr *m = nullptr;
        if (FAILED(ctx->QueryInterface(IID_ITfCompartmentMgr, (void **)&m))) return false;
        bool result = false;
        for (const GUID &g : {DISABLED, EMPTY}) {
            ITfCompartment *c = nullptr;
            if (FAILED(m->GetCompartment(g, &c))) continue;
            VARIANT v;
            VariantInit(&v);
            if (c->GetValue(&v) == S_OK && v.vt == VT_I4 && v.lVal) result = true;
            VariantClear(&v);
            c->Release();
        }
        m->Release();
        return result;
    }

    bool wants(ITfContext *ctx, WPARAM key, LPARAM scan) {
        if (!engine_ || !ctx || down(VK_CONTROL) || down(VK_MENU) || down(VK_LWIN) || down(VK_RWIN)) return false;
        if (pv_is_composing(engine_)) return key != VK_SHIFT && key != VK_CAPITAL;
        if (key == VK_TAB && window_.visible()) return true;
        wchar_t c = to_char(key, scan);
        return ((c >= L'a' && c <= L'z') || chinese_mark(c)) && !blocked(ctx);
    }

    void press(ITfContext *ctx, WPARAM key, wchar_t c) {
        set_context(ctx);
        bool composing = pv_is_composing(engine_);
        if (!composing && key == VK_TAB) return pick(ctx, selected_);
        if (composing) {
            switch (key) {
            case VK_BACK: pv_backspace(engine_); return refresh(ctx);
            case VK_ESCAPE: pv_clear(engine_); return refresh(ctx);
            case VK_RETURN: commit(ctx, take(pv_commit_raw(engine_))); return window_.hide();
            case VK_SPACE:
            case VK_TAB: return pick(ctx, selected_);
            case VK_LEFT: return move(ctx, -1);
            case VK_RIGHT: return move(ctx, 1);
            case VK_UP: return move(ctx, -CandidateWindow::COLUMNS);
            case VK_DOWN: return move(ctx, CandidateWindow::COLUMNS);
            }
            if (c >= L'1' && c <= L'9') return pick(ctx, c - L'1');
        } else {
            read_context(ctx);
        }
        if (!c) return;
        if (pv_input(engine_, c)) return refresh(ctx);
        std::wstring text;
        if (composing) {
            char *picked = pv_select(engine_, selected_);
            text = take(picked ? picked : pv_commit_raw(engine_));
        }
        const wchar_t *mark = chinese_mark(c);
        commit(ctx, text + (mark ? std::wstring(mark) : std::wstring(1, c)));
        window_.hide();
    }

    void move(ITfContext *ctx, int d) {
        int next = selected_ + d;
        if (next < 0 || next >= (int)cells_.size()) return;
        selected_ = next;
        place(ctx);
    }

    void pick(ITfContext *ctx, int i) {
        if (i < 0 || i >= (int)cells_.size()) return;
        if (char *text = pv_select(engine_, i)) {
            commit(ctx, take(text));
            char *learned = pv_export_learned(engine_);
            std::ofstream(learned_.c_str(), std::ios::binary | std::ios::trunc) << learned;
            pv_string_free(learned);
            read_context(ctx);
        }
        refresh(ctx);
    }

    /// Chạy ngay nếu ứng dụng cho phép, để phím sau không chen vào giữa.
    HRESULT edit(ITfContext *ctx, DWORD access, Edit f) {
        auto *s = new (std::nothrow) EditSession(std::move(f));
        if (!s) return E_OUTOFMEMORY;
        HRESULT result = E_FAIL, hr = ctx->RequestEditSession(client_, s, TF_ES_SYNC | access, &result);
        s->Release();
        return FAILED(hr) ? hr : result;
    }

    /// Đọc tối đa 40 ký tự trước con trỏ để xếp hạng theo ngữ cảnh.
    void read_context(ITfContext *ctx) {
        std::wstring before;
        edit(ctx, TF_ES_READ, [&](TfEditCookie ec) {
            TF_SELECTION sel;
            ULONG n = 0;
            HRESULT hr = ctx->GetSelection(ec, TF_DEFAULT_SELECTION, 1, &sel, &n);
            if (FAILED(hr) || !n) return hr;
            ITfRange *r = nullptr;
            if (SUCCEEDED(sel.range->Clone(&r))) {
                LONG moved = 0;
                r->Collapse(ec, TF_ANCHOR_START);
                r->ShiftStart(ec, -40, &moved, nullptr);
                wchar_t buf[41];
                ULONG got = 0;
                if (SUCCEEDED(r->GetText(ec, 0, buf, 40, &got))) before.assign(buf, got);
                r->Release();
            }
            sel.range->Release();
            return S_OK;
        });
        pv_set_context(engine_, narrow(before).c_str());
    }

    static void caret_to_end(ITfContext *ctx, TfEditCookie ec, ITfRange *range) {
        ITfRange *end = nullptr;
        if (FAILED(range->Clone(&end))) return;
        end->Collapse(ec, TF_ANCHOR_END);
        TF_SELECTION sel = {end, {TF_AE_NONE, FALSE}};
        ctx->SetSelection(ec, 1, &sel);
        end->Release();
    }

    /// Thay phần đang soạn bằng `text`, mở phần soạn mới nếu chưa có.
    HRESULT write(ITfContext *ctx, TfEditCookie ec, const std::wstring &text) {
        ITfRange *range = nullptr;
        HRESULT hr;
        if (composition_) {
            hr = composition_->GetRange(&range);
        } else {
            ITfInsertAtSelection *ins = nullptr;
            ITfContextComposition *cc = nullptr;
            hr = ctx->QueryInterface(IID_ITfInsertAtSelection, (void **)&ins);
            if (SUCCEEDED(hr)) hr = ins->InsertTextAtSelection(ec, TF_IAS_QUERYONLY, nullptr, 0, &range);
            if (SUCCEEDED(hr)) hr = ctx->QueryInterface(IID_ITfContextComposition, (void **)&cc);
            if (SUCCEEDED(hr)) hr = cc->StartComposition(ec, range, static_cast<ITfCompositionSink *>(this), &composition_);
            // Ứng dụng có quyền từ chối: khi đó hàm thành công nhưng không trả về gì.
            if (SUCCEEDED(hr) && !composition_) hr = E_FAIL;
            if (cc) cc->Release();
            if (ins) ins->Release();
        }
        if (SUCCEEDED(hr)) hr = range->SetText(ec, 0, text.c_str(), (LONG)text.size());
        if (SUCCEEDED(hr)) caret_to_end(ctx, ec, range);
        if (range) range->Release();
        return hr;
    }

    void commit(ITfContext *ctx, const std::wstring &text) {
        edit(ctx, TF_ES_READWRITE, [&](TfEditCookie ec) {
            HRESULT hr = write(ctx, ec, text);
            if (composition_) {
                composition_->EndComposition(ec);
                drop_composition();
            }
            return hr;
        });
    }

    void refresh(ITfContext *ctx) {
        bool composing = pv_is_composing(engine_);
        size_t n = pv_update(engine_, CandidateWindow::COLUMNS * (composing ? ROWS : 1));
        cells_.clear();
        for (size_t i = 0; i < n; i++)
            cells_.push_back({take(pv_candidate(engine_, i, 0)), take(pv_candidate(engine_, i, 1)), take(pv_candidate(engine_, i, 3))});
        selected_ = 0;
        if (composing) {
            std::wstring preedit = take(pv_preedit(engine_));
            HRESULT hr = edit(ctx, TF_ES_READWRITE, [&](TfEditCookie ec) { return write(ctx, ec, preedit); });
            if (FAILED(hr)) {
                // Không soạn được trong ô này thì bỏ, đừng giữ trạng thái lệch với văn bản.
                pv_clear(engine_);
                cells_.clear();
            }
        } else if (composition_) {
            commit(ctx, L"");
        }
        place(ctx);
    }

    void place(ITfContext *ctx) {
        if (cells_.empty()) return window_.hide();
        RECT caret = {};
        HWND owner = nullptr;
        bool found = false;
        edit(ctx, TF_ES_READ, [&](TfEditCookie ec) {
            ITfContextView *view = nullptr;
            HRESULT hr = ctx->GetActiveView(&view);
            if (FAILED(hr)) return hr;
            view->GetWnd(&owner);
            ITfRange *range = nullptr;
            if (composition_) {
                composition_->GetRange(&range);
            } else {
                TF_SELECTION sel;
                ULONG n = 0;
                if (SUCCEEDED(ctx->GetSelection(ec, TF_DEFAULT_SELECTION, 1, &sel, &n)) && n) range = sel.range;
            }
            BOOL clipped = FALSE;
            if (range) {
                found = SUCCEEDED(view->GetTextExt(ec, range, &caret, &clipped)) && (caret.bottom > caret.top);
                range->Release();
            }
            view->Release();
            return S_OK;
        });
        if (!found) {
            // Ứng dụng cũ không báo vị trí chữ: dùng con trỏ hệ thống.
            GUITHREADINFO gui = {sizeof gui};
            if (GetGUIThreadInfo(GetCurrentThreadId(), &gui) && gui.hwndCaret) {
                caret = gui.rcCaret;
                MapWindowPoints(gui.hwndCaret, nullptr, (POINT *)&caret, 2);
            } else {
                POINT p = {};
                GetCursorPos(&p);
                caret = {p.x, p.y, p.x + 1, p.y + 20};
            }
        }
        std::wstring tip = pv_is_composing(engine_) ? take(pv_tip_text(engine_, selected_)) : L"";
        window_.show(owner, caret, cells_, tip, selected_);
    }
};

HRESULT create_service(REFIID iid, void **out) {
    auto *s = new (std::nothrow) Service();
    if (!s) return E_OUTOFMEMORY;
    HRESULT hr = s->QueryInterface(iid, out);
    s->Release();
    return hr;
}
