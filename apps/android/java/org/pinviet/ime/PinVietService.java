package org.pinviet.ime;

import android.graphics.Matrix;
import android.inputmethodservice.InputMethodService;
import android.os.Build;
import android.view.Gravity;
import android.view.KeyEvent;
import android.view.MotionEvent;
import android.view.View;
import android.view.WindowInsets;
import android.view.inputmethod.CursorAnchorInfo;
import android.view.inputmethod.EditorInfo;
import android.view.inputmethod.InputConnection;
import android.widget.LinearLayout;
import android.widget.PopupWindow;
import android.widget.TextView;
import java.util.Map;

/**
 * Bộ gõ hệ thống theo chuẩn InputMethodService. Ma trận nổi ngay trên con trỏ khi ứng dụng
 * báo vị trí qua CursorAnchorInfo; ứng dụng không báo thì ma trận nằm trên hàng phím.
 */
public final class PinVietService extends InputMethodService {
    private static final Map<Character, String> PUNCTUATION = Map.of(
            ',', "，", '.', "。", '?', "？", '!', "！", ':', "：", ';', "；", '(', "（", ')', "）");

    /** null trong lúc nạp từ điển; phím gõ sớm được giữ lại trong `early`. */
    private Engine engine;
    private final StringBuilder early = new StringBuilder();
    private boolean destroyed;
    private LinearLayout root, keys;
    private CandidateView candidates;
    private PopupWindow popup;
    private boolean symbols;
    /** Con trỏ trên màn hình: x, mép trên, mép dưới. null khi ứng dụng không báo. */
    private float[] caret;
    private int shown;

    @Override public void onCreate() {
        super.onCreate();
        // Nạp ở luồng phụ để bàn phím hiện ra ngay.
        new Thread(() -> {
            Engine loaded = new Engine(this);
            getMainExecutor().execute(() -> {
                if (destroyed) { loaded.close(); return; }
                engine = loaded;
                String typed = early.toString();
                early.setLength(0);
                refresh();
                for (char c : typed.toCharArray()) type(c);
            });
        }, "pinviet-load").start();
    }

    @Override public void onDestroy() {
        destroyed = true;
        hidePopup();
        if (engine != null) engine.close();
        super.onDestroy();
    }

    @Override public boolean onEvaluateInputViewShown() {
        super.onEvaluateInputViewShown();
        return true; // Có bàn phím rời vẫn cần chỗ gắn khung nổi.
    }

    @Override public boolean onEvaluateFullscreenMode() { return false; }

    @Override public View onCreateInputView() {
        hidePopup();
        candidates = new CandidateView(this, this::pick);
        root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(candidates.back);
        keys = new LinearLayout(this);
        keys.setOrientation(LinearLayout.VERTICAL);
        int m = candidates.dp(3);
        keys.setPadding(m, m, m, m);
        root.addView(keys);
        // Chừa chỗ cho thanh điều hướng của hệ thống.
        root.setOnApplyWindowInsetsListener((v, insets) -> {
            int bottom = Build.VERSION.SDK_INT >= 30
                    ? insets.getInsets(WindowInsets.Type.systemBars()).bottom
                    : insets.getSystemWindowInsetBottom();
            v.setPadding(0, 0, 0, bottom);
            return insets;
        });
        popup = new PopupWindow(this);
        popup.setBackgroundDrawable(null);
        popup.setClippingEnabled(false);
        popup.setTouchable(true);
        popup.setFocusable(false);
        popup.setInputMethodMode(PopupWindow.INPUT_METHOD_NOT_NEEDED);
        drawKeys();
        return root;
    }

    @Override public void onStartInputView(EditorInfo info, boolean restarting) {
        super.onStartInputView(info, restarting);
        early.setLength(0);
        if (engine != null) engine.clear();
        caret = null;
        trackCaret();
        refresh();
    }

    private void trackCaret() {
        InputConnection ic = getCurrentInputConnection();
        if (ic != null) {
            ic.requestCursorUpdates(InputConnection.CURSOR_UPDATE_IMMEDIATE | InputConnection.CURSOR_UPDATE_MONITOR);
        }
    }

    @Override public void onFinishInputView(boolean finishing) {
        if (engine != null) engine.clear();
        hidePopup();
        super.onFinishInputView(finishing);
    }

