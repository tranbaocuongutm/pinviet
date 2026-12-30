package org.pinviet.ime;

import android.content.Context;
import android.content.SharedPreferences;

/** Mọi tuỳ chỉnh và giá trị mặc định, dùng chung cho bàn phím và màn Cài đặt. */
final class Prefs {
    /** 0 tắt, 1 hệ thống, 2 êm, 3 phím cơ. */
    static final String SOUND = "sound", VOLUME = "volume", HAPTIC = "haptic";
    /** Nhả tay mới nhận chữ; các số dưới tính bằng mili giây. */
    static final String RELEASE = "release", BOUNCE = "bounce", HOLD = "hold", AGAIN = "again";
    /** Phần trăm. */
    static final String SLIDE = "slide", HEIGHT = "height", SIZE = "size";
    /** Khung gợi ý nổi tại con trỏ, hay nằm trên hàng phím. */
    static final String FLOAT = "float";
    static final String GUESS = "guess", FUZZY = "fuzzy", TRADITIONAL = "traditional", VIET = "viet";
    /** Đổi giá trị này là nhờ bàn phím quên hết thói quen. */
    static final String FORGET = "forget";

    static SharedPreferences of(Context c) { return c.getSharedPreferences("pinviet", Context.MODE_PRIVATE); }

    static int number(SharedPreferences s, String key) {
        int usual;
        switch (key) {
            case SOUND: usual = 1; break;
            case VOLUME: usual = 50; break;
            case HOLD: usual = 400; break;
            case AGAIN: usual = 60; break;
            case SLIDE: case HEIGHT: case SIZE: usual = 100; break;
            default: usual = 0;
        }
        return s.getInt(key, usual);
    }

    static boolean on(SharedPreferences s, String key) {
        return s.getBoolean(key, key.equals(HAPTIC) || key.equals(FLOAT) || key.equals(GUESS) || key.equals(FUZZY));
    }

    private Prefs() {}
}
