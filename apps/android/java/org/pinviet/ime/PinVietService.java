package org.pinviet.ime;

import android.Manifest;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.content.res.ColorStateList;
import android.content.res.Configuration;
import android.graphics.Matrix;
import android.inputmethodservice.InputMethodService;
import android.media.AudioManager;
import android.media.SoundPool;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.view.Gravity;
import android.view.HapticFeedbackConstants;
import android.view.KeyEvent;
import android.view.MotionEvent;
import android.view.View;
import android.view.WindowInsets;
import android.view.inputmethod.CursorAnchorInfo;
import android.view.inputmethod.EditorInfo;
import android.view.inputmethod.InputConnection;
import android.view.inputmethod.InputMethodManager;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.PopupWindow;
import android.widget.TextView;
import java.io.IOException;
import java.util.List;
import java.util.Map;
import java.util.function.IntConsumer;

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
    private SharedPreferences prefs;
    private FrameLayout outer;
    private LinearLayout root, keys, tools;
    private TextView bubble;
    private CandidateView candidates;
    private PopupWindow popup;
    /** Tiếng phím tự tạo: êm và phím cơ. */
    private SoundPool sounds;
    private int click, loadedSound;
    /** Khác null khi đang nghe. */
    private Ear ear;
    private ImageView mic;
    private final Handler timer = new Handler(Looper.getMainLooper());
    /** 0 chữ cái, 1 số, 2 ký hiệu. */
    private int page;
    /** 0 thường, 1 hoa một chữ, 2 khoá hoa. */
    private int shift;
    private long shiftAt;
    private boolean viet;
    /** Chữ trước con trỏ, không kể phần đang gõ. */
    private String before = "", note = "";
    private int used;
    private Engine.Fix fix;
    /** Lần sửa hoặc dịch vừa xong, để hoàn tác: {cũ, mới}. */
    private String[] done;
    /** Con trỏ trên màn hình: x, mép trên, mép dưới. null khi ứng dụng không báo. */
    private float[] caret;
    private int shown;

    @Override public void onCreate() {
        super.onCreate();
        prefs = Prefs.of(this);
        viet = Prefs.on(prefs, Prefs.VIET);
        // Nạp ở luồng phụ để bàn phím hiện ra ngay.
        new Thread(() -> {
            Engine loaded = new Engine(this);
            getMainExecutor().execute(() -> {
                if (destroyed) { loaded.close(); return; }
                engine = loaded;
                applyPrefs();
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
        timer.removeCallbacksAndMessages(null);
        if (ear != null) ear.drop();
        if (sounds != null) sounds.release();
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
        tools = new LinearLayout(this);
        tools.setGravity(Gravity.CENTER_VERTICAL);
        root.addView(tools, new LinearLayout.LayoutParams(-1, candidates.dp(40)));
        keys = new LinearLayout(this);
        keys.setOrientation(LinearLayout.VERTICAL);
        int m = candidates.dp(3);
        keys.setPadding(m, 0, m, m);
        root.addView(keys);
        outer = new FrameLayout(this);
        outer.addView(root);
        bubble = candidates.text("", 30, candidates.ink);
        bubble.setGravity(Gravity.CENTER);
        bubble.setBackground(candidates.round(candidates.card, 12));
        bubble.setElevation(candidates.dp(6));
        bubble.setVisibility(View.INVISIBLE);
        outer.addView(bubble, new FrameLayout.LayoutParams(candidates.dp(50), candidates.dp(54)));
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
        popup.setElevation(12 * getResources().getDisplayMetrics().density);
        popup.setClippingEnabled(false);
        popup.setTouchable(true);
        popup.setFocusable(false);
        popup.setInputMethodMode(PopupWindow.INPUT_METHOD_NOT_NEEDED);
        candidates.tintBars(getWindow().getWindow());
        drawKeys();
        return outer;
    }

    @Override public void onStartInputView(EditorInfo info, boolean restarting) {
        super.onStartInputView(info, restarting);
        early.setLength(0);
        loadSound();
        if (engine != null) { engine.clear(); applyPrefs(); }
        done = null;
        shift = 0;
        page = numeric() ? 1 : 0;
        drawKeys();
        caret = null;
        trackCaret();
        refresh();
    }

    /** Chỉ nạp đúng tiếng phím đang chọn; tắt hay dùng tiếng hệ thống thì không nạp gì. */
    private void loadSound() {
        int kind = Prefs.number(prefs, Prefs.SOUND);
        if (kind == loadedSound) return;
        loadedSound = kind;
        if (sounds != null) sounds.release();
        sounds = null;
        if (kind < 2) return;
        try (var f = getAssets().openFd(kind == 2 ? "em.wav" : "co.wav")) {
            sounds = new SoundPool.Builder().setMaxStreams(4).build();
            click = sounds.load(f, 1);
        } catch (IOException e) {
            // Thiếu tiếng thì bàn phím vẫn gõ bình thường.
        }
    }

    private void applyPrefs() {
        engine.options(Prefs.on(prefs, Prefs.TRADITIONAL), Prefs.on(prefs, Prefs.FUZZY), Prefs.on(prefs, Prefs.GUESS));
        if (Prefs.on(prefs, Prefs.FORGET)) {
            engine.forget();
            prefs.edit().remove(Prefs.FORGET).apply();
        }
        EditorInfo e = getCurrentInputEditorInfo();
        // Ô mật khẩu và cửa sổ ẩn danh thì không học gì.
        engine.setPrivate(isPassword() || e != null && (e.imeOptions & EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING) != 0);
    }

    private void trackCaret() {
        InputConnection ic = getCurrentInputConnection();
        if (ic != null) {
            ic.requestCursorUpdates(InputConnection.CURSOR_UPDATE_IMMEDIATE | InputConnection.CURSOR_UPDATE_MONITOR);
        }
    }

    @Override public void onFinishInputView(boolean finishing) {
        hush();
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
        // Vừa biết (hoặc mất) vị trí con trỏ thì đổi giữa khung nổi và dải trên hàng phím.
        if (candidates != null && candidates.docked == floating()) refresh();
        else place();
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

    private boolean composing() { return engine != null && (engine.isComposing() || !engine.telexText().isEmpty()); }

    private boolean isPassword() {
        EditorInfo e = getCurrentInputEditorInfo();
        if (e == null) return false;
        int type = e.inputType & EditorInfo.TYPE_MASK_CLASS, kind = e.inputType & EditorInfo.TYPE_MASK_VARIATION;
        return type == EditorInfo.TYPE_CLASS_TEXT && (kind == EditorInfo.TYPE_TEXT_VARIATION_PASSWORD
                || kind == EditorInfo.TYPE_TEXT_VARIATION_WEB_PASSWORD
                || kind == EditorInfo.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD);
    }

    private int inputClass() {
        EditorInfo e = getCurrentInputEditorInfo();
        return e == null ? 0 : e.inputType & EditorInfo.TYPE_MASK_CLASS;
    }
    private boolean numeric() {
        int c = inputClass();
        return c == EditorInfo.TYPE_CLASS_NUMBER || c == EditorInfo.TYPE_CLASS_PHONE || c == EditorInfo.TYPE_CLASS_DATETIME;
    }
    /** Ô chỉ nhận chữ Latin: mật khẩu, email, địa chỉ web, số. */
    private boolean direct() {
        EditorInfo e = getCurrentInputEditorInfo();
        int kind = e == null ? 0 : e.inputType & EditorInfo.TYPE_MASK_VARIATION;
        return numeric() || isPassword() || inputClass() == EditorInfo.TYPE_CLASS_TEXT
                && (kind == EditorInfo.TYPE_TEXT_VARIATION_URI || kind == EditorInfo.TYPE_TEXT_VARIATION_EMAIL_ADDRESS
                || kind == EditorInfo.TYPE_TEXT_VARIATION_WEB_EMAIL_ADDRESS);
    }

    private void type(char ch) {
        hush();
        InputConnection ic = getCurrentInputConnection();
        if (ic == null) return;
        boolean latin = ch < 128 && Character.isLetter(ch);
        if (latin && shift == 1) { shift = 0; drawKeys(); }
        if (direct()) { ic.commitText(String.valueOf(ch), 1); return; }
        if (engine == null) { early.append(ch); return; }
        done = null;
        if (viet) {
            if (!(latin && engine.telexInput(ch))) { commitTelex(ic); insert(ic, String.valueOf(ch)); }
        } else if (Character.isUpperCase(ch) || !engine.input(ch)) {
            if (engine.isComposing()) {
                String t = shown > 0 ? engine.select(0) : null;
                insert(ic, t != null ? t : engine.commitRaw());
            }
            insert(ic, PUNCTUATION.getOrDefault(ch, String.valueOf(ch)));
        }
        refresh();
    }

    private void insert(InputConnection ic, String text) {
        ic.commitText(text, 1);
        before += text;
    }

    private void commitTelex(InputConnection ic) {
        String t = engine.telexText();
        if (!t.isEmpty()) insert(ic, t);
        engine.clear();
    }

    /** Chốt phần đang gõ dở đúng như người dùng thấy. */
    private void finish() {
        InputConnection ic = getCurrentInputConnection();
        if (ic == null || engine == null) return;
        if (engine.isComposing()) insert(ic, engine.commitRaw());
        commitTelex(ic);
    }

    private void delete() {
        hush();
        done = null;
        if (engine == null || !engine.telexBackspace() && !engine.backspace()) sendDownUpKeyEvents(KeyEvent.KEYCODE_DEL);
        refresh();
    }

    private void space() {
        hush();
        InputConnection ic = getCurrentInputConnection();
        if (ic == null) return;
        done = null;
        if (engine != null && engine.isComposing() && shown > 0) { pick(0); return; }
        finish(); // không có gợi ý (github) thì giữ nguyên chữ đã gõ
        insert(ic, " ");
        refresh();
    }

    private void enter() {
        hush();
        boolean chinese = engine != null && engine.isComposing();
        finish();
        if (!chinese && !sendDefaultEditorAction(true)) sendKeyChar('\n');
        refresh();
    }

    private void pick(int i) {
        InputConnection ic = getCurrentInputConnection();
        if (engine == null || ic == null || i >= shown) return;
        done = null;
        if (viet) {
            int typing = engine.telexText().length();
            engine.clear();
            ic.beginBatchEdit();
            ic.setComposingText("", 1);
            if (used > typing) ic.deleteSurroundingText(used - typing, 0);
            insert(ic, candidates.at(i));
            ic.endBatchEdit();
        } else {
            String text = engine.select(i);
            if (text != null) insert(ic, text);
        }
        refresh();
    }

    /** Dời con trỏ khi kéo ngang trên phím cách. */
    private void move(int n) {
        finish();
        for (int i = 0; i < Math.abs(n); i++) sendDownUpKeyEvents(n < 0 ? KeyEvent.KEYCODE_DPAD_LEFT : KeyEvent.KEYCODE_DPAD_RIGHT);
    }

    private void replace(String old, String now, String why) {
        InputConnection ic = getCurrentInputConnection();
        if (ic == null || !before.endsWith(old)) return;
        ic.beginBatchEdit();
        ic.setComposingText("", 1);
        ic.deleteSurroundingText(old.length(), 0);
        ic.commitText(now, 1);
        ic.endBatchEdit();
        done = new String[] {old, now};
        note = why;
        refresh();
    }

    /** Câu tiếng Việt ngay trước con trỏ, gõ tay hay đọc bằng giọng nói đều được. */
    private String vietnamese() {
        int i = before.length();
        while (i > 0 && before.charAt(i - 1) < 0x2E80 && before.charAt(i - 1) != '\n') i--;
        while (i < before.length() && !Character.isLetter(before.charAt(i))) i++;
        return before.substring(i);
    }

    private void refresh() {
        InputConnection ic = getCurrentInputConnection();
        if (ic == null || candidates == null || engine == null || ear != null) return;
        boolean composing = composing(), direct = direct();
        if (!composing) {
            CharSequence text = direct ? "" : ic.getTextBeforeCursor(400, 0);
            before = text == null ? "" : text.toString();
        }
        Engine.State s;
        if (direct) {
            s = new Engine.State();
        } else if (viet) {
            s = engine.fromVietnamese(before + engine.telexText());
            s.preedit = engine.telexText();
        } else {
            if (!composing) engine.setContext(before);
            s = engine.state(composing ? 40 : 8);
            if (!composing && s.candidates.isEmpty() && !floating() && (before.isEmpty() || "。！？\n".indexOf(before.charAt(before.length() - 1)) >= 0)) {
                s = engine.starters(12);
            }
        }
        used = s.used;
        shown = s.candidates.size();
        ic.setComposingText(s.preedit, 1);
        String tip = composing && !viet ? engine.tip(0) : "";
        fix = composing || direct ? null : engine.check(before);
        candidates.docked = !floating();
        candidates.size = Prefs.number(prefs, Prefs.SIZE) / 100f;
        candidates.show(s.candidates, candidates.docked ? "" : tip);
        if (viet && !composing && !direct && shift == 0 && ic.getCursorCapsMode(getCurrentInputEditorInfo().inputType) != 0) {
            shift = 1;
            drawKeys();
        }
        drawTools(candidates.docked && tip != null ? tip.split("\n")[0] : "");
        // Lời xin lúc mở ô nhập có thể đến khi ứng dụng chưa sẵn sàng và bị bỏ qua.
        if (caret == null) trackCaret();
        place();
    }

    private boolean floating() { return Prefs.on(prefs, Prefs.FLOAT) && caret != null; }

    // --- Hàng công cụ: mẹo, sửa câu, dịch nháp, giọng nói, cài đặt
    private void drawTools(String tip) {
        tools.removeAllViews();
        boolean canDraft = viet && !direct() && !composing() && !vietnamese().trim().isEmpty();
        if (ear != null) note = viet ? "Đang nghe tiếng Việt. Bấm micro khi nói xong." : "Đang nghe tiếng Trung. Bấm micro khi nói xong.";
        else if (done == null && fix == null) note = tip;
        else if (done == null) note = fix.reason;
        if (ear != null) canDraft = false;
        else if (done != null) chip("Hoàn tác", () -> { String[] d = done; replace(d[1], d[0], ""); done = null; refresh(); });
        else if (fix != null) chip("Sửa câu", () -> replace(fix.text, fix.fixed, fix.fixed + "  " + fix.pinyin));
        else if (canDraft) chip("Dịch nháp", () -> {
            String old = vietnamese(), now = engine.draft(old);
            if (now != null) replace(old, now, "Ghép từ từ điển, nên đọc lại");
            else { drawTools("Chưa đủ từ để dịch câu này"); }
        });
        TextView t = candidates.text(note, 12, candidates.ink);
        t.setMaxLines(2);
        t.setPadding(candidates.dp(8), 0, candidates.dp(4), 0);
        tools.addView(t, new LinearLayout.LayoutParams(0, -2, 1));
        if (!direct() && engine != null) {
            mic = icon(ear == null ? "Nói" : "Nói xong", R.drawable.ic_mic, this::listen);
            if (ear != null) mic.setImageTintList(ColorStateList.valueOf(CandidateView.BRAND));
        }
        icon("Cài đặt", R.drawable.ic_tune, () -> settings(null));
    }

    private void chip(String label, Runnable action) {
        TextView t = candidates.text(label, 13, 0xFFFFFFFF);
        t.setGravity(Gravity.CENTER);
        t.setPadding(candidates.dp(13), 0, candidates.dp(13), 0);
        t.setBackground(candidates.round(CandidateView.BRAND, 15));
        t.setOnClickListener(v -> action.run());
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-2, candidates.dp(30));
        lp.leftMargin = candidates.dp(6);
        tools.addView(t, lp);
    }

    private ImageView icon(String name, int image, Runnable action) {
        ImageView v = new ImageView(this);
        v.setImageResource(image);
        v.setImageTintList(ColorStateList.valueOf(candidates.ink));
        v.setScaleType(ImageView.ScaleType.CENTER);
        v.setContentDescription(name);
        v.setOnClickListener(x -> action.run());
        tools.addView(v, new LinearLayout.LayoutParams(candidates.dp(46), -1));
        return v;
    }

    // --- Nói thay gõ
    private void listen() {
        if (ear != null) { ear.finish(); return; }
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            // Bàn phím không tự hỏi quyền được, phải nhờ màn Cài đặt.
            settings(SetupActivity.MIC);
            return;
        }
        finish();
        done = null;
        ear = new Ear(this, viet ? "vi" : "zh", new Ear.Out() {
            @Override public void heard(String text, float level) {
                InputConnection ic = getCurrentInputConnection();
                if (ic != null) ic.setComposingText(text, 1);
                ImageView v = mic;
                if (v != null) v.animate().scaleX(1 + level * 0.5f).scaleY(1 + level * 0.5f).setDuration(90);
            }
            @Override public void end(String text, String problem) {
                ear = null;
                InputConnection ic = getCurrentInputConnection();
                if (ic != null) insert(ic, text);
                refresh();
                if (text.isEmpty()) drawTools(problem != null ? problem : "Chưa nghe được gì. Bấm micro rồi nói lại.");
            }
        });
        shown = 0;
        candidates.show(List.of(), "");
        place();
        drawTools("");
    }

    /** Đang nghe mà gõ phím hay đóng bàn phím: giữ chữ đã nghe, thôi nghe. */
    private void hush() {
        if (ear == null) return;
        ear.drop();
        ear = null;
        InputConnection ic = getCurrentInputConnection();
        if (ic != null) ic.finishComposingText();
        refresh();
    }

    private void settings(String extra) {
        Intent go = new Intent(this, SetupActivity.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
        startActivity(extra == null ? go : go.putExtra(extra, true));
    }

    /** Đặt ma trận ngay trên con trỏ, hoặc trên hàng phím nếu không biết con trỏ ở đâu. */
    private void place() {
        if (candidates == null || popup == null || root.getWindowToken() == null) return;
        // Đã chọn dải ngang thì giữ chỗ cho nó, để hàng phím không nhảy lên xuống khi gõ.
        if (shown == 0 && (Prefs.on(prefs, Prefs.FLOAT) || direct())) {
            hidePopup();
            if (candidates.getParent() == root) root.removeView(candidates);
            return;
        }
        if (candidates.docked) {
            hidePopup();
            if (candidates.getParent() == null) root.addView(candidates, 1);
            return;
        }
        if (candidates.getParent() == root) root.removeView(candidates);
        int screen = getResources().getDisplayMetrics().widthPixels;
        int width = Math.min(screen - candidates.dp(12), candidates.dp(400 * candidates.size));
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
            if (!viet && code >= KeyEvent.KEYCODE_1 && code <= KeyEvent.KEYCODE_9) { pick(code - KeyEvent.KEYCODE_1); return true; }
        }
        int ch = e.getUnicodeChar();
        if (direct()) return super.onKeyDown(code, e);
        if (ch >= 'a' && ch <= 'z' || viet && Character.isLetter(ch) || PUNCTUATION.containsKey((char) ch) || composing && ch > ' ') {
            type((char) ch);
            return true;
        }
        return super.onKeyDown(code, e);
    }

    // --- Hàng phím
    private void drawKeys() {
        if (keys == null) return;
        keys.removeAllViews();
        if (numeric()) {
            for (String r : new String[] {"123", "456", "789", ".0"}) {
                LinearLayout row = row();
                for (char ch : r.toCharArray()) key(row, String.valueOf(ch), 0, 1, false, () -> type(ch));
                if (r.length() == 2) key(row, "Xoá", R.drawable.ic_back, 1, true, this::delete).repeats = true;
            }
            return;
        }
        String[] rows = page == 0 ? new String[] {"qwertyuiop", "asdfghjkl", "zxcvbnm"}
                : page == 1 ? new String[] {"1234567890", "-/:;()&@\"", ".,?!'"} : new String[] {"[]{}#%^*+=", "_\\|~<>€$¥", ".,?!'"};
        for (int r = 0; r < 3; r++) {
            LinearLayout row = row();
            if (r == 1 && page == 0) row.addView(new View(this), new LinearLayout.LayoutParams(0, -1, .5f));
            if (r == 2 && page == 0) key(row, "Shift", new int[] {R.drawable.ic_shift, R.drawable.ic_shift_on, R.drawable.ic_caps}[shift], 1.5f, true, this::shift);
            else if (r == 2) key(row, page == 1 ? "#+=" : "123", 0, 1.5f, true, () -> { page = 3 - page; drawKeys(); });
            for (int i = 0; i < rows[r].length(); i++) {
                char ch = shift > 0 ? Character.toUpperCase(rows[r].charAt(i)) : rows[r].charAt(i);
                Key k = key(row, String.valueOf(ch), 0, 1, false, () -> type(ch));
                k.bubble = true;
                if (r == 0 && page == 0) {
                    String digit = String.valueOf((i + 1) % 10);
                    k.corner(digit);
                    k.hold = () -> {
                        // Lúc chạm xuống chữ đã ra rồi, nên đổi nó thành số.
                        if (!Prefs.on(prefs, Prefs.RELEASE)) delete();
                        InputConnection ic = getCurrentInputConnection();
                        if (ic == null) return;
                        finish();
                        insert(ic, digit);
                        refresh();
                    };
                }
            }
            if (r == 2) key(row, "Xoá", R.drawable.ic_back, 1.5f, true, this::delete).repeats = true;
            if (r == 1 && page == 0) row.addView(new View(this), new LinearLayout.LayoutParams(0, -1, .5f));
        }
        LinearLayout last = row();
        key(last, page == 0 ? "123" : "abc", 0, 1.3f, true, () -> { page = page == 0 ? 1 : 0; drawKeys(); });
        key(last, "Đổi bàn phím", R.drawable.ic_globe, 1.1f, true, null).hold = () -> getSystemService(InputMethodManager.class).showInputMethodPicker();
        ((Key) last.getChildAt(1)).tap = this::switchKeyboard;
        if (!direct()) key(last, viet ? "Việt" : "中", 0, 1.3f, true, () -> {
            finish();
            viet = !viet;
            shift = 0;
            prefs.edit().putBoolean(Prefs.VIET, viet).apply();
            drawKeys();
            refresh();
        }).setContentDescription(viet ? "Đang gõ tiếng Việt, chạm để gõ tiếng Trung" : "Đang gõ tiếng Trung, chạm để gõ tiếng Việt");
        Key space = key(last, "dấu cách", 0, 4, false, null);
        space.tap = this::space;
        space.slide = this::move;
        boolean cn = !viet && !direct();
        key(last, cn ? "，" : ",", 0, .9f, false, () -> type(','));
        key(last, cn ? "。" : ".", 0, .9f, false, () -> type('.'));
        EditorInfo e = getCurrentInputEditorInfo();
        int action = e == null || (e.imeOptions & EditorInfo.IME_FLAG_NO_ENTER_ACTION) != 0 ? 0 : e.imeOptions & EditorInfo.IME_MASK_ACTION;
        int image = action == EditorInfo.IME_ACTION_SEARCH ? R.drawable.ic_search : action == EditorInfo.IME_ACTION_SEND ? R.drawable.ic_send
                : action == EditorInfo.IME_ACTION_DONE ? R.drawable.ic_done
                : action == EditorInfo.IME_ACTION_GO || action == EditorInfo.IME_ACTION_NEXT ? R.drawable.ic_next : R.drawable.ic_enter;
        key(last, "Enter", image, 1.5f, true, this::enter);
    }

    private void shift() {
        long now = SystemClock.uptimeMillis();
        shift = now - shiftAt < 350 ? 2 : shift == 0 ? 1 : 0;
        shiftAt = now;
        drawKeys();
    }

    @SuppressWarnings("deprecation")
    private void switchKeyboard() {
        if (Build.VERSION.SDK_INT >= 28) switchToNextInputMethod(false);
        else getSystemService(InputMethodManager.class).switchToNextInputMethod(getWindow().getWindow().getAttributes().token, false);
    }

    private LinearLayout row() {
        LinearLayout row = new LinearLayout(this);
        boolean wide = getResources().getConfiguration().orientation == Configuration.ORIENTATION_LANDSCAPE;
        float height = (wide ? 40 : 54) * Prefs.number(prefs, Prefs.HEIGHT) / 100f;
        keys.addView(row, new LinearLayout.LayoutParams(-1, candidates.dp(height)));
        return row;
    }

    private Key key(LinearLayout row, String label, int image, float weight, boolean special, Runnable down) {
        Key k = new Key(label, image, special);
        k.down = down;
        row.addView(k, new LinearLayout.LayoutParams(0, -1, weight));
        return k;
    }

    private void click(View v) {
        if (Prefs.on(prefs, Prefs.HAPTIC)) v.performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP);
        int kind = Prefs.number(prefs, Prefs.SOUND);
        float volume = Prefs.number(prefs, Prefs.VOLUME) / 100f;
        if (kind == 1) getSystemService(AudioManager.class).playSoundEffect(AudioManager.FX_KEYPRESS_STANDARD, volume);
        else if (sounds != null) sounds.play(click, volume, volume, 1, 0, 1);
    }

    /** Một phím. Vùng chạm phủ cả khe giữa các phím nên không có điểm chết. */
    private final class Key extends FrameLayout {
        /** `down` nhận lúc chạm xuống, `tap` chỉ khi nhả tay mà chưa giữ hay kéo. */
        Runnable down, tap, hold;
        IntConsumer slide;
        boolean bubble, repeats;
        private final String label;
        private long last;
        private boolean spent;
        private float start;
        private int steps;
        private final View cap;

        Key(String label, int image, boolean special) {
            super(PinVietService.this);
            this.label = label;
            if (image != 0) {
                ImageView v = new ImageView(getContext());
                v.setImageResource(image);
                v.setImageTintList(ColorStateList.valueOf(candidates.ink));
                v.setScaleType(ImageView.ScaleType.CENTER);
                cap = v;
            } else {
                TextView t = candidates.text(label, label.length() > 1 ? 14 : 22, candidates.ink);
                t.setSingleLine();
                t.setGravity(Gravity.CENTER);
                cap = t;
            }
            cap.setBackground(candidates.round(special ? candidates.dim & 0x55FFFFFF : candidates.card, 8));
            LayoutParams lp = new LayoutParams(-1, -1);
            int x = candidates.dp(2.5f), y = candidates.dp(4);
            lp.setMargins(x, y, x, y);
            addView(cap, lp);
            setContentDescription(label);
            // Trình đọc màn hình bấm bằng performClick, không qua chạm.
            setOnClickListener(v -> { if (down != null) down.run(); else if (tap != null) tap.run(); });
        }

        void corner(String s) {
            TextView t = candidates.text(s, 9, candidates.dim);
            LayoutParams lp = new LayoutParams(-2, -2, Gravity.TOP | Gravity.END);
            lp.setMargins(0, candidates.dp(6), candidates.dp(6), 0);
            addView(t, lp);
        }

        @Override public boolean onTouchEvent(MotionEvent e) {
            boolean release = Prefs.on(prefs, Prefs.RELEASE) && !repeats;
            switch (e.getActionMasked()) {
                case MotionEvent.ACTION_DOWN:
                    // Ngón tay run chạm hai lần liền thì chỉ tính một.
                    spent = e.getEventTime() - last < Prefs.number(prefs, Prefs.BOUNCE);
                    last = e.getEventTime();
                    start = e.getRawX();
                    steps = 0;
                    if (spent) return true;
                    cap.setAlpha(.55f);
                    click(this);
                    if (bubble) showBubble();
                    if (hold != null || repeats) timer.postDelayed(held, Prefs.number(prefs, Prefs.HOLD));
                    if (down != null && !release) down.run();
                    return true;
                case MotionEvent.ACTION_MOVE:
                    if (slide == null || spent && steps == 0) return true;
                    float dx = (e.getRawX() - start) / getResources().getDisplayMetrics().density;
                    if (steps == 0 && Math.abs(dx) < 14) return true;
                    int n = Math.round(dx / 9 * Prefs.number(prefs, Prefs.SLIDE) / 100f);
                    if (n != steps) { slide.accept(n - steps); steps = n; }
                    spent = true;
                    if (steps == 0) steps = dx < 0 ? -1 : 1;
                    return true;
                case MotionEvent.ACTION_UP:
                case MotionEvent.ACTION_CANCEL:
                    timer.removeCallbacks(held);
                    PinVietService.this.bubble.setVisibility(INVISIBLE);
                    cap.setAlpha(1);
                    if (!spent && e.getActionMasked() == MotionEvent.ACTION_UP) {
                        if (tap != null) tap.run();
                        else if (release && down != null) down.run();
                    }
                    return true;
                default:
                    return super.onTouchEvent(e);
            }
        }

        private final Runnable held = new Runnable() {
            @Override public void run() {
                if (hold != null) { spent = true; hold.run(); return; }
                down.run();
                timer.postDelayed(this, Prefs.number(prefs, Prefs.AGAIN));
            }
        };

        private void showBubble() {
            int[] a = new int[2], b = new int[2];
            getLocationOnScreen(a);
            outer.getLocationOnScreen(b);
            TextView t = PinVietService.this.bubble;
            t.setText(label);
            t.setX(Math.max(0, Math.min(a[0] - b[0] + (getWidth() - candidates.dp(50)) / 2f, outer.getWidth() - candidates.dp(50))));
            t.setY(Math.max(0, a[1] - b[1] - candidates.dp(48)));
            t.setVisibility(VISIBLE);
        }
    }
}