    @Override public void onUpdateCursorAnchorInfo(CursorAnchorInfo info) {
        float[] p = {info.getInsertionMarkerHorizontal(), info.getInsertionMarkerTop(),
                     info.getInsertionMarkerHorizontal(), info.getInsertionMarkerBottom()};
        if (Float.isNaN(p[0]) || Float.isNaN(p[1])) {
            caret = null;
        } else {
            Matrix m = info.getMatrix();
            m.mapPoints(p);
            caret = new float[] {p[0], p[1], p[3]};
        }
        place();
    }

    @Override public void onUpdateSelection(int os, int oe, int ns, int ne, int cs, int ce) {
        super.onUpdateSelection(os, oe, ns, ne, cs, ce);
        // Người dùng chạm sang chỗ khác khi đang soạn: kết thúc phần đang soạn.
        if (composing() && cs >= 0 && (ns < cs || ns > ce)) {
            engine.clear();
            InputConnection ic = getCurrentInputConnection();
            if (ic != null) ic.finishComposingText();
            refresh();
        }
    }

    private boolean composing() { return engine != null && engine.isComposing(); }

    private boolean isPassword() {
        EditorInfo e = getCurrentInputEditorInfo();
        if (e == null) return false;
        int type = e.inputType & EditorInfo.TYPE_MASK_CLASS, kind = e.inputType & EditorInfo.TYPE_MASK_VARIATION;
        return type == EditorInfo.TYPE_CLASS_TEXT && (kind == EditorInfo.TYPE_TEXT_VARIATION_PASSWORD
                || kind == EditorInfo.TYPE_TEXT_VARIATION_WEB_PASSWORD
                || kind == EditorInfo.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD);
    }

    private void type(char ch) {
        InputConnection ic = getCurrentInputConnection();
        if (ic == null) return;
        if (isPassword()) { ic.commitText(String.valueOf(ch), 1); return; }
        if (engine == null) { early.append(ch); return; }
        if (!engine.input(ch)) {
            if (engine.isComposing()) {
                String t = shown > 0 ? engine.select(0) : null;
                ic.commitText(t != null ? t : engine.commitRaw(), 1);
            }
            ic.commitText(PUNCTUATION.getOrDefault(ch, String.valueOf(ch)), 1);
        }
        refresh();
    }

    private void delete() {
        if (engine == null || !engine.backspace()) sendDownUpKeyEvents(KeyEvent.KEYCODE_DEL);
        refresh();
    }

    private void space() {
        InputConnection ic = getCurrentInputConnection();
        if (composing()) pick(0);
        else if (ic != null) ic.commitText(" ", 1);
    }

    private void enter() {
        InputConnection ic = getCurrentInputConnection();
        if (ic != null && composing()) ic.commitText(engine.commitRaw(), 1);
        else sendKeyChar('\n');
        refresh();
    }

    private void pick(int i) {
        if (engine == null || i >= shown) return;
        String text = engine.select(i);
        InputConnection ic = getCurrentInputConnection();
        if (text != null && ic != null) ic.commitText(text, 1);
        refresh();
    }

    private void refresh() {
        InputConnection ic = getCurrentInputConnection();
        if (ic == null || candidates == null || engine == null) return;
        boolean composing = engine.isComposing();
        if (!composing) engine.setContext(isPassword() ? "" : ic.getTextBeforeCursor(40, 0));
        Engine.State s = engine.state(composing ? 40 : 8);
        shown = s.candidates.size();
        if (composing) ic.setComposingText(s.preedit, 1);
        else ic.setComposingText("", 1);
        candidates.show(s.candidates, composing ? engine.tip(0) : "");
        // Lời xin lúc mở ô nhập có thể đến khi ứng dụng chưa sẵn sàng và bị bỏ qua.
        if (caret == null) trackCaret();
        place();
    }

