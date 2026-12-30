#pragma once
#include "common.h"
#include <functional>

struct Cell {
    std::wstring text, pinyin, gloss;
};

/// Ma trận ứng viên nổi ngay trên con trỏ, không giành tiêu điểm của ứng dụng.
class CandidateWindow {
public:
    static const int COLUMNS = 5;
    std::function<void(int)> on_pick;

    ~CandidateWindow();
    void show(HWND owner, const RECT &caret, std::vector<Cell> cells, std::wstring tip, int selected);
    void hide();
    bool visible() const { return hwnd_ && IsWindowVisible(hwnd_); }

private:
    HWND hwnd_ = nullptr;
    UINT dpi_ = 96;
    std::vector<Cell> cells_;
    std::vector<RECT> boxes_;
    std::wstring tip_;
    RECT tip_box_ = {};
    int selected_ = 0;

    int px(int v) const { return MulDiv(v, (int)dpi_, 96); }
    SIZE layout();
    void paint(HDC dc, const RECT &all);
    static LRESULT CALLBACK proc(HWND, UINT, WPARAM, LPARAM);
};
