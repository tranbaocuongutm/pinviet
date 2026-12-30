package org.pinviet.ime;

import android.app.Activity;
import android.content.Intent;
import android.os.Bundle;
import android.provider.Settings;
import android.view.inputmethod.InputMethodManager;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.TextView;

/** Màn hình bật bàn phím và ô gõ thử. */
public final class SetupActivity extends Activity {
    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        LinearLayout box = new LinearLayout(this);
        box.setOrientation(LinearLayout.VERTICAL);
        int p = Math.round(20 * getResources().getDisplayMetrics().density);
        box.setPadding(p, p, p, p);
        box.setFitsSystemWindows(true);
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
        setContentView(box);
    }
}
