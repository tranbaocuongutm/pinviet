package org.pinviet.ime;

import android.content.Context;
import android.content.pm.PackageManager;
import java.io.File;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.StandardCopyOption;
import java.text.Normalizer;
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
        /** Số ký tự tiếng Việt sẽ được thay khi chọn một ô. */
        int used;
        List<Candidate> candidates = new ArrayList<>();
    }
    /** Câu cuối bị sai: chữ gốc, chữ đã sửa, và lý do. */
    static final class Fix {
        final String text, fixed, reason, pinyin;
        Fix(JSONObject o) {
            text = o.optString("text");
            fixed = o.optString("fixed");
            reason = o.optString("reason");
            pinyin = o.optString("pinyin");
        }
    }

    private final long p, telex = Native.telexNew();

    Engine(Context c) {
        String dict = null;
        try {
            dict = unpack(c, "dict.txt");
        } catch (IOException e) {
            // Không đóng gói từ điển lớn thì dùng bộ từ có sẵn trong lõi.
        }
        byte[] mine = read(new File(c.getFilesDir(), "tu-rieng.txt"));
        long made = Native.create(dict == null ? null : bytes(dict), mine);
        p = made != 0 ? made : Native.create(null, mine);
        Native.openMemory(p, bytes(c.getFilesDir().getPath()));
    }

    /**
     * Chép một tệp trong gói cài ra bộ nhớ máy ở lần dùng đầu, để lõi đọc thẳng từ đó thay vì
     * giữ cả bản trong RAM. App vừa cập nhật thì chép lại.
     */
    static synchronized String unpack(Context c, String name) throws IOException {
        File to = new File(c.getNoBackupFilesDir(), name), part = new File(to.getPath() + ".new");
        long updated;
        try {
            updated = c.getPackageManager().getPackageInfo(c.getPackageName(), 0).lastUpdateTime;
        } catch (PackageManager.NameNotFoundException e) {
            throw new IOException(e);
        }
        if (to.lastModified() > updated) return to.getPath();
        try (InputStream in = c.getAssets().open(name)) {
            Files.copy(in, part.toPath(), StandardCopyOption.REPLACE_EXISTING);
            if (!part.renameTo(to)) throw new IOException(name);
        } finally {
            part.delete();
        }
        return to.getPath();
    }

    private static byte[] read(File f) {
        try {
            return f.exists() ? Files.readAllBytes(f.toPath()) : null;
        } catch (IOException e) {
            return null;
        }
    }
    private static String str(byte[] b) { return b == null ? null : new String(b, StandardCharsets.UTF_8); }
    private static byte[] bytes(String s) { return s.getBytes(StandardCharsets.UTF_8); }

    void close() { Native.destroy(p); Native.telexFree(telex); }
    void options(boolean traditional, boolean fuzzy, boolean guess) { Native.options(p, traditional, fuzzy, guess); }
    void setPrivate(boolean on) { Native.setPrivate(p, on); }
    void forget() { Native.forget(p); }

    boolean input(int ch) { return Native.input(p, ch); }
    boolean backspace() { return Native.backspace(p); }
    void clear() { Native.clear(p); Native.telexClear(telex); }
    boolean isComposing() { return Native.isComposing(p); }
    void setContext(String s) { Native.setContext(p, bytes(s)); }
    String tip(int i) { return str(Native.tipText(p, i)); }
    String commitRaw() { return str(Native.commitRaw(p)); }
    String select(int i) { return str(Native.select(p, i)); }

    boolean telexInput(int ch) { return Native.telexInput(telex, ch); }
    boolean telexBackspace() { return Native.telexBackspace(telex); }
    String telexText() { return str(Native.telexText(telex)); }

    State state(int limit) { return read(str(Native.state(p, limit))); }
    /** Từ mở đầu câu khi ô nhập còn trống. */
    State starters(int limit) { return read("{\"candidates\":" + str(Native.starters(p, limit)) + "}"); }
    State fromVietnamese(String line) { return read(str(Native.ask(p, 0, bytes(line)))); }

    private static State read(String json) {
        State s = new State();
        try {
            JSONObject o = new JSONObject(json);
            s.preedit = o.optString("preedit");
            s.used = o.optInt("used");
            JSONArray a = o.getJSONArray("candidates");
            for (int i = 0; i < a.length(); i++) s.candidates.add(new Candidate(a.getJSONObject(i)));
        } catch (JSONException e) {
            throw new IllegalStateException(e);
        }
        return s;
    }

    /** Chấm câu cuối của đoạn. null khi câu ổn. */
    Fix check(String text) {
        try {
            JSONArray a = new JSONArray(str(Native.ask(p, 1, bytes(text))));
            for (int i = a.length() - 1; i >= 0; i--) {
                Fix f = new Fix(a.getJSONObject(i));
                if (!f.text.isEmpty()) return !f.text.equals(f.fixed) && text.endsWith(f.text) ? f : null;
            }
        } catch (JSONException e) {
            throw new IllegalStateException(e);
        }
        return null;
    }

    /** Bản nháp ghép từ từ điển. null nếu quá ít từ khớp. */
    String draft(String vietnamese) {
        return str(Native.ask(p, 2, bytes(Normalizer.normalize(vietnamese, Normalizer.Form.NFC))));
    }
}
