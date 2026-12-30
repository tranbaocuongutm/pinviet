package org.pinviet.ime;

import android.Manifest;
import android.app.Activity;
import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.content.res.ColorStateList;
import android.graphics.Typeface;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.provider.Settings;
import android.view.Gravity;
import android.view.Window;
import android.view.View;
import android.view.inputmethod.InputMethodInfo;
import android.view.inputmethod.InputMethodManager;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.SeekBar;
import android.widget.Switch;
import android.widget.TextView;
import java.io.BufferedReader;
import java.io.IOException;
import java.io.InputStreamReader;
import java.io.UncheckedIOException;
import java.nio.charset.StandardCharsets;

/** Bật bàn phím, gõ thử, tuỳ chỉnh và ghi công. */
public final class SetupActivity extends Activity {
    /** Bàn phím mở màn này để hỏi quyền micro. */
    static final String MIC = "mic";
    private SharedPreferences prefs;
    private CandidateView look; // mượn bảng màu của bàn phím
    private LinearLayout page, card;
    private TextView enable, choose;

    @Override protected void onCreate(Bundle state) {
        requestWindowFeature(Window.FEATURE_NO_TITLE);
        super.onCreate(state);
        prefs = Prefs.of(this);
        look = new CandidateView(this, i -> {});
        look.tintBars(getWindow());
        page = new LinearLayout(this);
        page.setOrientation(LinearLayout.VERTICAL);
        page.setPadding(dp(16), dp(20), dp(16), dp(24));
        TextView title = text("PinViet", 32, look.ink);
        title.setTypeface(null, Typeface.BOLD);
        page.addView(title);

        section("Bật bàn phím");
        enable = button("", () -> startActivity(new Intent(Settings.ACTION_INPUT_METHOD_SETTINGS)));
        choose = button("", () -> getSystemService(InputMethodManager.class).showInputMethodPicker());
        EditText e = new EditText(this);
        e.setHint("Gõ thử: woaiyuenan");
        e.setTextSize(22);
        e.setMinLines(2);
        e.setBackgroundTintList(ColorStateList.valueOf(CandidateView.BRAND));
        card.addView(e);

        section("Âm thanh và rung");
        choice(Prefs.SOUND, "Tiếng phím", "Tắt", "Hệ thống", "Êm", "Phím cơ");
        slider(Prefs.VOLUME, "Âm lượng", 10, 100, 10, "%");
        toggle(Prefs.HAPTIC, "Rung nhẹ khi gõ", "");
        section("Độ nhạy");
        toggle(Prefs.RELEASE, "Nhả tay mới nhận chữ", "Tắt thì nhận ngay lúc chạm, gõ nhanh hơn");
        slider(Prefs.BOUNCE, "Bỏ qua chạm đúp", 0, 150, 10, "ms");
        slider(Prefs.SLIDE, "Tốc độ dời con trỏ", 50, 200, 10, "%");
        section("Độ dừng");
        slider(Prefs.HOLD, "Giữ phím bao lâu", 200, 800, 50, "ms");
        slider(Prefs.AGAIN, "Nhịp xoá liên tục", 30, 160, 10, "ms");
        section("Khung bàn phím");
        toggle(Prefs.FLOAT, "Gợi ý nổi ngay tại con trỏ", "Tắt thì gợi ý thành dải trượt ngang trên hàng phím");
        slider(Prefs.HEIGHT, "Chiều cao phím", 85, 120, 5, "%");
        slider(Prefs.SIZE, "Cỡ chữ gợi ý", 85, 130, 5, "%");
        section("Gõ chữ");
        toggle(Prefs.GUESS, "Đoán từ kế tiếp", "");
        toggle(Prefs.FUZZY, "Bỏ qua lẫn z/zh, c/ch, s/sh", "");
        toggle(Prefs.TRADITIONAL, "Ra chữ phồn thể", "");
        section("Thói quen");
        card.addView(text("PinViet học từ cách bạn gõ và chỉ lưu trên máy này. Ô mật khẩu và cửa sổ ẩn danh thì không học.", 14, look.dim));
        TextView[] forget = new TextView[1];
        forget[0] = button("Quên thói quen gõ", () -> {
            prefs.edit().putBoolean(Prefs.FORGET, true).apply();
            forget[0].setText("Sẽ quên khi mở bàn phím lần tới");
        });
        button("Trả tuỳ chỉnh về mặc định", () -> {
            boolean pending = prefs.getBoolean(Prefs.FORGET, false);
            prefs.edit().clear().putBoolean(Prefs.FORGET, pending).apply();
            recreate();
        });
        addCredits();

        ScrollView scroll = new ScrollView(this);
        scroll.setFillViewport(true);
        scroll.setFitsSystemWindows(true);
        scroll.setBackgroundColor(look.back);
        scroll.addView(page);
        setContentView(scroll);
        askMic(getIntent());
    }

