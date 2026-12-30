package org.pinviet.ime;

import android.app.Activity;
import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.graphics.Typeface;
import android.net.Uri;
import android.os.Bundle;
import android.provider.Settings;
import android.text.Html;
import android.view.inputmethod.InputMethodManager;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import java.io.BufferedReader;
import java.io.IOException;
import java.io.InputStreamReader;
import java.io.UncheckedIOException;
import java.nio.charset.StandardCharsets;

/** Màn hình bật bàn phím và ô gõ thử. */
public final class SetupActivity extends Activity {
    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        LinearLayout box = new LinearLayout(this);
        box.setOrientation(LinearLayout.VERTICAL);
        int p = Math.round(20 * getResources().getDisplayMetrics().density);
        box.setPadding(p, p, p, p);
        TextView t = new TextView(this);
        t.setText("Bật PinViet trong danh sách bàn phím, sau đó chọn PinViet làm bàn phím đang dùng.");
        t.setTextSize(17);
        box.addView(t);
        Button on = new Button(this);
        on.setText("1. Bật bàn phím");
        on.setOnClickListener(v -> startActivity(new Intent(Settings.ACTION_INPUT_METHOD_SETTINGS)));
        box.addView(on);
        Button choose = new Button(this);
        choose.setText("2. Chọn PinViet");
        choose.setOnClickListener(v -> getSystemService(InputMethodManager.class).showInputMethodPicker());
        box.addView(choose);
        EditText e = new EditText(this);
        e.setHint("Gõ thử: woaiyuenan");
        e.setTextSize(22);
        e.setMinLines(5);
        box.addView(e);
        addCredits(box);
        ScrollView page = new ScrollView(this);
        page.setFillViewport(true);
        page.setFitsSystemWindows(true);
        page.addView(box);
        setContentView(page);
    }

    /** Ghi công đọc từ ghi-cong.txt, một tệp dùng chung cho mọi hệ máy. */
    private void addCredits(LinearLayout box) {
        int gap = Math.round(10 * getResources().getDisplayMetrics().density);
        String group = "";
        try (BufferedReader in = new BufferedReader(new InputStreamReader(getAssets().open("ghi-cong.txt"), StandardCharsets.UTF_8))) {
            for (String line; (line = in.readLine()) != null; ) {
                String[] c = line.split("\\|");
                if (c.length != 4) continue;
                if (!c[0].equals(group)) {
                    group = c[0];
                    TextView h = new TextView(this);
                    h.setText(group);
                    h.setTextSize(18);
                    h.setTypeface(null, Typeface.BOLD);
                    h.setPadding(0, 2 * gap, 0, 0);
                    box.addView(h);
                }
                TextView t = new TextView(this);
                t.setText(Html.fromHtml("<b>" + Html.escapeHtml(c[1]) + "</b><br>" + Html.escapeHtml(c[2]), Html.FROM_HTML_MODE_LEGACY));
                t.setTextSize(15);
                t.setPadding(0, gap, 0, gap);
                Intent open = new Intent(Intent.ACTION_VIEW, Uri.parse(c[3]));
                t.setOnClickListener(v -> {
                    try { startActivity(open); } catch (ActivityNotFoundException e) { /* máy không có trình duyệt */ }
                });
                box.addView(t);
            }
        } catch (IOException e) {
            throw new UncheckedIOException(e); // tệp nằm trong gói cài, thiếu là lỗi đóng gói
        }
    }
}