    /** Đặt ma trận ngay trên con trỏ, hoặc trên hàng phím nếu không biết con trỏ ở đâu. */
    private void place() {
        if (candidates == null || popup == null || root.getWindowToken() == null) return;
        if (shown == 0) {
            hidePopup();
            if (candidates.getParent() == root) root.removeView(candidates);
            return;
        }
        if (caret == null) {
            hidePopup();
            if (candidates.getParent() == null) root.addView(candidates, 0);
            return;
        }
        if (candidates.getParent() == root) root.removeView(candidates);
        int screen = getResources().getDisplayMetrics().widthPixels;
        int width = Math.min(screen - candidates.dp(12), candidates.dp(400));
        if (popup.getContentView() != candidates) popup.setContentView(candidates);
        candidates.measure(View.MeasureSpec.makeMeasureSpec(width, View.MeasureSpec.EXACTLY),
                View.MeasureSpec.makeMeasureSpec(0, View.MeasureSpec.UNSPECIFIED));
        int height = candidates.getMeasuredHeight(), gap = candidates.dp(6);
        int[] at = new int[2];
        root.getRootView().getLocationOnScreen(at);
        int x = Math.max(gap, Math.min((int) caret[0] - candidates.dp(24), screen - width - gap));
        int y = (int) caret[1] - height - gap;
        if (y < candidates.dp(28)) y = (int) caret[2] + gap;
        x -= at[0];
        y -= at[1];
        if (popup.isShowing()) popup.update(x, y, width, height);
        else {
            popup.setWidth(width);
            popup.setHeight(height);
            popup.showAtLocation(root, Gravity.NO_GRAVITY, x, y);
        }
    }

    private void hidePopup() {
        if (popup != null) {
            popup.dismiss();
            popup.setContentView(null);
        }
    }

    // --- Bàn phím rời
    @Override public boolean onKeyDown(int code, KeyEvent e) {
        if (!isInputViewShown() || e.isCtrlPressed() || e.isAltPressed() || e.isMetaPressed()) return super.onKeyDown(code, e);
        boolean composing = composing();
        if (composing) {
            switch (code) {
                case KeyEvent.KEYCODE_DEL: delete(); return true;
                case KeyEvent.KEYCODE_SPACE: space(); return true;
                case KeyEvent.KEYCODE_ENTER: enter(); return true;
                case KeyEvent.KEYCODE_ESCAPE: engine.clear(); refresh(); return true;
                default:
            }
            if (code >= KeyEvent.KEYCODE_1 && code <= KeyEvent.KEYCODE_9) { pick(code - KeyEvent.KEYCODE_1); return true; }
        }
        int ch = e.getUnicodeChar();
        if (ch >= 'a' && ch <= 'z' || PUNCTUATION.containsKey((char) ch) || composing && ch > ' ') {
            type((char) ch);
            return true;
        }
        return super.onKeyDown(code, e);
    }

    // --- Hàng phím
    private void drawKeys() {
        keys.removeAllViews();
        String[] rows = symbols ? new String[] {"1234567890", ",.?!:;'\"", "()-+=%@"}
                                : new String[] {"qwertyuiop", "asdfghjkl", "zxcvbnm"};
        for (int r = 0; r < 3; r++) {
            LinearLayout row = row();
            for (char ch : rows[r].toCharArray()) key(row, String.valueOf(ch), 1, false, () -> type(ch));
            if (r == 2) key(row, "Xoá", 1.6f, true, this::delete);
        }
        LinearLayout last = row();
        key(last, symbols ? "abc" : "123", 1.4f, true, () -> { symbols = !symbols; drawKeys(); });
        key(last, "Đổi", 1.2f, true, this::switchKeyboard);
        key(last, "PinViet", 5, false, this::space);
        key(last, "Enter", 1.8f, true, this::enter);
    }

    @SuppressWarnings("deprecation")
    private void switchKeyboard() {
        if (Build.VERSION.SDK_INT >= 28) switchToNextInputMethod(false);
        else getSystemService(android.view.inputmethod.InputMethodManager.class)
                .switchToNextInputMethod(getWindow().getWindow().getAttributes().token, false);
    }

    private LinearLayout row() {
        LinearLayout row = new LinearLayout(this);
        keys.addView(row, new LinearLayout.LayoutParams(-1, candidates.dp(52)));
        return row;
    }

    private void key(LinearLayout row, String label, float weight, boolean special, Runnable action) {
        TextView t = new TextView(this);
        t.setText(label);
        t.setGravity(Gravity.CENTER);
        t.setTextSize(label.length() > 1 ? 14 : 21);
        t.setTextColor(candidates.ink);
        t.setBackground(candidates.round(special ? (candidates.dim & 0x55FFFFFF) : candidates.card, 6));
        t.setClickable(true);
        t.setContentDescription(label);
        t.setOnClickListener(v -> action.run());
        t.setOnTouchListener((v, e) -> {
            if (e.getAction() == MotionEvent.ACTION_DOWN) v.setAlpha(.6f);
            else if (e.getAction() != MotionEvent.ACTION_MOVE) v.setAlpha(1);
            return false;
        });
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(0, -1, weight);
        int m = candidates.dp(2.5f);
        lp.setMargins(m, m, m, m);
        row.addView(t, lp);
    }
}