    @Override protected void onNewIntent(Intent i) {
        super.onNewIntent(i);
        askMic(i);
    }

    private void askMic(Intent i) {
        if (!i.getBooleanExtra(MIC, false)) return;
        i.removeExtra(MIC);
        requestPermissions(new String[] {Manifest.permission.RECORD_AUDIO}, 1);
    }

    /** Cho phép rồi thì về lại chỗ đang gõ. Đã từ chối hẳn thì máy không hỏi nữa, phải mở trang quyền. */
    @Override public void onRequestPermissionsResult(int code, String[] names, int[] results) {
        if (results.length == 0) return;
        if (results[0] == PackageManager.PERMISSION_GRANTED) moveTaskToBack(true);
        else if (!shouldShowRequestPermissionRationale(names[0])) {
            startActivity(new Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", getPackageName(), null)));
        }
    }

    /** Từ Cài đặt hay hộp chọn bàn phím quay lại thì đánh dấu bước đã xong. */
    @Override public void onWindowFocusChanged(boolean focused) {
        super.onWindowFocusChanged(focused);
        boolean on = false;
        for (InputMethodInfo i : getSystemService(InputMethodManager.class).getEnabledInputMethodList()) on |= i.getPackageName().equals(getPackageName());
        String now = Settings.Secure.getString(getContentResolver(), Settings.Secure.DEFAULT_INPUT_METHOD);
        boolean chosen = now != null && now.startsWith(getPackageName() + "/");
        mark(enable, on, on ? "Đã bật PinViet" : "1. Bật PinViet trong danh sách");
        mark(choose, chosen, chosen ? "Đang dùng PinViet" : "2. Chọn PinViet làm bàn phím");
    }

    private void mark(TextView b, boolean done, String label) {
        b.setText(label);
        b.setTextColor(done ? look.ink : 0xFFFFFFFF);
        b.setBackground(look.round(done ? look.back : CandidateView.BRAND, 14));
        b.setCompoundDrawablesRelativeWithIntrinsicBounds(done ? R.drawable.ic_done : 0, 0, 0, 0);
        b.setCompoundDrawableTintList(ColorStateList.valueOf(CandidateView.BRAND));
        b.setPadding(dp(16), 0, dp(done ? 40 : 16), 0);
    }

    private int dp(float v) { return look.dp(v); }
    private TextView text(String s, float size, int color) {
        TextView t = look.text(s, size, color);
        t.setLineSpacing(0, 1.15f);
        return t;
    }

    private void section(String name) {
        TextView h = text(name, 15, look.dim);
        h.setTypeface(null, Typeface.BOLD);
        h.setPadding(dp(12), dp(22), 0, dp(8));
        if (Build.VERSION.SDK_INT >= 28) h.setAccessibilityHeading(true);
        page.addView(h);
        card = new LinearLayout(this);
        card.setOrientation(LinearLayout.VERTICAL);
        card.setPadding(dp(16), dp(12), dp(16), dp(12));
        card.setBackground(look.round(look.card, 20));
        page.addView(card);
    }

    private TextView button(String label, Runnable action) {
        TextView b = text(label, 16, look.ink);
        b.setGravity(Gravity.CENTER);
        b.setBackground(look.round(look.back, 14));
        b.setOnClickListener(v -> action.run());
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-1, dp(50));
        lp.setMargins(0, dp(5), 0, dp(5));
        card.addView(b, lp);
        return b;
    }

