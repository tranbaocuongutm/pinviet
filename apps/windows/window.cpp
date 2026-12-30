#include "window.h"
#include <algorithm>

static const wchar_t *CLASS_NAME = L"PinVietCandidates";
static const COLORREF BACK = RGB(250, 251, 250), INK = RGB(24, 32, 28), DIM = RGB(91, 102, 97),
                      ACCENT = RGB(11, 107, 75), LINE = RGB(205, 211, 207);

CandidateWindow::~CandidateWindow() {
    if (hwnd_) DestroyWindow(hwnd_);
}

void CandidateWindow::hide() {
    if (hwnd_) ShowWindow(hwnd_, SW_HIDE);
}

SIZE CandidateWindow::layout() {
    const int pad = px(8), w = px(112), h = px(62), gap = px(4);
    boxes_.clear();
    int col = 0, row = 0;
    for (const Cell &c : cells_) {
        int span = c.text.size() > 8 ? COLUMNS : c.text.size() > 4 ? 2 : 1;
        if (col + span > COLUMNS) { col = 0; row++; }
        int x = pad + col * (w + gap), y = pad + row * (h + gap);
        boxes_.push_back({x, y, x + span * w + (span - 1) * gap, y + h});
        col += span;
    }
    int width = 2 * pad + COLUMNS * w + (COLUMNS - 1) * gap;
    int y = pad + (row + 1) * (h + gap);
    int lines = tip_.empty() ? 0 : 1;
    for (wchar_t c : tip_) lines += c == L'\n';
    tip_box_ = {pad + px(4), y, width - pad, y + lines * px(19)};
    return {width, tip_box_.bottom + pad};
}

void CandidateWindow::show(HWND owner, const RECT &caret, std::vector<Cell> cells, std::wstring tip, int selected) {
    if (!hwnd_) {
        WNDCLASSEXW wc = {sizeof wc};
        wc.style = CS_DROPSHADOW | CS_IME;
        wc.lpfnWndProc = proc;
        wc.hInstance = g_module;
        wc.hCursor = LoadCursorW(nullptr, (LPCWSTR)IDC_ARROW);
        wc.lpszClassName = CLASS_NAME;
        RegisterClassExW(&wc); // Đã đăng ký rồi thì lỗi này vô hại.
        hwnd_ = CreateWindowExW(WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE, CLASS_NAME, L"", WS_POPUP,
                                0, 0, 0, 0, owner, nullptr, g_module, this);
        if (!hwnd_) return;
    }
    // Đặt cửa sổ sang đúng màn hình trước để lấy đúng DPI của màn hình đó.
    SetWindowPos(hwnd_, nullptr, caret.left, caret.top, 0, 0, SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE);
    // GetDpiForWindow chỉ có từ Windows 10 1607, nên tìm lúc chạy.
    auto get_dpi = (UINT(WINAPI *)(HWND))(void *)GetProcAddress(GetModuleHandleW(L"user32.dll"), "GetDpiForWindow");
    UINT dpi = get_dpi ? get_dpi(hwnd_) : 0;
    dpi_ = dpi ? dpi : 96;
    cells_ = std::move(cells);
    tip_ = std::move(tip);
    selected_ = selected;
    SIZE size = layout();

    MONITORINFO mi = {sizeof mi};
    GetMonitorInfoW(MonitorFromRect(&caret, MONITOR_DEFAULTTONEAREST), &mi);
    const RECT &area = mi.rcWork;
    // Ngay trên con trỏ; hết chỗ thì xuống dưới.
    int y = caret.top - size.cy - px(6);
    if (y < area.top) y = caret.bottom + px(6);
    int x = (int)std::max(area.left, std::min(caret.left, area.right - size.cx));
    SetWindowPos(hwnd_, HWND_TOPMOST, x, y, size.cx, size.cy, SWP_NOACTIVATE | SWP_SHOWWINDOW);
    InvalidateRect(hwnd_, nullptr, FALSE);
}

