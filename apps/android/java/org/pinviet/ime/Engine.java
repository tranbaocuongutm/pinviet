package org.pinviet.ime;

import android.content.Context;
import java.io.File;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.ArrayList;
import java.util.List;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/** Bọc lõi Rust. Chỉ dùng trên luồng chính. */
final class Engine {
    static final class Candidate {
        final String text, pinyin, gloss;
        Candidate(JSONObject o) {
            text = o.optString("text");
            pinyin = o.optString("pinyin");
            gloss = o.optString("gloss");
        }
    }
    static final class State {
        String preedit = "";
        final List<Candidate> candidates = new ArrayList<>();
    }

    private final long p;
    private final File learned;

    Engine(Context c) {
        learned = new File(c.getFilesDir(), "learned.txt");
        byte[] dict = null;
        try (InputStream in = c.getAssets().open("dict.txt")) {
            dict = in.readAllBytes();
        } catch (IOException e) {
            // Không đóng gói từ điển lớn thì dùng bộ từ có sẵn trong lõi.
        }
        byte[] mine = read(new File(c.getFilesDir(), "tu-rieng.txt"));
        long made = Native.create(dict, mine);
        p = made != 0 ? made : Native.create(null, mine);
        byte[] saved = read(learned);
        if (saved != null) Native.importLearned(p, saved);
    }

    private static byte[] read(File f) {
        try {
            return f.exists() ? Files.readAllBytes(f.toPath()) : null;
        } catch (IOException e) {
            return null;
        }
    }
    private static String str(byte[] b) { return b == null ? null : new String(b, StandardCharsets.UTF_8); }

    void close() { Native.destroy(p); }
    boolean input(int ch) { return Native.input(p, ch); }
    boolean backspace() { return Native.backspace(p); }
    void clear() { Native.clear(p); }
    boolean isComposing() { return Native.isComposing(p); }
    void setContext(CharSequence s) {
        Native.setContext(p, (s == null ? "" : s.toString()).getBytes(StandardCharsets.UTF_8));
    }
    String tip(int i) { return str(Native.tipText(p, i)); }
    String commitRaw() { return str(Native.commitRaw(p)); }

    State state(int limit) {
        State s = new State();
        try {
            JSONObject o = new JSONObject(str(Native.state(p, limit)));
            s.preedit = o.getString("preedit");
            JSONArray a = o.getJSONArray("candidates");
            for (int i = 0; i < a.length(); i++) s.candidates.add(new Candidate(a.getJSONObject(i)));
        } catch (JSONException e) {
            throw new IllegalStateException(e);
        }
        return s;
    }

    String select(int i) {
        String text = str(Native.select(p, i));
        if (text != null) {
            try {
                Files.write(learned.toPath(), Native.exportLearned(p));
            } catch (IOException e) {
                // Mất phần học lần này cũng không được làm hỏng việc gõ.
            }
        }
        return text;
    }
}