    private void toggle(String key, String name, String detail) {
        Switch s = new Switch(this);
        s.setText(detail.isEmpty() ? name : name + "\n" + detail);
        s.setTextSize(16);
        s.setTextColor(look.ink);
        s.setMinHeight(dp(50));
        int[][] states = {{android.R.attr.state_checked}, {}};
        s.setThumbTintList(new ColorStateList(states, new int[] {CandidateView.BRAND, 0xFFF4F6F5}));
        s.setTrackTintList(new ColorStateList(states, new int[] {CandidateView.BRAND, look.dim}));
        s.setChecked(Prefs.on(prefs, key));
        s.setOnCheckedChangeListener((v, on) -> prefs.edit().putBoolean(key, on).apply());
        card.addView(s, new LinearLayout.LayoutParams(-1, -2));
    }

    private void slider(String key, String name, int least, int most, int step, String unit) {
        TextView t = text("", 16, look.ink);
        t.setPadding(0, dp(8), 0, 0);
        SeekBar bar = new SeekBar(this);
        bar.setMax((most - least) / step);
        bar.setContentDescription(name);
        bar.setProgressTintList(ColorStateList.valueOf(CandidateView.BRAND));
        bar.setThumbTintList(ColorStateList.valueOf(CandidateView.BRAND));
        SeekBar.OnSeekBarChangeListener l = new SeekBar.OnSeekBarChangeListener() {
            @Override public void onProgressChanged(SeekBar b, int n, boolean byUser) {
                int v = least + n * step;
                t.setText(name + ": " + (v == 0 ? "tắt" : v + " " + unit));
                if (byUser) prefs.edit().putInt(key, v).apply();
            }
            @Override public void onStartTrackingTouch(SeekBar b) {}
            @Override public void onStopTrackingTouch(SeekBar b) {}
        };
        bar.setOnSeekBarChangeListener(l);
        bar.setProgress((Prefs.number(prefs, key) - least) / step);
        l.onProgressChanged(bar, bar.getProgress(), false);
        card.addView(t);
        card.addView(bar, new LinearLayout.LayoutParams(-1, dp(40)));
    }

    private void choice(String key, String name, String... labels) {
        TextView t = text(name, 16, look.ink);
        t.setPadding(0, dp(6), 0, dp(6));
        card.addView(t);
        LinearLayout row = new LinearLayout(this);
        row.setBackground(look.round(look.back, 12));
        row.setPadding(dp(3), dp(3), dp(3), dp(3));
        for (int i = 0; i < labels.length; i++) {
            int n = i;
            TextView b = text(labels[i], 14, look.ink);
            b.setGravity(Gravity.CENTER);
            b.setOnClickListener(v -> { prefs.edit().putInt(key, n).apply(); paint(row, n); });
            row.addView(b, new LinearLayout.LayoutParams(0, dp(42), 1));
        }
        paint(row, Prefs.number(prefs, key));
        card.addView(row);
    }

    private void paint(LinearLayout row, int chosen) {
        for (int i = 0; i < row.getChildCount(); i++) {
            TextView b = (TextView) row.getChildAt(i);
            b.setSelected(i == chosen);
            b.setTextColor(i == chosen ? 0xFFFFFFFF : look.ink);
            b.setBackground(i == chosen ? look.round(CandidateView.BRAND, 10) : null);
        }
    }

    /** Ghi công đọc từ ghi-cong.txt, một tệp dùng chung cho mọi hệ máy. */
    private void addCredits() {
        String group = "";
        try (BufferedReader in = new BufferedReader(new InputStreamReader(getAssets().open("ghi-cong.txt"), StandardCharsets.UTF_8))) {
            for (String line; (line = in.readLine()) != null; ) {
                String[] c = line.split("\\|");
                if (c.length != 4) continue;
                if (!c[0].equals(group)) section(group = c[0]);
                TextView name = text(c[1], 16, look.ink), what = text(c[2], 14, look.dim);
                name.setTypeface(null, Typeface.BOLD);
                LinearLayout item = new LinearLayout(this);
                item.setOrientation(LinearLayout.VERTICAL);
                item.setPadding(0, dp(8), 0, dp(8));
                item.addView(name);
                item.addView(what);
                Intent open = new Intent(Intent.ACTION_VIEW, Uri.parse(c[3]));
                item.setOnClickListener((View v) -> {
                    try { startActivity(open); } catch (ActivityNotFoundException e) { /* máy không có trình duyệt */ }
                });
                card.addView(item);
            }
        } catch (IOException e) {
            throw new UncheckedIOException(e); // tệp nằm trong gói cài, thiếu là lỗi đóng gói
        }
    }
}