void CandidateWindow::paint(HDC dc, const RECT &all) {
    auto font = [&](int size, const wchar_t *face) {
        return CreateFontW(-px(size), 0, 0, 0, FW_NORMAL, 0, 0, 0, DEFAULT_CHARSET, 0, 0, CLEARTYPE_QUALITY, 0, face);
    };
    HFONT small_font = font(12, L"Segoe UI"), han = font(22, L"Microsoft YaHei UI"), old = (HFONT)SelectObject(dc, small_font);
    HBRUSH back = CreateSolidBrush(BACK), accent = CreateSolidBrush(ACCENT), line = CreateSolidBrush(LINE);
    FillRect(dc, &all, back);
    FrameRect(dc, &all, line);
    SetBkMode(dc, TRANSPARENT);
    const UINT flags = DT_CENTER | DT_SINGLELINE | DT_VCENTER | DT_END_ELLIPSIS | DT_NOPREFIX;
    for (size_t i = 0; i < boxes_.size(); i++) {
        RECT b = boxes_[i];
        bool on = (int)i == selected_;
        if (on) FillRect(dc, &b, accent);
        InflateRect(&b, -px(3), 0);
        SetTextColor(dc, on ? RGB(255, 255, 255) : DIM);
        RECT r = {b.left, b.top + px(2), b.right, b.top + px(17)};
        DrawTextW(dc, cells_[i].pinyin.c_str(), -1, &r, flags);
        if (i < 9) {
            RECT n = {b.left, b.top + px(24), b.left + px(12), b.top + px(40)};
            DrawTextW(dc, std::to_wstring(i + 1).c_str(), -1, &n, flags);
        }
        SetTextColor(dc, on ? RGB(255, 255, 255) : INK);
        SelectObject(dc, han);
        r = {b.left, b.top + px(16), b.right, b.top + px(45)};
        DrawTextW(dc, cells_[i].text.c_str(), -1, &r, flags);
        SelectObject(dc, small_font);
        r = {b.left, b.top + px(44), b.right, b.bottom - px(2)};
        DrawTextW(dc, cells_[i].gloss.c_str(), -1, &r, flags);
    }
    SetTextColor(dc, INK);
    RECT t = tip_box_;
    DrawTextW(dc, tip_.c_str(), -1, &t, DT_LEFT | DT_NOPREFIX | DT_END_ELLIPSIS);
    SelectObject(dc, old);
    for (HGDIOBJ o : {(HGDIOBJ)small_font, (HGDIOBJ)han, (HGDIOBJ)back, (HGDIOBJ)accent, (HGDIOBJ)line}) DeleteObject(o);
}

LRESULT CALLBACK CandidateWindow::proc(HWND h, UINT msg, WPARAM wp, LPARAM lp) {
    if (msg == WM_NCCREATE)
        SetWindowLongPtrW(h, GWLP_USERDATA, (LONG_PTR)((CREATESTRUCTW *)lp)->lpCreateParams);
    auto *self = (CandidateWindow *)GetWindowLongPtrW(h, GWLP_USERDATA);
    switch (msg) {
    case WM_MOUSEACTIVATE: return MA_NOACTIVATE;
    case WM_ERASEBKGND: return 1;
    case WM_NCDESTROY:
        if (self) self->hwnd_ = nullptr;
        break;
    case WM_LBUTTONUP: {
        POINT p = {(short)LOWORD(lp), (short)HIWORD(lp)};
        for (size_t i = 0; self && i < self->boxes_.size(); i++)
            if (PtInRect(&self->boxes_[i], p)) {
                if (self->on_pick) self->on_pick((int)i);
                break;
            }
        return 0;
    }
    case WM_PAINT: {
        PAINTSTRUCT ps;
        HDC dc = BeginPaint(h, &ps);
        RECT all;
        GetClientRect(h, &all);
        // Vẽ vào bộ đệm trước để không nháy khi gõ nhanh.
        HDC mem = CreateCompatibleDC(dc);
        HBITMAP bmp = CreateCompatibleBitmap(dc, all.right, all.bottom), old = (HBITMAP)SelectObject(mem, bmp);
        if (self) self->paint(mem, all);
        BitBlt(dc, 0, 0, all.right, all.bottom, mem, 0, 0, SRCCOPY);
        SelectObject(mem, old);
        DeleteObject(bmp);
        DeleteDC(mem);
        EndPaint(h, &ps);
        return 0;
    }
    }
    return DefWindowProcW(h, msg, wp, lp);
}
