package org.pinviet.ime;

import android.content.Context;
import android.content.res.Configuration;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.text.TextUtils;
import android.view.Gravity;
import android.view.View;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import java.util.List;
import java.util.function.IntConsumer;

/** Ma trận ứng viên kèm lời khuyên. Nằm trong khung nổi hoặc ngay trên hàng phím. */
final class CandidateView extends LinearLayout {
    static final int COLUMNS = 4;
    private final LinearLayout grid;
    private final TextView tip;
    private final ScrollView scroll;
    private final IntConsumer pick;
    final int ink, dim, card, back;

    CandidateView(Context c, IntConsumer pick) {
        super(c);
        this.pick = pick;
        boolean dark = (getResources().getConfiguration().uiMode & Configuration.UI_MODE_NIGHT_MASK)
                == Configuration.UI_MODE_NIGHT_YES;
        ink = dark ? 0xFFEEF2EF : 0xFF18201C;
        dim = dark ? 0xFFA3AEA8 : 0xFF5B6661;
        card = dark ? 0xFF3A4440 : 0xFFFFFFFF;
        back = dark ? 0xFF252C29 : 0xFFE3E7E4;
        setOrientation(VERTICAL);
        setPadding(dp(4), dp(4), dp(4), dp(4));
        setBackground(round(back, 10));
        tip = text("", 12, ink);
        tip.setMaxLines(3);
        tip.setPadding(dp(6), 0, dp(6), dp(4));
        addView(tip);
        grid = new LinearLayout(c);
        grid.setOrientation(VERTICAL);
        scroll = new ScrollView(c);
        scroll.addView(grid);
        addView(scroll, new LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.WRAP_CONTENT));
    }

    int dp(float v) { return Math.round(v * getResources().getDisplayMetrics().density); }

    GradientDrawable round(int color, float radius) {
        GradientDrawable d = new GradientDrawable();
        d.setColor(color);
        d.setCornerRadius(dp(radius));
        return d;
    }

    private TextView text(String s, float sp, int color) {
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

    void show(List<Engine.Candidate> list, String advice) {
        tip.setText(advice);
        tip.setVisibility(TextUtils.isEmpty(advice) ? GONE : VISIBLE);
        grid.removeAllViews();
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
        lp.height = grid.getChildCount() > 2 ? dp(148) : LayoutParams.WRAP_CONTENT;
        scroll.setLayoutParams(lp);
        scroll.scrollTo(0, 0);
    }

    private void pad(LinearLayout row, int used) {
        if (row != null && used < COLUMNS) row.addView(new View(getContext()), weight(COLUMNS - used));
    }

    private LayoutParams weight(int span) {
        LayoutParams lp = new LayoutParams(0, dp(56), span);
        lp.setMargins(dp(2), dp(2), dp(2), dp(2));
        return lp;
    }

    private View cell(Engine.Candidate c, int i, boolean first) {
        LinearLayout b = new LinearLayout(getContext());
        b.setOrientation(VERTICAL);
        b.setGravity(Gravity.CENTER);
        b.setPadding(dp(3), 0, dp(3), 0);
        GradientDrawable bg = round(card, 7);
        if (first) bg.setStroke(dp(2), 0xFF0F8A60);
        b.setBackground(bg);
        b.addView(line(c.pinyin, 11, dim));
        TextView han = line(c.text, 20, ink);
        han.setTypeface(Typeface.DEFAULT);
        han.setTextLocale(java.util.Locale.SIMPLIFIED_CHINESE);
        b.addView(han);
        b.addView(line(c.gloss, 11, ink));
        b.setContentDescription(c.text + ", " + c.gloss);
        b.setOnClickListener(v -> pick.accept(i));
        return b;
    }
}
