package org.pinviet.ime;

import android.annotation.SuppressLint;
import android.content.Context;
import android.media.AudioFormat;
import android.media.AudioRecord;
import android.media.MediaRecorder;
import java.io.IOException;
import java.nio.charset.StandardCharsets;

/** Nghe một lượt nói ngay trên máy. Mô hình chỉ nằm trong RAM từ lúc bấm micro tới lúc nói xong. */
final class Ear {
    /** Gọi trên luồng chính. */
    interface Out {
        void heard(String text, float level);
        /** `text` rỗng khi không nghe được gì; `problem` khác null khi không mở được micro hay mô hình. */
        void end(String text, String problem);
    }

    private static final int RATE = 16000;
    private final Context context;
    private final String lang;
    private final Out out;
    private volatile boolean stop, dropped;

    Ear(Context context, String lang, Out out) {
        this.context = context;
        this.lang = lang;
        this.out = out;
        new Thread(this::run, "pinviet-ear").start();
    }

    /** Thôi nghe và lấy câu vừa nói. */
    void finish() { stop = true; }
    /** Thôi nghe, bỏ câu đang nói. */
    void drop() { dropped = stop = true; }

    @SuppressLint("MissingPermission") // nơi gọi đã hỏi quyền
    private void run() {
        String text = "", problem = null;
        AudioRecord mic = null;
        long ear = 0;
        try {
            // Micro mở trước và giữ sẵn 4 giây, nên lời nói lúc mô hình còn đang nạp không bị mất.
            mic = new AudioRecord(MediaRecorder.AudioSource.VOICE_RECOGNITION, RATE, AudioFormat.CHANNEL_IN_MONO,
                    AudioFormat.ENCODING_PCM_16BIT, RATE * 2 * 4);
            if (mic.getState() != AudioRecord.STATE_INITIALIZED) throw new IllegalStateException();
            mic.startRecording();
            ear = Native.earOpen(bytes(Engine.inside(context, lang + ".tzf")), bytes(Engine.inside(context, "vad.onnx")), bytes(lang));
            if (ear == 0) throw new IOException();
            short[] part = new short[RATE / 10];
            // Lúc đầu chờ 6 giây; đã nói rồi thì im 2 giây là xong. Đếm theo tiếng đã nghe chứ không
            // theo đồng hồ, để máy chậm không bị cắt mất đuôi câu.
            int left = RATE * 6;
            while (!stop && left > 0) {
                int n = mic.read(part, 0, part.length);
                if (n <= 0) break;
                left -= n;
                if (Native.earPush(ear, part, n)) {
                    text = str(Native.earText(ear));
                    left = RATE * 2;
                }
                double sum = 0;
                for (int i = 0; i < n; i++) sum += part[i] * (double) part[i];
                tell(text, (float) Math.min(1, Math.sqrt(sum / n) / 3600));
            }
            mic.stop();
            if (!dropped) text = str(Native.earFinish(ear));
        } catch (IOException e) {
            problem = "Không mở được phần nghe. Kiểm tra bộ nhớ trống của máy.";
        } catch (IllegalStateException | IllegalArgumentException | SecurityException e) {
            problem = "Không mở được micro.";
        } finally {
            if (mic != null) mic.release();
            Native.earFree(ear);
        }
        String heard = text.trim(), why = problem;
        context.getMainExecutor().execute(() -> { if (!dropped) out.end(heard, why); });
    }

    private void tell(String text, float level) {
        context.getMainExecutor().execute(() -> { if (!stop) out.heard(text, level); });
    }

    private static byte[] bytes(String s) { return s.getBytes(StandardCharsets.UTF_8); }
    private static String str(byte[] b) { return new String(b, StandardCharsets.UTF_8); }
}
