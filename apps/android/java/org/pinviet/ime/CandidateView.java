package org.pinviet.ime;

import android.content.Context;
import android.content.res.Configuration;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.text.TextUtils;
import android.view.Gravity;
import android.view.View;
import android.view.Window;
import android.widget.HorizontalScrollView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import java.util.List;
import java.util.function.IntConsumer;

/**
 * Ứng viên kèm lời khuyên. Trong khung nổi thì xếp thành ma trận, trên hàng phím thì thành
 * một dải trượt ngang.
 */
final class CandidateView extends LinearLayout {
    static final int COLUMNS = 4;
    static final int BRAND = 0xFF0F8A60;
    private final LinearLayout grid, strip;
    private final HorizontalScrollView slider;
    /** Cỡ chữ gợi ý so với bình thường. */
    float size = 1;
    boolean docked;
    private List<Engine.Candidate> list = List.of();
    private final TextView tip;
    private final ScrollView scroll;
    private final IntConsumer pick;
    final int ink, dim, card, back;
    private final boolean dark;

    CandidateView(Context c, IntConsumer pick) {
        super(c);
        this.pick = pick;
        dark = (getResources().getConfiguration().uiMode & Configuration.UI_MODE_NIGHT_MASK)
                == Configuration.UI_MODE_NIGHT_YES;
        ink = dark ? 0xFFEEF2EF : 0xFF18201C;
        dim = dark ? 0xFFA3AEA8 : 0xFF5B6661;
        card = dark ? 0xFF3A4440 : 0xFFFFFFFF;
        back = dark ? 0xFF252C29 : 0xFFE3E7E4;
        setOrientation(VERTICAL);
        setPadding(dp(4), dp(4), dp(4), dp(4));
        tip = text("", 12, ink);
        tip.setMaxLines(4);
        tip.setPadding(dp(6), 0, dp(6), dp(4));
        addView(tip);
        grid = new LinearLayout(c);
        grid.setOrientation(VERTICAL);
        scroll = new ScrollView(c);
        scroll.addView(grid);
        addView(scroll, new LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.WRAP_CONTENT));
        strip = new LinearLayout(c);
        slider = new HorizontalScrollView(c);
        slider.setHorizontalScrollBarEnabled(false);
        slider.addView(strip);
        addView(slider, new LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.WRAP_CONTENT));
    }

    /** Nút hệ thống trên nền sáng phải đậm màu mới thấy được. */
    @SuppressWarnings("deprecation") // cách mới chỉ có từ Android 11
    void tintBars(Window w) {
        if (w == null || dark) return;
        View v = w.getDecorView();
        v.setSystemUiVisibility(v.getSystemUiVisibility() | SYSTEM_UI_FLAG_LIGHT_STATUS_BAR | SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR);
    }

    int dp(float v) { return Math.round(v * getResources().getDisplayMetrics().density); }

    GradientDrawable round(int color, float radius) {
        GradientDrawable d = new GradientDrawable();
        d.setColor(color);
        d.setCornerRadius(dp(radius));
        return d;
    }

    TextView text(String s, float sp, int color) {
        TextView t = new TextView(getContext());
        t.setText(s);
        t.setTextSize(sp);
        t.setTextColor(color);
        t.setIncludeFontPadding(false);
        return t;
    }

    private TextView line(String s, float sp, int color) {
        TextView t = text(s, sp, color);
        t.setSingleLine();
        t.setEllipsize(TextUtils.TruncateAt.END);
        t.setGravity(Gravity.CENTER);
        return t;
    }

    String at(int i) { return list.get(i).text; }

    void show(List<Engine.Candidate> list, String advice) {
        this.list = list;
        GradientDrawable panel = round(back, docked ? 10 : 16);
        if (!docked) panel.setStroke(Math.max(1, dp(0.75f)), dim & 0x00FFFFFF | 0x55000000);
        setBackground(panel);
        tip.setText(advice);
        tip.setVisibility(TextUtils.isEmpty(advice) ? GONE : VISIBLE);
        tip.setMaxLines(docked ? 2 : 4);
        grid.removeAllViews();
        strip.removeAllViews();
        scroll.setVisibility(docked ? GONE : VISIBLE);
        slider.setVisibility(docked ? VISIBLE : GONE);
        if (docked) {
            strip.setMinimumHeight(dp(56 * size) + 2 * dp(2));
            for (int i = 0; i < list.size(); i++) {
                View v = cell(list.get(i), i, i == 0);
                v.setMinimumWidth(dp(66));
                LayoutParams lp = new LayoutParams(LayoutParams.WRAP_CONTENT, dp(56 * size));
                lp.setMargins(dp(2), dp(2), dp(2), dp(2));
                strip.addView(v, lp);
            }
            slider.scrollTo(0, 0);
            return;
        }
        LinearLayout row = null;
        int used = COLUMNS;
        for (int i = 0; i < list.size(); i++) {
            Engine.Candidate c = list.get(i);
            int n = c.text.codePointCount(0, c.text.length());
            int span = n > 6 ? 4 : n > 3 ? 2 : 1;
            if (used + span > COLUMNS) {
                pad(row, used);
                row = new LinearLayout(getContext());
                grid.addView(row);
                used = 0;
            }
            row.addView(cell(c, i, i == 0), weight(span));
            used += span;
        }
        pad(row, used);
        // Tối đa hai hàng rưỡi để thấy là còn cuộn được.
        LayoutParams lp = (LayoutParams) scroll.getLayoutParams();
        lp.height = grid.getChildCount() > 2 ? dp(148 * size) : LayoutParams.WRAP_CONTENT;
        scroll.setLayoutParams(lp);
        scroll.scrollTo(0, 0);
    }

    private void pad(LinearLayout row, int used) {
        if (row != null && used < COLUMNS) row.addView(new View(getContext()), weight(COLUMNS - used));
    }

    private LayoutParams weight(int span) {
        LayoutParams lp = new LayoutParams(0, dp(56 * size), span);
        lp.setMargins(dp(2), dp(2), dp(2), dp(2));
        return lp;
    }

    private View cell(Engine.Candidate c, int i, boolean first) {
        LinearLayout b = new LinearLayout(getContext());
        b.setOrientation(VERTICAL);
        b.setGravity(Gravity.CENTER);
        b.setPadding(dp(docked ? 8 : 3), 0, dp(docked ? 8 : 3), 0);
        GradientDrawable bg = round(card, 7);
        if (first) bg.setStroke(dp(2), BRAND);
        b.setBackground(bg);
        TextView han = line(c.text, 20 * size, ink);
        han.setTypeface(Typeface.DEFAULT);
        han.setTextLocale(java.util.Locale.SIMPLIFIED_CHINESE);
        b.addView(han);
        b.addView(line(c.pinyin, 11 * size, dim));
        TextView gloss = line(c.gloss, 11 * size, ink);
        gloss.setMaxWidth(dp(190));
        b.addView(gloss);
        b.setContentDescription(c.text + ", " + c.pinyin + ", " + c.gloss);
        b.setOnClickListener(v -> pick.accept(i));
        return b;
    }
}
